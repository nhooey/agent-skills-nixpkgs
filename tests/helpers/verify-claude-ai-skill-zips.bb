#!/usr/bin/env bb
;; Verify Claude.ai skill ZIP packages and manifests built by mkClaudeAiSkillZips.

(ns verify-claude-ai-skill-zips
  (:require [babashka.cli :as cli]
            [babashka.fs :as fs]
            [babashka.process :as p]
            [cheshire.core :as json]
            [clojure.string :as str])
  (:import [java.nio.charset StandardCharsets]
           [java.security MessageDigest]
           [java.util Arrays]
           [java.util.zip CRC32 ZipEntry ZipFile]))

;; ---------------------------------------------------------------------------
;; Constants & pure core
;; ---------------------------------------------------------------------------

(def ^:private expected-default-skills
  ["data-hygiene" "humanizer" "markdown-hygiene" "writing-hygiene"])

(def ^:private expected-manifest-keys
  #{"name" "store_hash" "store_path" "zip" "zip_filename" "zip_sha256"})

(def ^:private fixed-zip-instant "1980-01-01T00:00:00Z")
(def ^:private fixed-zipinfo-timestamp "19800101.000000")
(def ^:private mode-exec-str "-rwxr-xr-x")
(def ^:private mode-file-str "-rw-r--r--")

(def ^:private manifest-pretty-printer
  (json/create-pretty-printer
   (assoc json/default-pretty-print-options
          :indentation 2
          :object-field-value-separator ": ")))

(def ^:private cli-spec
  {:v1-list {:coerce :string :require true}
   :v1-attrset {:coerce :string :require true}
   :v1-reversed {:coerce :string :require true}
   :v2-list {:coerce :string :require true}
   :default-pkg {:coerce :string :require true}
   :help {:alias :h :coerce :boolean}})

(defn ok [v] {:ok v})
(defn err [msg] {:error msg})
(defn error? [r] (contains? r :error))

(defmacro let-ok
  [bindings & body]
  (if (empty? bindings)
    `(do ~@body)
    (let [[b expr & more] bindings]
      `(let [r# ~expr]
         (if (error? r#) r# (let [~b (:ok r#)] (let-ok ~more ~@body)))))))

(defn check-all
  [thunks]
  (reduce (fn [acc thunk] (let [r (thunk)] (if (error? r) (reduced r) acc)))
          (ok nil)
          thunks))

(defn check-eq [actual expected ctx]
  (if (= actual expected) (ok nil) (err (str ctx ": expected " (pr-str expected) ", got " (pr-str actual)))))

(defn check-bytes-eq [^bytes actual ^bytes expected ctx]
  (if (Arrays/equals actual expected) (ok nil) (err (str ctx ": byte contents differ"))))

(defn check-true [cond-val msg]
  (if cond-val (ok nil) (err msg)))

(defn sha256-hex [^bytes data]
  (apply str (map #(format "%02x" (bit-and % 0xff))
                  (.digest (MessageDigest/getInstance "SHA-256") data))))

(defn crc32-value [^bytes data]
  (let [c (CRC32.)] (.update c data) (.getValue c)))

(defn- canonicalize-json [v]
  (cond
    (map? v) (into (sorted-map) (map (fn [[k val]] [k (canonicalize-json val)])) v)
    (vector? v) (mapv canonicalize-json v)
    :else v))

(defn validate-manifest-text
  [raw pkg-dir]
  (let-ok [_ (check-true (str/ends-with? raw "\n") (str "manifest.json in " pkg-dir " must end with a trailing newline"))
           data (try (ok (json/parse-string raw))
                     (catch Exception e (err (str "invalid JSON in " pkg-dir "/manifest.json: " (.getMessage e)))))
           _ (check-all
              [#(check-true (map? data) "manifest root must be a JSON object")
               #(check-eq (get data "schema_version") 1 "manifest schema_version")
               #(check-true (map? (get data "skills")) "manifest skills must be a JSON object")
               #(check-eq raw (str (json/generate-string (canonicalize-json data) {:pretty manifest-pretty-printer}) "\n")
                          (str "manifest.json in " pkg-dir " must have sorted keys and canonical formatting"))])]
    (ok data)))

(defn parse-zipinfo-output
  "Parse `unzip -Z -s -T` lines into [{:perms :os :method :timestamp :filename}]."
  [stdout zip-path]
  (let [lines (->> (str/split-lines stdout) (remove str/blank?) vec)]
    (if (< (count lines) 3)
      (err (str "unexpected unzip -Z output for " zip-path ": " (pr-str stdout)))
      (reduce (fn [acc line]
                (let [fields (str/split line #"\s+" 8)]
                  (if (< (count fields) 8)
                    (reduced (err (str "malformed unzip -Z line in " zip-path ": " (pr-str line))))
                    (let [[perms _ver os _size _type method ts filename] fields]
                      (ok (conj (:ok acc) {:perms perms :os os :method method :timestamp ts :filename filename}))))))
              (ok [])
              (subvec lines 2 (dec (count lines)))))))

(defn- verify-zip-archive-data
  [skill-name zip-path {:keys [zip-entries zipinfo-entries]}]
  (let [zip-names (mapv :filename zip-entries)
        info-names (mapv :filename zipinfo-entries)]
    (check-all
     (concat
      [#(check-eq zip-names info-names (str "ZipFile vs unzip -Z entry list in " zip-path))
       #(check-true (boolean (some #{(str skill-name "/SKILL.md")} zip-names)) (str zip-path " missing " skill-name "/SKILL.md"))
       #(check-eq zip-names (vec (sort zip-names)) (str "ZIP entries in " zip-path " must be sorted"))]
      (mapcat (fn [{:keys [filename method last-modified]}]
                [#(check-true (str/starts-with? filename (str skill-name "/")) (str "entry " filename " must live under " skill-name "/"))
                 #(check-eq method ZipEntry/DEFLATED (str "DEFLATED method for " filename))
                 #(check-eq last-modified fixed-zip-instant (str "normalized ZIP timestamp for " filename))])
              zip-entries)
      (mapcat (fn [{:keys [filename perms os method timestamp]}]
                [#(check-eq os "unx" (str "Unix OS tag for " filename))
                 #(check-eq method "defN" (str "zipinfo compression for " filename))
                 #(check-eq timestamp fixed-zipinfo-timestamp (str "zipinfo timestamp for " filename))
                 #(check-true (str/starts-with? perms "-") (str "ZIP entry " filename " must be a regular file (perms=" perms ")"))])
              zipinfo-entries)))))

(defn verify-package-data
  [{:keys [pkg-dir manifest-raw zip-filenames zips-by-rel]} expected-skills]
  (let-ok [manifest (validate-manifest-text manifest-raw pkg-dir)]
    (let [skills (get manifest "skills")
          expected-sorted (vec (sort expected-skills))
          expected-zips (vec (sort (map #(str % ".zip") expected-skills)))]
      (let-ok [_ (check-all
                  (concat
                   [#(check-eq (vec (sort (keys skills))) expected-sorted (str "skills in " pkg-dir))
                    #(check-eq zip-filenames expected-zips (str "zip files in " pkg-dir "/zips"))]
                   (mapcat
                    (fn [skill-name]
                      (let [entry (get skills skill-name)
                            rel-zip (get entry "zip")
                            zip-info (get zips-by-rel rel-zip)
                            store-path (get entry "store_path")
                            store-hash (get entry "store_hash")
                            zip-path (str pkg-dir "/" rel-zip)]
                        [#(check-eq (set (keys entry)) expected-manifest-keys (str "manifest keys for " skill-name))
                         #(check-eq (get entry "name") skill-name (str "entry.name for " skill-name))
                         #(check-eq (get entry "zip_filename") (str skill-name ".zip") (str "entry.zip_filename for " skill-name))
                         #(check-eq rel-zip (str "zips/" skill-name ".zip") (str "entry.zip for " skill-name))
                         #(check-true (and (string? store-path) (str/starts-with? store-path "/nix/store/")) (str "store_path must be a Nix store path: " store-path))
                         #(check-true (and (string? store-hash) (= (count store-hash) 32) (str/starts-with? store-path (str "/nix/store/" store-hash "-")))
                                      (str "store_hash must match store_path prefix: " (pr-str entry)))
                         #(check-true (some? zip-info) (str "missing ZIP " zip-path))
                         #(check-eq (get entry "zip_sha256") (sha256-hex (:raw-bytes zip-info)) (str "zip_sha256 for " skill-name))
                         #(verify-zip-archive-data skill-name zip-path zip-info)]))
                    expected-sorted)))]
        (ok skills)))))

(defn verify-synthetic-contents-data
  [v1-pkg]
  (let [alpha (get-in v1-pkg [:zips-by-rel "zips/alpha.zip"])
        beta (get-in v1-pkg [:zips-by-rel "zips/beta.zip"])
        by-name (fn [xs] (into {} (map (juxt :filename identity)) xs))
        alpha-files (by-name (:zip-entries alpha))
        alpha-info (by-name (:zipinfo-entries alpha))
        beta-files (by-name (:zip-entries beta))
        utf8 #(String. ^bytes (:bytes %) StandardCharsets/UTF_8)]
    (check-all
     [#(check-eq (mapv :filename (:zip-entries alpha)) ["alpha/SKILL.md" "alpha/references/guide.md" "alpha/scripts/run.sh"] "alpha.zip entries")
      #(check-eq (utf8 (get alpha-files "alpha/SKILL.md")) "alpha v1\n" "alpha SKILL.md")
      #(check-eq (utf8 (get alpha-files "alpha/references/guide.md")) "linked guide\n" "dereferenced symlink content")
      #(check-eq (:perms (get alpha-info "alpha/scripts/run.sh")) mode-exec-str "executable script mode in ZIP")
      #(check-eq (:perms (get alpha-info "alpha/SKILL.md")) mode-file-str "regular file mode in ZIP")
      #(check-eq (mapv :filename (:zip-entries beta)) ["beta/SKILL.md"] "beta.zip entries")
      #(check-eq (utf8 (get beta-files "beta/SKILL.md")) "beta v1\n" "beta SKILL.md")])))

(defn verify-determinism-data
  [list-pkg attrset-pkg reversed-pkg]
  (check-all
   (concat
    [#(check-bytes-eq (:manifest-bytes attrset-pkg) (:manifest-bytes list-pkg) "list vs attrset manifest.json determinism")
     #(check-bytes-eq (:manifest-bytes reversed-pkg) (:manifest-bytes list-pkg) "reordered list manifest.json determinism")]
    (mapcat (fn [skill-name]
              (let [rel (str "zips/" skill-name ".zip")
                    base (:raw-bytes (get-in list-pkg [:zips-by-rel rel]))]
                [#(check-bytes-eq (:raw-bytes (get-in attrset-pkg [:zips-by-rel rel])) base (str "list vs attrset " rel))
                 #(check-bytes-eq (:raw-bytes (get-in reversed-pkg [:zips-by-rel rel])) base (str "reordered " rel))]))
            ["alpha" "beta" "gamma"]))))

(defn verify-incremental-diff-data
  [v1-skills v2-skills v1-pkg v2-pkg]
  (check-all
   (concat
    [#(check-true (not= (get-in v1-skills ["alpha" "zip_sha256"]) (get-in v2-skills ["alpha" "zip_sha256"])) "updating alpha must change alpha zip_sha256")
     #(check-true (not= (get-in v1-skills ["alpha" "store_hash"]) (get-in v2-skills ["alpha" "store_hash"])) "updating alpha must change alpha store_hash")
     #(check-true (not (Arrays/equals ^bytes (:raw-bytes (get-in v1-pkg [:zips-by-rel "zips/alpha.zip"]))
                                      ^bytes (:raw-bytes (get-in v2-pkg [:zips-by-rel "zips/alpha.zip"]))))
                  "updating alpha must change alpha.zip bytes")]
    (mapcat (fn [unchanged]
              (let [rel (str "zips/" unchanged ".zip")]
                [#(check-eq (get v1-skills unchanged) (get v2-skills unchanged) (str "unchanged skill " unchanged " manifest entry must stay identical"))
                 #(check-bytes-eq (:raw-bytes (get-in v1-pkg [:zips-by-rel rel]))
                                  (:raw-bytes (get-in v2-pkg [:zips-by-rel rel]))
                                  (str "unchanged skill " unchanged " ZIP bytes must stay identical"))]))
            ["beta" "gamma"]))))

(defn parse-cli-args [argv]
  (if (some #{"-h" "--help"} argv)
    (ok {:help true})
    (try (ok (cli/parse-opts argv {:spec cli-spec :restrict true}))
         (catch Exception e (err (or (.getMessage e) "invalid CLI arguments"))))))

;; ---------------------------------------------------------------------------
;; Thin I/O shell
;; ---------------------------------------------------------------------------

(defn- load-zip-archive
  [zip-path]
  (try
    (let [raw-bytes (fs/read-all-bytes zip-path)
          zi (p/sh {:extra-env {"TZ" "UTC"}} "unzip" "-Z" "-s" "-T" (str zip-path))]
      (if-not (zero? (:exit zi))
        (err (str "unzip -Z failed for " zip-path ": " (str/trim (:err zi))))
        (let-ok [zipinfo-entries (parse-zipinfo-output (:out zi) (str zip-path))]
          (with-open [zf (ZipFile. (fs/file zip-path))]
            (reduce
             (fn [acc ^ZipEntry entry]
               (let [ename (.getName entry)
                     data (with-open [is (.getInputStream zf entry)] (.readAllBytes is))
                     crc (crc32-value data)]
                 (cond
                   (and (not= (.getCrc entry) -1) (not= crc (.getCrc entry)))
                   (reduced (err (format "CRC-32 mismatch for %s in %s" ename zip-path)))

                   (and (not= (.getSize entry) -1) (not= (count data) (.getSize entry)))
                   (reduced (err (str "size mismatch for " ename " in " zip-path)))

                   :else
                   (ok (update (:ok acc) :zip-entries conj
                               {:filename ename
                                :method (.getMethod entry)
                                :last-modified (str (.toInstant (.getLastModifiedTime entry)))
                                :bytes data})))))
             (ok {:raw-bytes raw-bytes :zipinfo-entries zipinfo-entries :zip-entries []})
             (enumeration-seq (.entries zf)))))))
    (catch Exception e (err (str "failed to read or verify ZIP " zip-path ": " (.getMessage e))))))

(defn- load-package
  [pkg-dir]
  (let [manifest-path (fs/path pkg-dir "manifest.json")
        zips-dir (fs/path pkg-dir "zips")]
    (cond
      (not (fs/regular-file? manifest-path)) (err (str "missing manifest.json in " pkg-dir))
      (not (fs/directory? zips-dir)) (err (str "missing zips directory in " pkg-dir))
      :else
      (try
        (let [manifest-bytes (fs/read-all-bytes manifest-path)
              zip-paths (->> (fs/list-dir zips-dir) (filter fs/regular-file?) (sort-by fs/file-name) vec)]
          (reduce (fn [acc zp]
                    (let [r (load-zip-archive zp)]
                      (if (error? r)
                        (reduced r)
                        (ok (assoc-in (:ok acc) [:zips-by-rel (str "zips/" (fs/file-name zp))] (:ok r))))))
                  (ok {:pkg-dir pkg-dir
                       :manifest-bytes manifest-bytes
                       :manifest-raw (String. manifest-bytes StandardCharsets/UTF_8)
                       :zip-filenames (mapv fs/file-name zip-paths)
                       :zips-by-rel {}})
                  zip-paths))
        (catch Exception e (err (str "failed to load package " pkg-dir ": " (.getMessage e))))))))

(defn- run!
  [{:keys [v1-list v1-attrset v1-reversed v2-list default-pkg]}]
  (let [synthetic ["alpha" "beta" "gamma"]]
    (let-ok [v1-list-pkg (load-package v1-list)
             v1-attrset-pkg (load-package v1-attrset)
             v1-reversed-pkg (load-package v1-reversed)
             v2-list-pkg (load-package v2-list)
             default-pkg-data (load-package default-pkg)
             v1-skills (verify-package-data v1-list-pkg synthetic)
             _ (verify-package-data v1-attrset-pkg synthetic)
             _ (verify-package-data v1-reversed-pkg synthetic)
             v2-skills (verify-package-data v2-list-pkg synthetic)
             _ (verify-synthetic-contents-data v1-list-pkg)
             _ (verify-determinism-data v1-list-pkg v1-attrset-pkg v1-reversed-pkg)
             _ (verify-incremental-diff-data v1-skills v2-skills v1-list-pkg v2-list-pkg)
             _ (verify-package-data default-pkg-data expected-default-skills)]
      (ok nil))))

(defn -main
  [& argv]
  (let [res (let-ok [opts (parse-cli-args argv)]
              (if (:help opts)
                (do (println "Verify Claude.ai skill ZIP outputs.")
                    (println (cli/format-opts {:spec cli-spec}))
                    (ok nil))
                (run! opts)))]
    (when (error? res)
      (binding [*out* *err*] (println (str "error: " (:error res))))
      (System/exit 1))))

(when (= *file* (System/getProperty "babashka.file"))
  (apply -main *command-line-args*))
