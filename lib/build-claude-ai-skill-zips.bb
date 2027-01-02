#!/usr/bin/env bb
;; Build Claude.ai-layout skill ZIPs and a deterministic manifest.json.

(ns build-claude-ai-skill-zips
  (:require [babashka.cli :as cli]
            [babashka.fs :as fs]
            [babashka.process :as p]
            [cheshire.core :as json]
            [clojure.string :as str])
  (:import [java.nio.charset StandardCharsets]
           [java.nio.file.attribute PosixFilePermission]
           [java.security MessageDigest]))

;; ---------------------------------------------------------------------------
;; Constants & pure core
;; ---------------------------------------------------------------------------

(def ^:private fixed-epoch-seconds 315532800) ;; 1980-01-01T00:00:00Z
(def ^:private manifest-schema-version 1)
(def ^:private skill-subdirs ["share/agent-skills" "share/claude-skills"])
(def ^:private execute-permissions
  #{PosixFilePermission/OWNER_EXECUTE
    PosixFilePermission/GROUP_EXECUTE
    PosixFilePermission/OTHERS_EXECUTE})

(def ^:private manifest-pretty-printer
  (json/create-pretty-printer
   (assoc json/default-pretty-print-options
          :indentation 2
          :object-field-value-separator ": ")))

(def ^:private cli-spec
  {:out {:coerce :string :require true :desc "Output directory ($out)"}
   :store-dir {:coerce :string :default "/nix/store" :desc "Nix store prefix for extracting store hashes"}
   :skill-paths-file {:coerce :string :require true :desc "File with one skill derivation store path per line"}
   :help {:alias :h :coerce :boolean :desc "Show usage help"}})

(defn ok [v] {:ok v})
(defn err [msg] {:error msg})
(defn error? [r] (contains? r :error))

(defmacro let-ok
  "Sequentially bind {:ok v} results, short-circuiting on the first {:error msg}."
  [bindings & body]
  (if (empty? bindings)
    `(do ~@body)
    (let [[b expr & more] bindings]
      `(let [r# ~expr]
         (if (error? r#) r# (let [~b (:ok r#)] (let-ok ~more ~@body)))))))

(defn traverse-ok
  [f coll]
  (reduce (fn [acc item]
            (let [r (f item)]
              (if (error? r) (reduced r) (ok (conj (:ok acc) (:ok r))))))
          (ok [])
          coll))

(defn extract-store-identity
  [resolved-path store-dir]
  (let [store (str/replace store-dir #"/+$" "")
        prefix (str store "/")]
    (if-not (str/starts-with? resolved-path prefix)
      {:store-path resolved-path :store-hash ""}
      (let [top (first (str/split (subs resolved-path (count prefix)) #"/" 2))]
        {:store-path (str store "/" top)
         :store-hash (if (str/includes? top "-") (first (str/split top #"-" 2)) top)}))))

(defn merge-discovered-skills
  [skill-groups]
  (let-ok [by-name
           (reduce (fn [acc skill]
                     (let [seen (:ok acc)
                           k (:name skill)]
                       (if-let [prev (get seen k)]
                         (reduced (err (str "duplicate skill '" k "' from "
                                            (:resolved-dir prev) " and " (:resolved-dir skill))))
                         (ok (assoc seen k skill)))))
                   (ok {})
                   (apply concat skill-groups))]
    (ok (vec (sort-by :name (vals by-name))))))

(defn parse-skill-paths
  [raw-text]
  (->> (str/split-lines raw-text) (map str/trim) (remove str/blank?) vec))

(defn mtree-escape
  "Escape non-printable ASCII, space, '#', '=', and '\\' as 3-digit octal for libarchive mtree."
  [^String s]
  (apply str
         (for [b (.getBytes s StandardCharsets/UTF_8)]
           (let [u (bit-and b 0xff)]
             (if (and (> u 0x20) (< u 0x7f) (not (#{0x23 0x3d 0x5c} u)))
               (str (char u))
               (format "\\%03o" u))))))

(defn format-mtree-spec
  [entries]
  (let [lines (for [{:keys [arcname source-path executable?]} (sort-by :arcname entries)]
                (str (mtree-escape arcname)
                     " type=file mode=" (if executable? "0755" "0644")
                     " time=" fixed-epoch-seconds
                     " uid=0 gid=0 contents=" (mtree-escape source-path)))]
    (str "#mtree\n" (str/join "\n" lines) "\n")))

(defn format-manifest-json
  [entries]
  (let [entry-map (fn [{:keys [name store-hash store-path zip zip-filename zip-sha256]}]
                    (sorted-map "name" name "store_hash" store-hash "store_path" store-path
                                "zip" zip "zip_filename" zip-filename "zip_sha256" zip-sha256))
        doc (sorted-map "schema_version" manifest-schema-version
                        "skills" (into (sorted-map)
                                       (map (fn [e] [(:name e) (entry-map e)]))
                                       (sort-by :name entries)))]
    (str (json/generate-string doc {:pretty manifest-pretty-printer}) "\n")))

(defn sha256-hex
  [^bytes data]
  (apply str (map #(format "%02x" (bit-and % 0xff))
                  (.digest (MessageDigest/getInstance "SHA-256") data))))

(defn parse-cli-args
  [argv]
  (if (some #{"-h" "--help"} argv)
    (ok {:help true})
    (try (ok (cli/parse-opts argv {:spec cli-spec :restrict true}))
         (catch Exception e (err (or (.getMessage e) "invalid CLI arguments"))))))

;; ---------------------------------------------------------------------------
;; Thin I/O shell
;; ---------------------------------------------------------------------------

(defn- try-io
  [context f]
  (try (ok (f))
       (catch Exception e (err (str context ": " (.getMessage e))))))

(defn- sorted-children
  [dir]
  (try-io (str "failed to list " dir)
          #(->> (fs/list-dir dir) (sort-by fs/file-name) vec)))

(defn- discover-skills-in-derivation
  [drv-path store-dir]
  (if-let [root (some #(let [c (fs/path drv-path %)] (when (fs/directory? c) c)) skill-subdirs)]
    (let-ok [children (sorted-children root)]
      (let [valid (filterv #(and (fs/directory? %) (fs/regular-file? (fs/path % "SKILL.md"))) children)]
        (if (empty? valid)
          (err (str "derivation " drv-path " contains no skill directories with SKILL.md"))
          (traverse-ok
           (fn [child]
             (try-io (str "failed to resolve " child)
                     #(let [resolved (str (fs/real-path child))]
                        (merge {:name (fs/file-name child) :resolved-dir resolved}
                               (extract-store-identity resolved store-dir)))))
           valid))))
    (err (str "derivation " drv-path " contains neither share/agent-skills nor share/claude-skills"))))

(defn- collect-skill-files
  [skill-name root-dir]
  (letfn [(walk [dir prefix ancestors]
            (let-ok [{:keys [fileKey]} (try-io (str "failed to stat " dir) #(fs/read-attributes dir "posix:*"))]
              (if (contains? ancestors fileKey)
                (err (str "symlink cycle detected at " dir))
                (let-ok [children (sorted-children dir)
                         nested (traverse-ok
                                 (fn [entry]
                                   (let [rel (if (str/blank? prefix) (fs/file-name entry) (str prefix "/" (fs/file-name entry)))]
                                     (let-ok [{:keys [isDirectory isRegularFile permissions]}
                                              (try-io (str "failed to stat " entry) #(fs/read-attributes entry "posix:*"))]
                                       (cond
                                         isDirectory (walk entry rel (conj ancestors fileKey))
                                         isRegularFile (try-io (str "failed to resolve " entry)
                                                               #(vector {:arcname (str skill-name "/" rel)
                                                                         :source-path (str (fs/real-path entry))
                                                                         :executable? (boolean (some execute-permissions permissions))}))
                                         :else (err (str "unsupported file type in skill '" skill-name "': " entry))))))
                                 children)]
                  (ok (vec (apply concat nested)))))))]
    (let-ok [entries (walk root-dir "" #{})]
      (ok (vec (sort-by :arcname entries))))))

(defn- write-skill-zip!
  [{:keys [name resolved-dir store-path store-hash]} zips-dir]
  (let [zip-filename (str name ".zip")
        zip-out (fs/path zips-dir zip-filename)]
    (let-ok [files (collect-skill-files name resolved-dir)]
      (let [res (p/sh {:in (format-mtree-spec files) :extra-env {"TZ" "UTC"}}
                      "bsdtar" "-cf" (str zip-out)
                      "--format" "zip" "--options" "zip:compression=deflate" "@-")]
        (if-not (zero? (:exit res))
          (err (str "bsdtar failed for skill '" name "': " (str/trim (:err res))))
          (try-io (str "failed to read " zip-out)
                  #(hash-map :name name :zip (str "zips/" zip-filename) :zip-filename zip-filename
                             :zip-sha256 (sha256-hex (fs/read-all-bytes zip-out))
                             :store-path store-path :store-hash store-hash)))))))

(defn- run!
  [{:keys [out store-dir skill-paths-file]}]
  (let [zips-dir (fs/path out "zips")]
    (let-ok [raw-paths (try-io (str "failed to read " skill-paths-file) #(slurp skill-paths-file))
             groups (traverse-ok #(discover-skills-in-derivation % store-dir) (parse-skill-paths raw-paths))
             skills (merge-discovered-skills groups)
             _ (try-io (str "failed to create " zips-dir) #(fs/create-dirs zips-dir))
             entries (traverse-ok #(write-skill-zip! % zips-dir) skills)
             _ (try-io "failed to write manifest.json"
                       #(spit (str (fs/path out "manifest.json")) (format-manifest-json entries)))]
      (ok nil))))

(defn -main
  [& argv]
  (let [res (let-ok [opts (parse-cli-args argv)]
              (if (:help opts)
                (do (println "Build Claude.ai-layout skill ZIPs and manifest.json.")
                    (println (cli/format-opts {:spec cli-spec}))
                    (ok nil))
                (run! opts)))]
    (when (error? res)
      (binding [*out* *err*] (println (str "error: " (:error res))))
      (System/exit 1))))

(when (= *file* (System/getProperty "babashka.file"))
  (apply -main *command-line-args*))
