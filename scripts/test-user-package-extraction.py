#!/usr/bin/env python3
"""Regression tests for consumer-package extraction, without launching an app."""
import importlib.util
import io
from pathlib import Path
import stat
import tarfile
import tempfile
import unittest
from unittest.mock import patch
import zipfile

SPEC = importlib.util.spec_from_file_location("user_package", Path(__file__).with_name("test-user-package.py"))
MODULE = importlib.util.module_from_spec(SPEC)
SPEC.loader.exec_module(MODULE)


class ExtractionTests(unittest.TestCase):
    def test_metadata_cannot_populate_unclaimed_setup_folder(self):
        from model_catalog_search import ModelSizeCache
        with tempfile.TemporaryDirectory() as name:
            root = Path(name) / "Haven42-Data"
            cache = ModelSizeCache(root, persistence_allowed=lambda: False)
            self.assertIs(cache.update({"example:q4": 86_000_000}), False)
            self.assertFalse(root.exists())
            self.assertEqual(cache.get("example:q4"), 86_000_000)
            cache.persistence_allowed = lambda: True
            self.assertIs(cache.update({"example:q4": 86_000_000}), True)
            self.assertEqual(ModelSizeCache(root).get("example:q4"), 86_000_000)

    def zip(self, folder, extra=None):
        archive = folder / "app.zip"
        with zipfile.ZipFile(archive, "w") as output:
            output.writestr("Haven42/haven42.exe", b"synthetic executable")
            output.writestr("Haven42/Haven42-Data/", b"")
            output.writestr("Haven42/Haven42-Logs/", b"")
            if extra is not None:
                output.writestr(extra, b"synthetic")
        return archive

    def test_clean_zip_and_tar(self):
        with tempfile.TemporaryDirectory() as name:
            root = Path(name)
            out = root / "zip-out"
            out.mkdir()
            self.assertEqual(MODULE.extract(self.zip(root), out).name, "haven42.exe")
            archive = root / "app.tar.gz"
            with tarfile.open(archive, "w:gz") as package:
                for directory in ("Haven42", "Haven42/Haven42-Data", "Haven42/Haven42-Logs"):
                    entry = tarfile.TarInfo(directory)
                    entry.type = tarfile.DIRTYPE
                    package.addfile(entry)
                entry = tarfile.TarInfo("Haven42/haven42")
                entry.mode, entry.size = 0o755, 4
                package.addfile(entry, io.BytesIO(b"test"))
            out = root / "tar-out"
            out.mkdir()
            self.assertEqual(MODULE.extract(archive, out).read_bytes(), b"test")

    def test_hostile_names_and_source_files(self):
        for bad in ("../escaped", "/Haven42/escaped", "Haven42/../escaped",
                    "Haven42/evil.py", "Haven42/_internal/evil.ps1", "Haven42/unknown",
                    "Haven42/C:escaped", "Haven42/..\\escaped"):
            with self.subTest(bad=bad), tempfile.TemporaryDirectory() as name:
                root = Path(name)
                out = root / "out"
                out.mkdir()
                with self.assertRaises(ValueError):
                    MODULE.extract(self.zip(root, bad), out)
                self.assertEqual(list(out.iterdir()), [])

    def test_archive_links_rejected(self):
        with tempfile.TemporaryDirectory() as name:
            root = Path(name)
            archive = self.zip(root)
            link = zipfile.ZipInfo("Haven42/_internal/link")
            link.create_system = 3
            link.external_attr = (stat.S_IFLNK | 0o777) << 16
            with zipfile.ZipFile(archive, "a") as package:
                package.writestr(link, "../../outside")
            out = root / "out"
            out.mkdir()
            with self.assertRaises(ValueError):
                MODULE.extract(archive, out)
            self.assertEqual(list(out.iterdir()), [])

    def test_limits_and_existing_data_rejected(self):
        with tempfile.TemporaryDirectory() as name:
            root = Path(name)
            archive = self.zip(root)
            out = root / "out"
            out.mkdir()
            for key, value in (("MAX_FILES", 1), ("MAX_BYTES", 1)):
                with patch.object(MODULE, key, value), self.assertRaises(ValueError):
                    MODULE.extract(archive, out)
            (out / "owner-data.txt").write_text("keep", encoding="utf-8")
            with self.assertRaises(ValueError):
                MODULE.extract(archive, out)
            self.assertEqual((out / "owner-data.txt").read_text(), "keep")


if __name__ == "__main__":
    unittest.main()
