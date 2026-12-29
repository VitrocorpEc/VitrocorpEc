#!/usr/bin/env python3
"""Read-only Academy CI checks: HTML inline JS syntax and migration metadata."""
from __future__ import annotations

import csv
import re
import subprocess
import sys
import tempfile
from html.parser import HTMLParser
from pathlib import Path

MIGRATION_NAME = re.compile(r"^(?P<version>\d{14})_(?P<name>[a-z0-9_]+)\.sql$")
MANIFEST_PATH = Path("supabase/reconciliation/production-migration-ledger-20261229.csv")
SKIP_SCRIPT_TYPES = {
    "application/json",
    "application/ld+json",
    "importmap",
    "speculationrules",
}


class InlineScriptParser(HTMLParser):
    """Collect inline JavaScript while ignoring JSON data and external scripts."""

    def __init__(self) -> None:
        super().__init__(convert_charrefs=True)
        self._inside_script = False
        self._is_external = False
        self._is_javascript = True
        self._buffer: list[str] = []
        self.scripts: list[str] = []

    def handle_starttag(self, tag: str, attrs: list[tuple[str, str | None]]) -> None:
        if tag.lower() != "script":
            return
        values = {key.lower(): value for key, value in attrs}
        script_type = (values.get("type") or "").strip().lower()
        self._inside_script = True
        self._is_external = "src" in values
        self._is_javascript = script_type not in SKIP_SCRIPT_TYPES
        self._buffer = []

    def handle_data(self, data: str) -> None:
        if self._inside_script and self._is_javascript and not self._is_external:
            self._buffer.append(data)

    def handle_endtag(self, tag: str) -> None:
        if tag.lower() != "script" or not self._inside_script:
            return
        code = "".join(self._buffer)
        if self._is_javascript and not self._is_external and code.strip():
            self.scripts.append(code)
        self._inside_script = False
        self._is_external = False
        self._is_javascript = True
        self._buffer = []


def tracked_html_files() -> list[Path]:
    try:
        result = subprocess.run(
            ["git", "ls-files", "-z", "--", "*.html"],
            check=True,
            capture_output=True,
        )
        paths = [Path(item.decode("utf-8")) for item in result.stdout.split(b"\0") if item]
    except (FileNotFoundError, subprocess.CalledProcessError):
        paths = sorted(Path(".").rglob("*.html"))
    return [\n        path for path in paths\n        if path.is_file() and (path.name == "academy.html" or path.stem.startswith("academy-"))\n    ]


def check_html_and_javascript() -> tuple[int, int]:
    html_files = tracked_html_files()
    if not html_files:
        raise RuntimeError("No tracked Academy HTML files were found.")

    checked_scripts = 0
    with tempfile.TemporaryDirectory(prefix="academy-ci-") as temp_dir:
        temp_root = Path(temp_dir)
        for index, html_path in enumerate(html_files):
            try:
                source = html_path.read_text(encoding="utf-8")
            except UnicodeDecodeError as exc:
                raise RuntimeError(f"{html_path}: file is not valid UTF-8: {exc}") from exc

            parser = InlineScriptParser()
            parser.feed(source)
            parser.close()

            for script_index, script in enumerate(parser.scripts, start=1):
                candidate = temp_root / f"html-{index}-script-{script_index}.mjs"
                candidate.write_text(script, encoding="utf-8")
                result = subprocess.run(
                    ["node", "--check", str(candidate)],
                    text=True,
                    capture_output=True,
                )
                if result.returncode != 0:
                    detail = (result.stderr or result.stdout).strip()
                    raise RuntimeError(
                        f"JavaScript syntax check failed: {html_path}, inline script "
                        f"{script_index}\n{detail}"
                    )
                checked_scripts += 1

    print(
        f"PASS: UTF-8 checked in {len(html_files)} HTML files; "
        f"Node syntax checked in {checked_scripts} inline JavaScript blocks."
    )
    return len(html_files), checked_scripts


def check_migration_filenames() -> int:
    migration_dir = Path("supabase/migrations")
    if not migration_dir.exists():
        print("INFO: supabase/migrations is absent; filename check skipped.")
        return 0

    files = sorted(migration_dir.glob("*.sql"))
    versions: dict[str, Path] = {}
    errors: list[str] = []

    for path in files:
        match = MIGRATION_NAME.fullmatch(path.name)
        if not match:
            errors.append(
                f"{path}: expected <14-digit-version>_<lowercase_name>.sql"
            )
            continue
        version = match.group("version")
        if version in versions:
            errors.append(
                f"Duplicate migration version {version}: {versions[version]} and {path}"
            )
        else:
            versions[version] = path

    if errors:
        raise RuntimeError("Migration filename/duplicate checks failed:\n- " + "\n- ".join(errors))

    print(f"PASS: {len(files)} SQL migration filenames valid; no duplicate versions.")
    return len(files)


def check_production_manifest() -> int:
    if not MANIFEST_PATH.exists():
        print("INFO: Production migration manifest absent on this branch; manifest check skipped.")
        return 0

    errors: list[str] = []
    seen_versions: set[str] = set()
    seen_paths: set[str] = set()

    with MANIFEST_PATH.open("r", encoding="utf-8-sig", newline="") as handle:
        reader = csv.DictReader(handle)
        required = {"version", "name", "repository_path"}
        if not reader.fieldnames or not required.issubset(set(reader.fieldnames)):
            raise RuntimeError(
                f"{MANIFEST_PATH}: required CSV columns are {sorted(required)}"
            )

        row_count = 0
        for line_number, row in enumerate(reader, start=2):
            row_count += 1
            version = (row.get("version") or "").strip()
            name = (row.get("name") or "").strip()
            repository_path = (row.get("repository_path") or "").strip()

            if not re.fullmatch(r"\d{14}", version):
                errors.append(f"{MANIFEST_PATH}:{line_number}: invalid version {version!r}")
                continue
            if version in seen_versions:
                errors.append(f"{MANIFEST_PATH}:{line_number}: duplicate version {version}")
            seen_versions.add(version)

            if repository_path in seen_paths:
                errors.append(
                    f"{MANIFEST_PATH}:{line_number}: duplicate repository_path {repository_path}"
                )
            seen_paths.add(repository_path)

            match = MIGRATION_NAME.fullmatch(Path(repository_path).name)
            if not match:
                errors.append(
                    f"{MANIFEST_PATH}:{line_number}: invalid migration path {repository_path!r}"
                )
                continue
            if match.group("version") != version:
                errors.append(
                    f"{MANIFEST_PATH}:{line_number}: version does not match filename"
                )
            if match.group("name") != name:
                errors.append(
                    f"{MANIFEST_PATH}:{line_number}: name does not match filename"
                )
            if not Path(repository_path).is_file():
                errors.append(
                    f"{MANIFEST_PATH}:{line_number}: referenced file does not exist: "
                    f"{repository_path}"
                )

    if errors:
        raise RuntimeError("Production manifest checks failed:\n- " + "\n- ".join(errors))

    print(
        f"PASS: {row_count} Production manifest rows have unique versions/paths "
        "and resolve to matching local SQL filenames."
    )
    return row_count


def main() -> int:
    try:
        check_html_and_javascript()
        check_migration_filenames()
        check_production_manifest()
    except (RuntimeError, OSError, csv.Error) as exc:
        print(f"FAIL: {exc}", file=sys.stderr)
        return 1
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
