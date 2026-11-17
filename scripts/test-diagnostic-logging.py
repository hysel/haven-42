#!/usr/bin/env python3
"""Hostile, privacy, lifecycle, and bounds tests for local diagnostics."""

from __future__ import annotations

import importlib.util
import ast
import errno
import json
import os
import stat
from pathlib import Path
import tempfile
from unittest.mock import patch


ROOT = Path(__file__).resolve().parents[1]
SPEC = importlib.util.spec_from_file_location("diagnostic_logging", ROOT / "scripts/diagnostic_logging.py")
assert SPEC and SPEC.loader
LOGS = importlib.util.module_from_spec(SPEC)
SPEC.loader.exec_module(LOGS)


def log_root(parent: Path) -> Path:
    return parent / "Haven42-Logs"


def assert_private(summary: dict) -> None:
    assert summary["storageDirectoryName"] == "Haven42-Logs"
    assert summary["storageScope"] == "inside-extracted-folder"
    assert summary["privacy"] and all(value is False for value in summary["privacy"].values())
    assert len(summary["events"]) <= 100
    expected = {"schemaVersion", "timestamp", "eventId", "category", "code", "outcome", "appVersion"}
    assert all(set(event) == expected for event in summary["events"])


def main() -> int:
    with tempfile.TemporaryDirectory(prefix="haven42-upgraded-diagnostics-") as raw:
        root = log_root(Path(raw))
        older = LOGS.DiagnosticLogger("0.4.0-alpha.1", root)
        older.record("setup", "OLD_SETUP_EVENT", "failed")
        older.close()
        current = LOGS.DiagnosticLogger("0.4.0-alpha.2", root)
        try:
            assert current.summary()["available"]
            report = current.save_support_report()
            events = json.loads((root / "Reports" / report["fileName"]).read_text())["events"]
            assert {item["appVersion"] for item in events} == {"0.4.0-alpha.1", "0.4.0-alpha.2"}
            assert any(item["code"] == "OLD_SETUP_EVENT" for item in events)
            bad = dict(events[0], appVersion="bad/private/path")
            (root / "events.jsonl").write_text(json.dumps(bad) + "\n")
            assert not current.summary()["available"]
        finally:
            current.close()
    print("Cross-version diagnostic retention and invalid-version rejection passed.")
    # A failed export must not consume a report slot or leave a corrupt file.
    for answer in (False, True):
        for failure in (OSError(errno.ENOSPC, "synthetic disk full"), KeyboardInterrupt()):
            with tempfile.TemporaryDirectory(prefix="haven42-report-interruption-") as raw:
                logger = LOGS.DiagnosticLogger("0.4.0-alpha.2", log_root(Path(raw)))
                try:
                    previous = logger.save_support_report()
                    previous_path = logger.root / "Reports" / previous["fileName"]
                    previous_bytes = previous_path.read_bytes()
                    # Answer reporting also writes an event; fail only report fsync.
                    real_fsync = LOGS.os.fsync
                    def fail_report_sync(descriptor):
                        if os.fstat(descriptor).st_size > 0:
                            for candidate in (logger.root / "Reports").iterdir():
                                if candidate.name != previous["fileName"] and os.path.samestat(candidate.stat(), os.fstat(descriptor)):
                                    raise failure
                        return real_fsync(descriptor)
                    with patch.object(LOGS.os, "fsync", side_effect=fail_report_sync):
                        try:
                            if answer:
                                logger.save_answer_report("incorrect", "general.chat", "fixture:small", "a" * 64, "1.0", "")
                            else:
                                logger.save_support_report()
                            raise AssertionError("failed report write claimed success")
                        except (OSError, KeyboardInterrupt) as error:
                            assert error is failure
                    assert previous_path.read_bytes() == previous_bytes
                    assert list((logger.root / "Reports").iterdir()) == [previous_path], "partial report survived"
                    assert logger.save_support_report()["saved"] is True
                finally:
                    logger.close()
    print("Interrupted support/answer export cleanup passed: 4 cases.")
    with tempfile.TemporaryDirectory(prefix="haven42-report-owned-file-") as raw:
        logger = LOGS.DiagnosticLogger("0.4.0-alpha.2", log_root(Path(raw)))
        try:
            previous = logger.save_support_report()
            target = logger.root / "Reports" / previous["fileName"]
            original = target.read_bytes()
            try:
                logger._write_report(target, {"fixture": True})
                raise AssertionError("existing report overwritten")
            except FileExistsError:
                pass
            assert target.read_bytes() == original
            new_target = target.with_name("support-report-0000000000000000.json")
            try:
                logger._write_report(new_target, {"fixture": "x" * LOGS.MAX_REPORT_FILE_BYTES})
                raise AssertionError("oversized report accepted")
            except LOGS.DiagnosticLogError as error:
                assert str(error) == "diagnostic-report-too-large"
            assert not new_target.exists()
            with patch.object(LOGS.os, "fdopen", side_effect=OSError("synthetic open failure")):
                try:
                    logger._write_report(new_target, {"fixture": True})
                    raise AssertionError("stream-open failure ignored")
                except OSError:
                    pass
            assert not new_target.exists()
        finally:
            logger.close()
    print("Report collision, pre-write bounds and stream-open cleanup passed: 3 cases.")
    with tempfile.TemporaryDirectory(prefix="haven42-report-sentinel-") as raw:
        logger = LOGS.DiagnosticLogger("0.4.0-alpha.2", log_root(Path(raw)))
        try:
            sentinel = "SYNTHETIC_PRIVATE_TESTER_NOTE"
            answer = logger.save_answer_report("other", "general.chat", "fixture:small", "a" * 64, "1.0", sentinel)
            answer_path = logger.root / "Reports" / answer["fileName"]
            assert sentinel in answer_path.read_text(encoding="utf-8"), "explicit note behavior changed"
            with patch.object(logger, "_write_event", side_effect=OSError(sentinel)):
                assert not logger.record("storage", "WRITE_FAILED", "failed")
            assert sentinel not in json.dumps(logger.summary())
            support = logger.save_support_report()
            assert sentinel not in (logger.root / "Reports" / support["fileName"]).read_text(encoding="utf-8")
        finally:
            logger.close()
    print("Support export excludes explicit answer notes and raw errors: passed.")
    if os.name == "nt":
        with tempfile.TemporaryDirectory(prefix="haven42-readonly-log-regression-") as raw:
            root = log_root(Path(raw))
            logger = LOGS.DiagnosticLogger("0.4-alpha-1", root)
            root.chmod(root.stat().st_mode & ~stat.S_IWRITE)
            try:
                assert root.stat().st_file_attributes & stat.FILE_ATTRIBUTE_READONLY
                assert logger.remove_all()["removed"] is True
                assert not root.exists()
            finally:
                if root.exists():
                    root.chmod(root.stat().st_mode | stat.S_IWRITE)
        with tempfile.TemporaryDirectory(prefix="haven42-readonly-log-unowned-") as raw:
            root = log_root(Path(raw))
            logger = LOGS.DiagnosticLogger("0.4-alpha-1", root)
            unrelated = root / "unrelated.txt"
            unrelated.write_text("keep", encoding="utf-8")
            root.chmod(root.stat().st_mode & ~stat.S_IWRITE)
            try:
                try:
                    logger.remove_all()
                    raise AssertionError("unrelated log content was removed")
                except LOGS.DiagnosticLogError:
                    pass
                assert unrelated.read_text(encoding="utf-8") == "keep"
                assert root.stat().st_file_attributes & stat.FILE_ATTRIBUTE_READONLY
            finally:
                root.chmod(root.stat().st_mode | stat.S_IWRITE)
        print("Windows read-only diagnostic root regression checks passed.")
    with tempfile.TemporaryDirectory(prefix="haven42-log-denied-") as raw:
        root = log_root(Path(raw))
        logger = LOGS.DiagnosticLogger("0.4-alpha-1", root)
        denied = PermissionError("access denied must remain an error")
        with patch.object(LOGS.shutil, "rmtree", side_effect=denied):
            try:
                logger.remove_all()
                raise AssertionError("access restriction was ignored")
            except PermissionError as error:
                assert error is denied
        assert root.exists() and not logger.summary()["removedForSession"]
        with patch.object(Path, "chmod") as chmod:
            try:
                logger._retry_readonly_root_removal(os.unlink, root, denied)
                raise AssertionError("file deletion failure was repaired")
            except PermissionError as error:
                assert error is denied
            chmod.assert_not_called()
        logger.close()
    checks = 0
    secret = "PROMPT_SECRET_ENDPOINT_PATH_TOKEN"
    with tempfile.TemporaryDirectory(prefix="haven42-diagnostics-") as raw:
        parent = Path(raw)
        logger = LOGS.DiagnosticLogger("0.4-alpha-1", log_root(parent))
        summary = logger.summary()
        assert summary["available"] is True and summary["removedForSession"] is False
        assert_private(summary)
        checks += 3

        assert logger.record("setup", "READINESS_SCAN_COMPLETED", "completed") is True
        assert logger.record(
            "setup",
            "SETUP_COMPONENT_OLLAMA_WINDOWS_AMD_ROCM_0_32_5_ROCM_7_1_SELECTED",
            "observed",
        ) is True
        assert logger.record("storage", "SETUP_STORAGE_WRITE_FAILED", "failed") is True
        assert logger.record("invalid", "READINESS_SCAN_COMPLETED", "completed") is False
        assert logger.record("setup", "bad-code", "completed") is False
        try:
            logger.record("setup", "VALID_CODE", "completed", secret)
            raise AssertionError("arbitrary diagnostic details were accepted")
        except TypeError:
            pass
        serialized = "\n".join(
            item.read_text(encoding="utf-8")
            for item in log_root(parent).iterdir()
            if item.is_file()
        )
        assert secret not in serialized
        checks += 7

        real_open = os.open
        def deny_event_write(path, flags, mode=0o777):
            if Path(path).name == LOGS.EVENT_FILE_NAME and flags & os.O_WRONLY:
                raise OSError("simulated bounded storage failure")
            return real_open(path, flags, mode)
        with patch.object(LOGS.os, "open", side_effect=deny_event_write):
            assert logger.record("storage", "DIAGNOSTIC_WRITE_PROBE", "observed") is False
        assert logger.summary()["available"] is False
        assert logger.record("storage", "DIAGNOSTIC_WRITE_RECOVERED", "completed") is True
        assert logger.summary()["available"] is True
        checks += 4

        old_limit = LOGS.MAX_EVENT_FILE_BYTES
        LOGS.MAX_EVENT_FILE_BYTES = 900
        try:
            for _ in range(30):
                assert logger.record("text", "TEXT_GENERATION_COMPLETED", "completed")
        finally:
            LOGS.MAX_EVENT_FILE_BYTES = old_limit
        assert (log_root(parent) / LOGS.ROTATED_EVENT_FILE_NAME).is_file()
        assert len(logger.summary()["events"]) <= 100
        checks += 2

        answer = logger.save_answer_report(
            "incorrect",
            "general.chat",
            "qwen3.5:9b",
            "a" * 64,
            "0.32.5",
            "The date appears wrong; no chat content included.",
        )
        assert answer["saved"] is True and answer["automaticUpload"] is False
        answer_path = log_root(parent) / LOGS.REPORT_DIRECTORY_NAME / answer["fileName"]
        answer_payload = json.loads(answer_path.read_text(encoding="utf-8"))
        assert answer_payload["eventReference"] == answer["eventReference"]
        assert answer_payload["containsPrompt"] is False and answer_payload["containsResponse"] is False
        assert answer_payload["containsAttachments"] is False and answer_payload["automaticUpload"] is False
        try:
            logger.save_answer_report(
                "incorrect", "general.chat", "qwen3.5:9b", "a" * 64, "0.32.5", "x" * 301,
            )
            raise AssertionError("oversized answer-report note was accepted")
        except LOGS.DiagnosticLogError as error:
            assert str(error) == "invalid-answer-report"
        report = logger.save_support_report()
        assert report["saved"] is True and LOGS.REPORT_NAME.fullmatch(report["fileName"])
        report_path = log_root(parent) / LOGS.REPORT_DIRECTORY_NAME / report["fileName"]
        payload = json.loads(report_path.read_text(encoding="utf-8"))
        assert payload["automaticUpload"] is False and payload["containsUserContent"] is False
        assert secret not in report_path.read_text(encoding="utf-8")
        for _ in range(LOGS.MAX_REPORT_FILES - 2):
            logger.save_support_report()
        try:
            logger.save_support_report()
            raise AssertionError("support report count was unbounded")
        except LOGS.DiagnosticLogError as error:
            assert str(error) == "diagnostic-report-limit-reached"
        logger.clear_events()
        assert report_path.is_file() and logger.summary()["eventCount"] == 0
        checks += 12

        removal = logger.remove_all()
        assert removal == {"removed": True, "directoryName": "Haven42-Logs"}
        assert not log_root(parent).exists()
        removed = logger.summary()
        assert removed["removedForSession"] is True and removed["available"] is False
        assert logger.record("application", "SHOULD_NOT_RECREATE", "observed") is False
        logger.close()
        assert not log_root(parent).exists()
        checks += 5

    with tempfile.TemporaryDirectory(prefix="haven42-diagnostics-unowned-") as raw:
        root = log_root(Path(raw))
        root.mkdir()
        (root / "unrelated.txt").write_text("leave me", encoding="utf-8")
        logger = LOGS.DiagnosticLogger("0.4-alpha-1", root)
        assert logger.summary()["available"] is False
        assert (root / "unrelated.txt").read_text(encoding="utf-8") == "leave me"
        checks += 2

    with tempfile.TemporaryDirectory(prefix="haven42-diagnostics-corrupt-") as raw:
        root = log_root(Path(raw))
        logger = LOGS.DiagnosticLogger("0.4-alpha-1", root)
        (root / LOGS.EVENT_FILE_NAME).write_text('{"unsafe":"content"}\n', encoding="utf-8")
        summary = logger.summary()
        assert summary["available"] is False and summary["events"] == []
        logger.close()
        checks += 1

    with tempfile.TemporaryDirectory(prefix="haven42-diagnostics-session-") as raw:
        root = log_root(Path(raw))
        first = LOGS.DiagnosticLogger("0.4-alpha-1", root)
        second = LOGS.DiagnosticLogger("0.4-alpha-1", root)
        assert any(event["code"] == "PREVIOUS_SESSION_UNCLEAN" for event in second.summary()["events"])
        second.close()
        first.close()
        checks += 1

    print(f"Diagnostic logging security tests passed: {checks} checks.")
    return 0


if __name__ == "__main__":
    with tempfile.TemporaryDirectory(prefix="haven42-hardware-diagnostics-") as raw:
        logger = LOGS.DiagnosticLogger("0.4.0-alpha.2", log_root(Path(raw)))
        sample = {
            "platform": {
                "operatingSystem": "windows", "productName": "Windows 11",
                "architecture": "amd64", "cpuModel": "Intel Core CPU @ 3.60GHz",
                "systemMemoryGiB": 32.0, "logicalProcessors": 16, "buildNumber": 26100,
                "cpuFeatures": ["avx2", {"secret": "private"}],
                "hostname": "PRIVATE_HOST_SENTINEL", "username": "PRIVATE_USER_SENTINEL",
                "serialNumber": "PRIVATE_SERIAL_SENTINEL", "address": "PRIVATE_ADDRESS_SENTINEL",
            },
            "accelerators": [
                {"vendor": "NVIDIA", "model": "NVIDIA Test GPU", "memoryGiB": 8,
                 "driverVersion": "610.00", "memoryType": "dedicated", "uuid": "PRIVATE_GPU_SENTINEL"},
                {"vendor": "Intel", "model": "Integrated graphics", "memoryGiB": None},
            ],
            "installedModels": ["PRIVATE_MODEL_SENTINEL"], "rawOutput": "PRIVATE_RAW_SENTINEL",
        }
        try:
            assert logger.record_hardware(sample)
            target = logger.root / LOGS.HARDWARE_FILE_NAME
            hardware = json.loads(target.read_text())
            assert hardware["platform"]["cpuModel"] == "Intel Core CPU @ 3.60GHz"
            assert hardware["platform"]["systemMemoryGiB"] == 32
            assert hardware["platform"]["cpuFeatures"] == ["avx2"]
            assert len(hardware["accelerators"]) == 2
            assert hardware["accelerators"][0]["memoryGiB"] == 8
            assert hardware["accelerators"][1]["memoryGiB"] is None
            assert "PRIVATE_" not in target.read_text()
            report = logger.save_support_report()
            payload = json.loads((logger.root / "Reports" / report["fileName"]).read_text())
            assert payload["hardware"] == hardware
            logger.clear_events()
            assert not target.exists()
            assert logger.record_hardware({"platform": {"cpuModel": "person@example.invalid", "systemMemoryGiB": float("nan")}, "accelerators": []})
            safe = json.loads(target.read_text())
            assert safe["platform"]["cpuModel"] is None
            assert safe["platform"]["systemMemoryGiB"] is None
            assert safe["accelerators"] == []
            assert logger.record_hardware({"platform": {"cpuModel": "C:\\Users\\private", "systemMemoryGiB": True}})
            assert logger._read_hardware()["platform"]["cpuModel"] is None
            assert logger._read_hardware()["platform"]["systemMemoryGiB"] is None
            target.write_text('{"hostname": "PRIVATE_HOST_SENTINEL"}')
            assert logger._read_hardware() is None
            logger.remove_all()
            assert not logger.record_hardware(sample)
            assert not logger.root.exists()
        finally:
            logger.close()
    print("Hardware diagnostic projection, export, privacy and removal: passed.")

    # Exercise the server's literal event contracts through the real logger.
    # Unknown categories are intentionally rejected rather than persisted.
    tree = ast.parse((ROOT / "web/server.py").read_text(encoding="utf-8"))
    with tempfile.TemporaryDirectory(prefix="haven42-diagnostic-call-contract-") as raw:
        logger = LOGS.DiagnosticLogger("0.4.0-alpha.2", log_root(Path(raw)))
        count = 0
        try:
            for node in ast.walk(tree):
                if (
                    isinstance(node, ast.Call) and isinstance(node.func, ast.Attribute)
                    and node.func.attr == "record"
                    and isinstance(node.func.value, ast.Attribute)
                    and node.func.value.attr == "diagnostics"
                    and len(node.args) == 3
                    and all(isinstance(arg, ast.Constant) for arg in node.args)
                ):
                    values = [arg.value for arg in node.args]
                    assert logger.record(*values), f"Rejected server diagnostic at line {node.lineno}: {values}"
                    count += 1
            assert count > 0
            report = logger.save_support_report()
            events = json.loads((logger.root / "Reports" / report["fileName"]).read_text())["events"]
            assert any(event["code"] == "MODEL_DOWNLOAD_FAILED" for event in events)
        finally:
            logger.close()
    print(f"Server diagnostic call contracts passed: {count} calls.")
    raise SystemExit(main())
