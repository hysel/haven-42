#!/usr/bin/env python3
"""Test the actual consumer archive, including extraction-created directories."""
from __future__ import annotations

import argparse
import os
from pathlib import Path, PurePosixPath
import subprocess
import tarfile
import tempfile
import zipfile

ROOT = Path(__file__).resolve().parents[1]
ALLOWED = {"haven42.exe", "haven42", "_internal", "licenses", "Haven42-Data",
           "Haven42-Logs", "LICENSE.txt", "THIRD-PARTY-NOTICES.txt", "DEVELOPMENT-BUILD.txt"}


def extract(archive: Path, destination: Path) -> Path:
    def check(names):
        for name in names:
            path = PurePosixPath(name)
            if path.suffix.casefold() in {".py", ".ps1", ".sh", ".spec", ".csproj", ".sln"}:
                raise ValueError(f"source-file-in-user-package:{name}")
            if ("\\" in name or ":" in name or ".." in path.parts
                    or not path.parts or path.parts[0] != "Haven42"
                    or (len(path.parts) > 1 and path.parts[1] not in ALLOWED)):
                raise ValueError(f"unexpected-user-package-entry:{name}")
    if archive.suffix == ".zip":
        with zipfile.ZipFile(archive) as package:
            check(package.namelist())
            if any((entry.external_attr >> 16) & 0o170000 == 0o120000
                   for entry in package.infolist()):
                raise ValueError("archive-symlink")
            package.extractall(destination)
    else:
        with tarfile.open(archive, "r:gz") as package:
            check(package.getnames())
            if any(not (entry.isfile() or entry.isdir()) for entry in package):
                raise ValueError("archive-special-file")
            package.extractall(destination, filter="data")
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
