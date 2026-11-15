#!/usr/bin/env python3
from __future__ import annotations

import importlib.util
import copy
import hashlib
import json
from pathlib import Path
import tempfile
import unittest
from unittest.mock import patch
import yaml


SPEC = importlib.util.spec_from_file_location("security_scan", Path(__file__).with_name("run-python-security-scan.py"))
assert SPEC and SPEC.loader
SCAN = importlib.util.module_from_spec(SPEC)
SPEC.loader.exec_module(SCAN)


class UniqueKeyLoader(yaml.SafeLoader):
    """Match GitHub's rejection of duplicate mapping keys, not last-key-wins."""

    def construct_mapping(self, node, deep=False):
        self.flatten_mapping(node)
        keys = set()
        for key_node, _value in node.value:
            key = self.construct_object(key_node, deep=deep)
            if key in keys:
                raise yaml.constructor.ConstructorError(
                    "mapping", node.start_mark, f"duplicate key: {key!r}", key_node.start_mark)
            keys.add(key)
        return super().construct_mapping(node, deep=deep)


def load_unique_yaml(text):
    loader = UniqueKeyLoader(text)
    try:
        return loader.get_single_data()
    finally:
        loader.dispose()


class ScannerTests(unittest.TestCase):
    def test_duplicate_yaml_keys_fail_closed(self):
        for document in (
            "jobs:\n  build:\n    runs-on: windows-2025\n    runs-on: ubuntu-24.04\n",
            "matrix:\n  include:\n    - archive: first.zip\n      archive: second.zip\n",
        ):
            with self.assertRaises(yaml.constructor.ConstructorError):
                load_unique_yaml(document)
        load_unique_yaml("jobs:\n  build:\n    steps:\n      - run: |\n          echo 'key: value'\n          echo 'key: other'\n")

    def test_workflow_yaml_and_executable_scan_steps(self):
        # Parse YAML, not just text markers: a colon in an unquoted shell command
        # can prevent GitHub from starting the entire workflow.
        root = Path(__file__).resolve().parents[1]
        for path in (root / ".github/workflows").glob("*.yml"):
            document = load_unique_yaml(path.read_text(encoding="utf-8"))
            self.assertIsInstance(document["jobs"], dict)
            if path.name == "alpha2-candidate.yml":
                runs = [step.get("run", "") for step in document["jobs"]["build-candidate"]["steps"]]
                self.assertEqual(sum("scripts/test-user-package.py" in run for run in runs), 1)
        workflow = yaml.safe_load((root / ".github/workflows/codeql.yml").read_text(encoding="utf-8"))
        self.assertEqual(workflow["permissions"], {"contents": "read"})
        self.assertEqual(set(workflow["jobs"]), {"security-python"})
        job = workflow["jobs"]["security-python"]
        self.assertEqual(job["permissions"], {"contents": "read"})
        commands = [step["run"].strip() for step in job["steps"] if "run" in step]
        self.assertEqual(commands, [
            "python -m pip install --disable-pip-version-check --require-hashes --only-binary=:all: -r .github/requirements-security.txt",
            "python scripts/test-python-security-scan.py",
            "python scripts/test-http-transport.py",
            "python scripts/run-python-security-scan.py",
        ])

    def test_exceptions_are_exact_and_stale_entries_fail(self):
        with tempfile.TemporaryDirectory(prefix="haven42-exception-fixture-") as temporary:
            root = Path(temporary)
            path = root / "fixture.py"
            path.write_text("value = 1\n", encoding="utf-8")
            finding = {"filename": str(path), "test_id": "B108", "line_number": 1, "issue_severity": "MEDIUM"}
            entry = {"path": "fixture.py", "rule": "B108", "line": 1, "severity": "MEDIUM",
                     "sourceSha256": hashlib.sha256(b"value = 1\n").hexdigest(),
                     "reason": "Synthetic source-bound exception used only to test validation."}
            registry = {"schemaVersion": 1, "scanner": "bandit", "scannerVersion": SCAN.VERSION, "exceptions": [entry]}
            self.assertEqual(SCAN.unreviewed([finding], registry, root), [])
            extra = {**finding, "line_number": 2}
            self.assertEqual(SCAN.unreviewed([finding, extra], registry, root), [extra])
            for field, value in (("sourceSha256", "0" * 64), ("line", 2), ("rule", "B999"), ("severity", "HIGH")):
                mutated = copy.deepcopy(registry)
                mutated["exceptions"][0][field] = value
                with self.assertRaises(SCAN.ScanError):
                    SCAN.unreviewed([finding], mutated, root)
            with self.assertRaises(SCAN.ScanError):
                SCAN.unreviewed([], registry, root)
            duplicate = {**registry, "exceptions": [entry, entry]}
            with self.assertRaises(SCAN.ScanError):
                SCAN.unreviewed([finding], duplicate, root)

    def test_report_fails_closed(self):
        target = Path(__file__).resolve()
        totals = {f"SEVERITY.{name}": 0 for name in ("LOW", "MEDIUM", "HIGH", "UNDEFINED")}
        good = {"errors": [], "metrics": {str(target): {}, "_totals": totals}, "results": []}
        self.assertEqual(SCAN.validate_report(json.dumps(good), 0, [target]), [])
        for report, code in (
            ({}, 0), ({**good, "errors": ["parse failure"]}, 0),
            ({**good, "metrics": {"_totals": {}}}, 0), (good, 1), (good, 2),
            ({**good, "results": [{}]}, 1),
            ({**good, "metrics": {str(target): {}, "_totals": {**totals, "SEVERITY.MEDIUM": 1}}}, 0),
        ):
            with self.subTest(report=report), self.assertRaises(SCAN.ScanError):
                SCAN.validate_report(json.dumps(report), code, [target])
        with self.assertRaises(SCAN.ScanError):
            SCAN.validate_report("not JSON", 0, [target])

    def test_missing_tool_and_empty_scan_fail(self):
        with self.assertRaises(SCAN.ScanError):
            SCAN.scan([])
        with patch.object(SCAN.importlib.metadata, "version", side_effect=SCAN.importlib.metadata.PackageNotFoundError):
            with self.assertRaisesRegex(SCAN.ScanError, "scanner-not-installed"):
                SCAN.scan([Path(__file__).resolve()])

    def test_real_scanner_detects_code_without_running_it(self):
        with tempfile.TemporaryDirectory(prefix="haven42-bandit-fixtures-") as temporary:
            root = Path(temporary)
            clean = root / "clean.py"
            hostile = root / "hostile.py"
            malformed = root / "malformed.py"
            clean.write_text("value = 1\n", encoding="utf-8")
            hostile.write_text("exec(input())  # nosec B102\n", encoding="utf-8")
            malformed.write_text("def broken(:\n", encoding="utf-8")
            self.assertEqual(SCAN.scan([clean]), [])
            findings = SCAN.scan([hostile])
            self.assertTrue(any(item["test_id"] == "B102" and item["issue_severity"] == "MEDIUM" for item in findings))
            with self.assertRaises(SCAN.ScanError):
                SCAN.scan([malformed])


if __name__ == "__main__":
    unittest.main()
