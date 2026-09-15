#!/usr/bin/env python3
"""Candidate Bandit gate. Not a CodeQL-equivalent data-flow analysis.

No baseline files, file/rule exclusions, or nosec suppressions. Only exact,
source-hash-bound reviewed medium findings may be excepted; new medium/high
findings block and low findings remain counted. Missing tooling, parse errors, partial coverage,
unknown severity and malformed output all block. Nothing is uploaded.
"""
from __future__ import annotations

import importlib.metadata
import hashlib
import json
from pathlib import Path
import subprocess
import sys
import tempfile


ROOT = Path(__file__).resolve().parents[1]
VERSION = "1.9.4"


class ScanError(ValueError):
    pass


def validate_report(raw: str, returncode: int, targets: list[Path]) -> list[dict]:
    try:
        report = json.loads(raw)
        if returncode not in (0, 1) or not isinstance(report, dict):
            raise ScanError("scanner-process-failed")
        if report.get("errors") != []:
            raise ScanError("scanner-parse-errors")
        metrics, findings = report["metrics"], report["results"]
        if not isinstance(metrics, dict) or not isinstance(findings, list):
            raise ScanError("invalid-report-shape")
        expected = {path.resolve() for path in targets}
        if {Path(key).resolve() for key in metrics if key != "_totals"} != expected:
            raise ScanError("incomplete-scan-coverage")
        totals = metrics["_totals"]
        for severity in ("LOW", "MEDIUM", "HIGH", "UNDEFINED"):
            count = totals[f"SEVERITY.{severity}"]
            if type(count) is not int or count < 0 or count != sum(
                isinstance(item, dict) and item.get("issue_severity") == severity for item in findings
            ):
                raise ScanError("scanner-count-disagreement")
        if returncode != int(bool(findings)):
            raise ScanError("scanner-exit-report-disagreement")
        for finding in findings:
            if (
                not isinstance(finding, dict)
                or finding.get("issue_severity") not in {"LOW", "MEDIUM", "HIGH"}
                or not isinstance(finding.get("test_id"), str)
                or type(finding.get("line_number")) is not int
                or finding["line_number"] < 1
                or Path(finding["filename"]).resolve() not in expected
            ):
                raise ScanError("invalid-finding")
        return findings
    except (KeyError, TypeError, json.JSONDecodeError) as error:
        raise ScanError("malformed-scanner-report") from error


def scan(targets: list[Path]) -> list[dict]:
    if not targets:
        raise ScanError("empty-target-list")
    try:
        if importlib.metadata.version("bandit") != VERSION:
            raise ScanError("unexpected-scanner-version")
    except importlib.metadata.PackageNotFoundError as error:
        raise ScanError("scanner-not-installed") from error
    findings = []
    # Empty cwd prevents a repository .bandit file from injecting exclusions.
    with tempfile.TemporaryDirectory(prefix="haven42-bandit-gate-") as temporary:
        for index in range(0, len(targets), 32):
            chunk = targets[index:index + 32]
            try:
                result = subprocess.run(
                    [sys.executable, "-I", "-m", "bandit", "--ignore-nosec",
                     "--quiet", "--format", "json", *map(str, chunk)],
                    cwd=temporary, capture_output=True, text=True, encoding="utf-8",
                    timeout=120, check=False,
                )
            except (OSError, subprocess.TimeoutExpired) as error:
                raise ScanError("scanner-execution-failed") from error
            findings.extend(validate_report(result.stdout, result.returncode, chunk))
    return findings


def unreviewed(findings: list[dict], registry: dict, root: Path) -> list[dict]:
    if (registry.get("schemaVersion") != 1 or registry.get("scanner") != "bandit"
            or registry.get("scannerVersion") != VERSION or not isinstance(registry.get("exceptions"), list)):
        raise ScanError("invalid-exception-registry")
    remaining = [item for item in findings if item["issue_severity"] != "LOW"]
    seen = set()
    for entry in registry["exceptions"]:
        if not isinstance(entry, dict) or set(entry) != {"path", "rule", "line", "sourceSha256", "severity", "reason"}:
            raise ScanError("invalid-exception-entry")
        if (not isinstance(entry["path"], str) or "\\" in entry["path"]
                or Path(entry["path"]).is_absolute() or ".." in entry["path"].split("/")
                or type(entry["line"]) is not int or entry["line"] < 1):
            raise ScanError("unsafe-exception-entry")
        path = root / entry["path"]
        if (not isinstance(entry["reason"], str) or len(entry["reason"]) < 30
                or entry["severity"] != "MEDIUM" or path.is_symlink()
                or not path.resolve().is_relative_to(root.resolve())):
            raise ScanError("unsafe-exception-entry")
        digest = hashlib.sha256(path.read_text(encoding="utf-8").encode("utf-8")).hexdigest()
        if digest != entry["sourceSha256"]:
            raise ScanError("exception-source-changed")
        key = (entry["path"], entry["rule"], entry["line"])
        if key in seen:
            raise ScanError("duplicate-exception")
        seen.add(key)
        matches = [item for item in remaining if Path(item["filename"]).resolve() == path.resolve()
                   and item["test_id"] == entry["rule"] and item["line_number"] == entry["line"]
                   and item["issue_severity"] == entry["severity"]]
        if len(matches) != 1:
            raise ScanError("stale-or-ambiguous-exception")
        remaining.remove(matches[0])
    return remaining


def main() -> int:
    try:
        result = subprocess.run(
            ["git", "ls-files", "-z", "--", "*.py"], cwd=ROOT,
            capture_output=True, check=True, timeout=30,
        )
        targets = [ROOT / value.decode("utf-8") for value in result.stdout.split(b"\0") if value]
        if any(path.is_symlink() or not path.is_file() or not path.resolve().is_relative_to(ROOT) for path in targets):
            raise ScanError("unsafe-scan-target")
        findings = scan(targets)
        registry = json.loads((ROOT / "config/python-security-exceptions.json").read_text(encoding="utf-8"))
        blocking = unreviewed(findings, registry, ROOT)
        for item in blocking:
            relative = Path(item["filename"]).resolve().relative_to(ROOT).as_posix()
            print(f'{relative}:{item["line_number"]}: {item["test_id"]} {item["issue_severity"]}')
        print(f"Bandit {VERSION}: files={len(targets)}, findings={len(findings)}, reviewed={len(registry['exceptions'])}, blocking={len(blocking)}")
        return int(bool(blocking))
    except (ScanError, OSError, ValueError, subprocess.SubprocessError) as error:
        reason = str(error) if isinstance(error, ScanError) else "security-scan-incomplete"
        print(f"Security scan failed: {reason}", file=sys.stderr)
        return 2


if __name__ == "__main__":
    raise SystemExit(main())
