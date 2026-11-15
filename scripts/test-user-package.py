#!/usr/bin/env python3
"""Test the actual consumer archive, including extraction-created directories."""
from __future__ import annotations

import argparse
import os
from pathlib import Path, PurePosixPath
import subprocess
import stat
import tarfile
import tempfile
import zipfile

ROOT = Path(__file__).resolve().parents[1]
ALLOWED = {"haven42.exe", "haven42", "_internal", "licenses", "Haven42-Data",
           "Haven42-Logs", "LICENSE.txt", "THIRD-PARTY-NOTICES.txt", "DEVELOPMENT-BUILD.txt"}
MAX_FILES = 4096
MAX_BYTES = 512 * 1024 * 1024


def extract(archive: Path, destination: Path) -> Path:
    if destination.is_symlink() or not destination.is_dir() or any(destination.iterdir()):
        raise ValueError("consumer-output-must-be-empty-directory")
    root = destination.resolve(strict=True)
    def check(names):
        seen = set()
        for name in names:
            path = PurePosixPath(name)
            if path.suffix.casefold() in {".py", ".ps1", ".sh", ".spec", ".csproj", ".sln"}:
                raise ValueError(f"source-file-in-user-package:{name}")
            if ("\\" in name or ":" in name or ".." in path.parts
                    or not path.parts or path.parts[0] != "Haven42"
                    or (len(path.parts) > 1 and path.parts[1] not in ALLOWED)):
                raise ValueError(f"unexpected-user-package-entry:{name}")
            normalized = path.as_posix()
            if normalized in seen:
                raise ValueError("archive-duplicate-entry")
            seen.add(normalized)
            if len(seen) > MAX_FILES:
                raise ValueError("archive-too-many-entries")
    def copy_member(name, source, size, mode):
        target = root.joinpath(*PurePosixPath(name).parts)
        if not target.resolve().is_relative_to(root):
            raise ValueError("archive-path-escaped")
        target.parent.mkdir(parents=True, exist_ok=True)
        written = 0
        with target.open("xb") as output:
            while chunk := source.read(min(1024 * 1024, size - written + 1)):
                written += len(chunk)
                if written > size:
                    raise ValueError("archive-size-mismatch")
                output.write(chunk)
        if written != size:
            raise ValueError("archive-size-mismatch")
        target.chmod((mode & 0o777) or 0o644)
    if archive.suffix == ".zip":
        with zipfile.ZipFile(archive) as package:
            check(package.namelist())
            if any(stat.S_IFMT(entry.external_attr >> 16) not in (0, stat.S_IFREG, stat.S_IFDIR)
                   for entry in package.infolist()):
                raise ValueError("archive-special-file")
            if sum(entry.file_size for entry in package.infolist()) > MAX_BYTES:
                raise ValueError("archive-too-large")
            for entry in package.infolist():
                if entry.is_dir():
                    root.joinpath(*PurePosixPath(entry.filename).parts).mkdir(parents=True, exist_ok=True)
                else:
                    with package.open(entry) as source:
                        copy_member(entry.filename, source, entry.file_size, entry.external_attr >> 16)
    else:
        with tarfile.open(archive, "r:gz") as package:
            entries = []
            for entry in package:
                entries.append(entry)
                if len(entries) > MAX_FILES:
                    raise ValueError("archive-too-many-entries")
            check(entry.name for entry in entries)
            if any(not (entry.isfile() or entry.isdir()) for entry in entries):
                raise ValueError("archive-special-file")
            if sum(entry.size for entry in entries) > MAX_BYTES:
                raise ValueError("archive-too-large")
            for entry in entries:
                if entry.isdir():
                    root.joinpath(*PurePosixPath(entry.name).parts).mkdir(parents=True, exist_ok=True)
                else:
                    with package.extractfile(entry) as source:
                        copy_member(entry.name, source, entry.size, entry.mode)
    app = destination / "Haven42"
    executable = app / ("haven42.exe" if archive.suffix == ".zip" else "haven42")
    if not executable.is_file():
        raise ValueError("user-package-executable-missing")
    for name in ("Haven42-Data", "Haven42-Logs"):
        if not (app / name).is_dir() or any((app / name).iterdir()):
            raise ValueError(f"user-package-not-fresh:{name}")
    return executable


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--archive", required=True, type=Path)
    parser.add_argument("--runs", type=int, choices=(1, 2, 3), default=3)
    parser.add_argument("--extract-only", type=Path,
                        help="Prepare an empty consumer-artifact directory after CI validation.")
    args = parser.parse_args()
    if args.extract_only is not None:
        if args.extract_only.exists():
            raise ValueError("consumer-artifact-output-already-exists")
        args.extract_only.mkdir(parents=True)
        extract(args.archive.resolve(), args.extract_only)
        return
    for index in range(args.runs):
        with tempfile.TemporaryDirectory(prefix=f"Haven42 fresh user {index} ") as folder:
            executable = extract(args.archive.resolve(), Path(folder))
            environment = os.environ.copy()
            environment["HAVEN42_TEST_EXECUTABLE"] = str(executable)
            environment["HAVEN42_TEST_WELCOME_KEYBOARD"] = "1" if index == 1 else "0"
            subprocess.run(["node", str(ROOT / "scripts/test-haven42-web-browser.mjs")],
                           cwd=folder, env=environment, check=True, timeout=240)
            print(f"Fresh extracted user package passed: {index + 1}/{args.runs}", flush=True)


if __name__ == "__main__":
    main()
