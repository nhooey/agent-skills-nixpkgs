#!/usr/bin/env python3
"""Build Claude.ai-layout skill ZIPs and a deterministic manifest.json."""

from __future__ import annotations

import argparse
import hashlib
import json
import os
import stat
import sys
import zipfile
from dataclasses import dataclass
from pathlib import Path

FIXED_ZIP_DATE_TIME: tuple[int, int, int, int, int, int] = (1980, 1, 1, 0, 0, 0)
MANIFEST_SCHEMA_VERSION: int = 1
SKILL_SUBDIRS: tuple[str, ...] = ("share/agent-skills", "share/claude-skills")


@dataclass(frozen=True, slots=True)
class SkillSource:
    name: str
    resolved_dir: Path
    store_path: str
    store_hash: str


@dataclass(frozen=True, slots=True)
class FileEntry:
    arcname: str
    source_path: Path
    is_executable: bool


@dataclass(frozen=True, slots=True)
class ManifestEntry:
    name: str
    zip: str
    zip_filename: str
    zip_sha256: str
    store_path: str
    store_hash: str

    def to_dict(self) -> dict[str, str]:
        return {
            "name": self.name,
            "store_hash": self.store_hash,
            "store_path": self.store_path,
            "zip": self.zip,
            "zip_filename": self.zip_filename,
            "zip_sha256": self.zip_sha256,
        }


def extract_store_identity(resolved_path: Path, store_dir: str) -> tuple[str, str]:
    """Return (store_path, store_hash) for a path inside the Nix store."""
    normalized_store = store_dir.rstrip("/")
    prefix = f"{normalized_store}/"
    path_str = resolved_path.as_posix()
    if not path_str.startswith(prefix):
        return (path_str, "")
    remainder = path_str[len(prefix) :]
    top_entry = remainder.split("/", 1)[0]
    store_path = f"{normalized_store}/{top_entry}"
    store_hash = top_entry.split("-", 1)[0] if "-" in top_entry else top_entry
    return (store_path, store_hash)


def build_manifest_document(entries: tuple[ManifestEntry, ...]) -> dict[str, object]:
    """Build the deterministic JSON-serializable manifest structure."""
    ordered = sorted(entries, key=lambda entry: entry.name)
    return {
        "schema_version": MANIFEST_SCHEMA_VERSION,
        "skills": {entry.name: entry.to_dict() for entry in ordered},
    }


def format_manifest_json(entries: tuple[ManifestEntry, ...]) -> str:
    """Serialize manifest entries to deterministic pretty-printed JSON."""
    return json.dumps(build_manifest_document(entries), indent=2, sort_keys=True) + "\n"


def make_zip_info(arcname: str, is_executable: bool) -> zipfile.ZipInfo:
    """Create a deterministic ZipInfo with normalized timestamps and permissions."""
    info = zipfile.ZipInfo(filename=arcname, date_time=FIXED_ZIP_DATE_TIME)
    info.compress_type = zipfile.ZIP_DEFLATED
    info.create_system = 3  # Unix
    unix_mode = 0o100755 if is_executable else 0o100644
    info.external_attr = unix_mode << 16
    return info


def find_skills_root(drv_path: Path) -> Path:
    """Locate share/agent-skills or share/claude-skills inside a derivation."""
    for rel in SKILL_SUBDIRS:
        candidate = drv_path / rel
        if candidate.is_dir():
            return candidate
    raise ValueError(
        f"derivation {drv_path} contains neither share/agent-skills nor share/claude-skills"
    )


def discover_skills_in_derivation(
    drv_path: Path, store_dir: str
) -> tuple[SkillSource, ...]:
    """Discover all valid skill folders inside one skill derivation."""
    skills_root = find_skills_root(drv_path)
    discovered = tuple(
        SkillSource(
            name=child.name,
            resolved_dir=resolved,
            store_path=store_path,
            store_hash=store_hash,
        )
        for child in sorted(skills_root.iterdir(), key=lambda p: p.name)
        if child.is_dir() and (child / "SKILL.md").is_file()
        for resolved in (child.resolve(),)
        for store_path, store_hash in (extract_store_identity(resolved, store_dir),)
    )
    if not discovered:
        raise ValueError(f"derivation {drv_path} contains no skill directories with SKILL.md")
    return discovered


def discover_all_skills(
    drv_paths: tuple[Path, ...], store_dir: str
) -> tuple[SkillSource, ...]:
    """Discover and deduplicate skills across all input derivations."""
    by_name: dict[str, SkillSource] = {}
    for drv_path in drv_paths:
        for skill in discover_skills_in_derivation(drv_path, store_dir):
            if skill.name in by_name:
                existing = by_name[skill.name]
                raise ValueError(
                    f"duplicate skill '{skill.name}' from {existing.resolved_dir} and {skill.resolved_dir}"
                )
            by_name[skill.name] = skill
    return tuple(by_name[name] for name in sorted(by_name))


def collect_skill_files(
    skill_name: str, root_dir: Path
) -> tuple[FileEntry, ...]:
    """Collect all regular files under root_dir, dereferencing symlinks safely."""
    collected: list[FileEntry] = []

    def walk(current_dir: Path, rel_prefix: str, ancestors: frozenset[tuple[int, int]]) -> None:
        dir_stat = os.stat(current_dir)
        dir_key = (dir_stat.st_dev, dir_stat.st_ino)
        if dir_key in ancestors:
            raise ValueError(f"symlink cycle detected at {current_dir}")
        next_ancestors = ancestors | {dir_key}

        entries = sorted(current_dir.iterdir(), key=lambda p: p.name)
        for entry in entries:
            entry_stat = os.stat(entry)
            rel_path = f"{rel_prefix}/{entry.name}" if rel_prefix else entry.name
            if stat.S_ISDIR(entry_stat.st_mode):
                walk(entry, rel_path, next_ancestors)
            elif stat.S_ISREG(entry_stat.st_mode):
                is_exec = bool(entry_stat.st_mode & (stat.S_IXUSR | stat.S_IXGRP | stat.S_IXOTH))
                collected.append(
                    FileEntry(
                        arcname=f"{skill_name}/{rel_path}",
                        source_path=entry,
                        is_executable=is_exec,
                    )
                )
            else:
                raise ValueError(f"unsupported file type in skill '{skill_name}': {entry}")

    walk(root_dir, "", frozenset())
    return tuple(collected)


def write_skill_zip(skill: SkillSource, zips_dir: Path) -> ManifestEntry:
    """Write a deterministic Claude.ai-layout ZIP for one skill and return its manifest entry."""
    zip_filename = f"{skill.name}.zip"
    zip_rel_path = f"zips/{zip_filename}"
    zip_out_path = zips_dir / zip_filename

    files = collect_skill_files(skill.name, skill.resolved_dir)
    with zipfile.ZipFile(zip_out_path, mode="w", compression=zipfile.ZIP_DEFLATED) as zf:
        for file_entry in files:
            info = make_zip_info(file_entry.arcname, file_entry.is_executable)
            data = file_entry.source_path.read_bytes()
            zf.writestr(info, data)

    zip_sha256 = hashlib.sha256(zip_out_path.read_bytes()).hexdigest()
    return ManifestEntry(
        name=skill.name,
        zip=zip_rel_path,
        zip_filename=zip_filename,
        zip_sha256=zip_sha256,
        store_path=skill.store_path,
        store_hash=skill.store_hash,
    )


def parse_args(argv: tuple[str, ...]) -> argparse.Namespace:
    parser = argparse.ArgumentParser(
        description="Build Claude.ai-layout skill ZIPs and manifest.json."
    )
    parser.add_argument("--out", required=True, type=Path, help="Output directory ($out)")
    parser.add_argument(
        "--store-dir",
        default="/nix/store",
        help="Nix store directory prefix for extracting store hashes",
    )
    parser.add_argument(
        "--skill-paths-file",
        required=True,
        type=Path,
        help="File containing one skill derivation store path per line",
    )
    return parser.parse_args(argv)


def main(argv: tuple[str, ...]) -> int:
    args = parse_args(argv)
    raw_lines = args.skill_paths_file.read_text(encoding="utf-8").splitlines()
    drv_paths = tuple(Path(line.strip()) for line in raw_lines if line.strip())

    skills = discover_all_skills(drv_paths, args.store_dir)

    out_dir: Path = args.out
    zips_dir = out_dir / "zips"
    zips_dir.mkdir(parents=True, exist_ok=True)

    manifest_entries = tuple(write_skill_zip(skill, zips_dir) for skill in skills)
    (out_dir / "manifest.json").write_text(
        format_manifest_json(manifest_entries), encoding="utf-8"
    )
    return 0


if __name__ == "__main__":
    try:
        raise SystemExit(main(tuple(sys.argv[1:])))
    except ValueError as err:
        print(f"error: {err}", file=sys.stderr)
        raise SystemExit(1) from err
