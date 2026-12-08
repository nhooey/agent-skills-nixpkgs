#!/usr/bin/env python3
"""Verify Claude.ai skill ZIP packages and manifests built by mkClaudeAiSkillZips."""

from __future__ import annotations

import argparse
import hashlib
import json
import sys
import zipfile
from pathlib import Path

EXPECTED_DEFAULT_SKILLS: tuple[str, ...] = (
    "data-hygiene",
    "humanizer",
    "markdown-hygiene",
    "writing-hygiene",
)
EXPECTED_MANIFEST_KEYS: frozenset[str] = frozenset(
    {"name", "store_hash", "store_path", "zip", "zip_filename", "zip_sha256"}
)
FIXED_ZIP_DATE_TIME: tuple[int, int, int, int, int, int] = (1980, 1, 1, 0, 0, 0)


def assert_eq(actual: object, expected: object, context: str) -> None:
    if actual != expected:
        raise AssertionError(f"{context}: expected {expected!r}, got {actual!r}")


def assert_true(cond: bool, message: str) -> None:
    if not cond:
        raise AssertionError(message)


def load_manifest(pkg_dir: Path) -> dict[str, object]:
    manifest_path = pkg_dir / "manifest.json"
    assert_true(manifest_path.is_file(), f"missing manifest.json in {pkg_dir}")
    raw = manifest_path.read_text(encoding="utf-8")
    assert_true(raw.endswith("\n"), "manifest.json must end with a trailing newline")
    data = json.loads(raw)
    assert_eq(data.get("schema_version"), 1, "manifest schema_version")
    skills = data.get("skills")
    assert_true(isinstance(skills, dict), "manifest skills must be a JSON object")
    skill_keys = list(skills.keys())
    assert_eq(skill_keys, sorted(skill_keys), "manifest skills keys must be sorted")
    return data


def verify_package(pkg_dir: Path, expected_skills: tuple[str, ...]) -> dict[str, dict[str, str]]:
    manifest = load_manifest(pkg_dir)
    skills: dict[str, dict[str, str]] = manifest["skills"]  # type: ignore[assignment]
    assert_eq(tuple(skills.keys()), tuple(sorted(expected_skills)), f"skills in {pkg_dir}")

    zips_dir = pkg_dir / "zips"
    actual_zips = sorted(p.name for p in zips_dir.iterdir() if p.is_file())
    expected_zips = sorted(f"{name}.zip" for name in expected_skills)
    assert_eq(actual_zips, expected_zips, f"zip files in {zips_dir}")

    for name, entry in skills.items():
        assert_eq(frozenset(entry.keys()), EXPECTED_MANIFEST_KEYS, f"manifest keys for {name}")
        assert_eq(entry["name"], name, f"entry.name for {name}")
        assert_eq(entry["zip_filename"], f"{name}.zip", f"entry.zip_filename for {name}")
        assert_eq(entry["zip"], f"zips/{name}.zip", f"entry.zip for {name}")
        assert_true(
            entry["store_path"].startswith("/nix/store/"),
            f"store_path must be a Nix store path: {entry['store_path']}",
        )
        assert_true(
            len(entry["store_hash"]) == 32
            and entry["store_path"].startswith(f"/nix/store/{entry['store_hash']}-"),
            f"store_hash must match store_path prefix: {entry}",
        )

        zip_path = pkg_dir / entry["zip"]
        assert_true(zip_path.is_file(), f"missing ZIP {zip_path}")
        actual_sha256 = hashlib.sha256(zip_path.read_bytes()).hexdigest()
        assert_eq(entry["zip_sha256"], actual_sha256, f"zip_sha256 for {name}")

        with zipfile.ZipFile(zip_path, "r") as zf:
            bad = zf.testzip()
            assert_eq(bad, None, f"ZIP integrity check for {zip_path}")
            names = zf.namelist()
            assert_true(f"{name}/SKILL.md" in names, f"{zip_path} missing {name}/SKILL.md")
            assert_eq(names, sorted(names), f"ZIP entries in {zip_path} must be sorted")
            for info in zf.infolist():
                assert_true(
                    info.filename.startswith(f"{name}/"),
                    f"entry {info.filename} in {zip_path} must live under {name}/",
                )
                assert_eq(
                    info.date_time,
                    FIXED_ZIP_DATE_TIME,
                    f"normalized ZIP timestamp for {info.filename}",
                )
                unix_mode = info.external_attr >> 16
                assert_true(
                    (unix_mode & 0o170000) == 0o100000,
                    f"ZIP entry {info.filename} must be a regular file (mode={oct(unix_mode)})",
                )

    return skills


def verify_synthetic_contents(v1_dir: Path) -> None:
    with zipfile.ZipFile(v1_dir / "zips/alpha.zip", "r") as zf:
        assert_eq(
            zf.namelist(),
            [
                "alpha/SKILL.md",
                "alpha/references/guide.md",
                "alpha/scripts/run.sh",
            ],
            "alpha.zip entries",
        )
        assert_eq(zf.read("alpha/SKILL.md").decode("utf-8"), "alpha v1\n", "alpha SKILL.md")
        assert_eq(
            zf.read("alpha/references/guide.md").decode("utf-8"),
            "linked guide\n",
            "dereferenced symlink content",
        )
        run_mode = zf.getinfo("alpha/scripts/run.sh").external_attr >> 16
        assert_eq(run_mode, 0o100755, "executable script mode in ZIP")
        md_mode = zf.getinfo("alpha/SKILL.md").external_attr >> 16
        assert_eq(md_mode, 0o100644, "regular file mode in ZIP")

    with zipfile.ZipFile(v1_dir / "zips/beta.zip", "r") as zf:
        assert_eq(zf.namelist(), ["beta/SKILL.md"], "beta.zip entries")
        assert_eq(zf.read("beta/SKILL.md").decode("utf-8"), "beta v1\n", "beta SKILL.md")


def verify_determinism(list_dir: Path, attrset_dir: Path, reversed_dir: Path) -> None:
    base_manifest = (list_dir / "manifest.json").read_bytes()
    assert_eq(
        (attrset_dir / "manifest.json").read_bytes(),
        base_manifest,
        "list vs attrset manifest.json determinism",
    )
    assert_eq(
        (reversed_dir / "manifest.json").read_bytes(),
        base_manifest,
        "reordered list manifest.json determinism",
    )
    for skill_name in ("alpha", "beta", "gamma"):
        rel = f"zips/{skill_name}.zip"
        base_zip = (list_dir / rel).read_bytes()
        assert_eq((attrset_dir / rel).read_bytes(), base_zip, f"list vs attrset {rel}")
        assert_eq((reversed_dir / rel).read_bytes(), base_zip, f"reordered {rel}")


def verify_incremental_diff(
    v1_skills: dict[str, dict[str, str]],
    v2_skills: dict[str, dict[str, str]],
    v1_dir: Path,
    v2_dir: Path,
) -> None:
    assert_true(
        v1_skills["alpha"]["zip_sha256"] != v2_skills["alpha"]["zip_sha256"],
        "updating alpha must change alpha zip_sha256",
    )
    assert_true(
        v1_skills["alpha"]["store_hash"] != v2_skills["alpha"]["store_hash"],
        "updating alpha must change alpha store_hash",
    )
    assert_true(
        (v1_dir / "zips/alpha.zip").read_bytes() != (v2_dir / "zips/alpha.zip").read_bytes(),
        "updating alpha must change alpha.zip bytes",
    )

    for unchanged in ("beta", "gamma"):
        assert_eq(
            v1_skills[unchanged],
            v2_skills[unchanged],
            f"unchanged skill {unchanged} manifest entry must stay identical",
        )
        assert_eq(
            (v1_dir / f"zips/{unchanged}.zip").read_bytes(),
            (v2_dir / f"zips/{unchanged}.zip").read_bytes(),
            f"unchanged skill {unchanged} ZIP bytes must stay identical",
        )


def parse_args(argv: tuple[str, ...]) -> argparse.Namespace:
    parser = argparse.ArgumentParser(description="Verify Claude.ai skill ZIP outputs.")
    parser.add_argument("--v1-list", required=True, type=Path)
    parser.add_argument("--v1-attrset", required=True, type=Path)
    parser.add_argument("--v1-reversed", required=True, type=Path)
    parser.add_argument("--v2-list", required=True, type=Path)
    parser.add_argument("--default-pkg", required=True, type=Path)
    return parser.parse_args(argv)


def main(argv: tuple[str, ...]) -> int:
    args = parse_args(argv)
    synthetic_names = ("alpha", "beta", "gamma")

    v1_skills = verify_package(args.v1_list, synthetic_names)
    verify_package(args.v1_attrset, synthetic_names)
    verify_package(args.v1_reversed, synthetic_names)
    v2_skills = verify_package(args.v2_list, synthetic_names)

    verify_synthetic_contents(args.v1_list)
    verify_determinism(args.v1_list, args.v1_attrset, args.v1_reversed)
    verify_incremental_diff(v1_skills, v2_skills, args.v1_list, args.v2_list)

    verify_package(args.default_pkg, EXPECTED_DEFAULT_SKILLS)
    return 0


if __name__ == "__main__":
    raise SystemExit(main(tuple(sys.argv[1:])))
