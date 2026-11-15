#!/usr/bin/env python3
"""Source/packaged parity and native one-folder smoke test."""

from __future__ import annotations

import argparse
from collections import deque
import json
from pathlib import Path
import re
import os
import queue
import shutil
import socket
import stat
import subprocess
import sys
import tempfile
import threading
import time
import urllib.error
import urllib.parse
import urllib.request


ROOT = Path(__file__).resolve().parent.parent


def packaged_layout(executable: Path) -> tuple[Path, Path, Path]:
    """Return package root, executable-relative path, and embedded resource root."""
    if (
        executable.parent.name == "MacOS"
        and executable.parent.parent.name == "Contents"
        and executable.parent.parent.parent.suffix == ".app"
    ):
        root = executable.parent.parent.parent
        return (
            root,
            Path("Contents") / "MacOS" / executable.name,
            Path("Contents") / "Resources" / "Runtime",
        )
    return executable.parent, Path(executable.name), Path("_internal")


def remove_test_diagnostics(parent: Path) -> None:
    root = parent / "Haven42-Logs"
    if not root.exists():
        return
    from diagnostic_logging import DiagnosticLogger
    logger = DiagnosticLogger("0.4.0-alpha.1", root)
    logger.remove_all()
    logger.close()


def request(url: str, method: str = "GET", token: str = "", body: bytes | None = None):
    parsed = urllib.parse.urlsplit(url)
    origin = f"{parsed.scheme}://{parsed.netloc}"
    headers = {"Host": parsed.netloc}
    if method == "POST":
        headers.update({
            "Origin": origin,
            "Content-Type": "application/json",
            "X-Haven-Token": token,
        })
    return urllib.request.urlopen(
        urllib.request.Request(url, method=method, data=body, headers=headers),
        timeout=5,
    )


def launch(
    command: list[str],
    cwd: Path = ROOT,
    environment: dict[str, str] | None = None,
    startup_timeout: float = 15,
) -> tuple[subprocess.Popen[str], str]:
    process = subprocess.Popen(
        command + ["--port", "0", "--no-open"],
        cwd=cwd,
        stdout=subprocess.PIPE,
        stderr=subprocess.STDOUT,
        text=True,
        bufsize=1,
        env={
            **os.environ,
            "PYTHONUNBUFFERED": "1",
            **(environment or {}),
        },
    )
    # Pipe readline can block forever (including on a partial line). Read on a
    # daemon thread so the deadline works on Windows pipes as well as POSIX.
    lines: queue.Queue[str | None] = queue.Queue()

    def read_output() -> None:
        assert process.stdout is not None
        try:
            for line in process.stdout:
                lines.put(line)
        finally:
            lines.put(None)
            process.stdout.close()

    reader = threading.Thread(target=read_output, daemon=True)
    reader.start()
    startup_frames: deque[str] = deque(maxlen=20)

    def startup_failure(reason: str) -> AssertionError:
        # Report stack locations only, never arbitrary child output, absolute
        # paths, environment values, credentials, or source-code lines.
        return AssertionError(reason + (
            "; startup frames: " + " -> ".join(startup_frames)
            if startup_frames else ""
        ))

    deadline = time.monotonic() + startup_timeout
    try:
        while True:
            remaining = deadline - time.monotonic()
            if remaining <= 0:
                raise startup_failure("runtime did not announce its loopback URL")
            try:
                line = lines.get(timeout=remaining)
            except queue.Empty:
                raise startup_failure("runtime did not announce its loopback URL") from None
            if line is None:
                raise startup_failure("runtime exited before announcing its loopback URL")
            frame = re.fullmatch(
                r'\s*File "[^"\r\n]*[/\\]([A-Za-z0-9_.-]+\.py)", line ([0-9]+) in ([A-Za-z0-9_<>]+)\s*',
                line,
            )
            if frame:
                startup_frames.append(f"{frame[1]}:{frame[2]} in {frame[3]}")
            match = re.search(r"http://127\.0\.0\.1:\d+", line)
            if match:
                return process, match.group(0)
    except BaseException:
        # Reap our child even on assertion failure or Ctrl-C.
        terminate(process)
        reader.join(timeout=2)
        raise


def terminate(process: subprocess.Popen[str]) -> None:
    """Stop a test runtime without leaving it behind after an assertion failure."""
    if process.poll() is not None:
        return
    process.terminate()
    try:
        process.wait(timeout=10)
    except subprocess.TimeoutExpired:
        process.kill()
        process.wait(timeout=10)


def expect_http_error(
    url: str,
    headers: dict[str, str],
    body: bytes,
    expected_status: int,
    expected_code: str,
) -> None:
    try:
        urllib.request.urlopen(
            urllib.request.Request(url, method="POST", data=body, headers=headers),
            timeout=5,
        )
    except urllib.error.HTTPError as error:
        assert error.code == expected_status
        actual_code = json.load(error)["error"]
        assert actual_code == expected_code, (
            f"expected HTTP error {expected_code!r}, received {actual_code!r}"
        )
        return
    raise AssertionError(f"request unexpectedly succeeded: {expected_code}")


def probe(
    command: list[str],
    packaged: bool,
    cwd: Path = ROOT,
    environment: dict[str, str] | None = None,
    expected_version: str | None = None,
) -> dict:
    process, origin = launch(command, cwd, environment)
    try:
        with request(origin + "/api/bootstrap") as response:
            bootstrap = json.load(response)
            assert response.headers["X-Frame-Options"] == "DENY"
            assert "default-src 'self'" in response.headers["Content-Security-Policy"]
        with request(origin + "/app.js") as response:
            app_digest = __import__("hashlib").sha256(response.read()).hexdigest()
        with request(origin + "/accessibility") as response:
            accessibility_bytes = response.read()
            assert response.headers["Content-Type"] == "text/html; charset=utf-8"
            assert response.headers["X-Frame-Options"] == "DENY"
            assert b"(WCAG) 2.1 Level AA" in accessibility_bytes
            assert b"not a claim of third-party certification" in accessibility_bytes
            accessibility_digest = __import__("hashlib").sha256(accessibility_bytes).hexdigest()
        try:
            urllib.request.urlopen(origin.replace("127.0.0.1", "localhost") + "/api/bootstrap", timeout=5)
            raise AssertionError("alternate Host was accepted")
        except urllib.error.HTTPError as error:
            assert error.code == 403
        assert bootstrap["runtime"]["bindScope"] == "loopback-only"
        assert bootstrap["updates"] == {
            "mode": "user-initiated-only",
            "networkCheckPerformed": False,
            "automaticCheckEnabled": False,
            "downloadRequiresApproval": True,
            "activationRequiresApproval": True,
        }
        assert bootstrap["package"]["required"] is packaged
        assert bootstrap["package"]["verified"] is packaged
        linux_alpha = bootstrap["runtime"]["platform"] == "linux"
        if expected_version is None:
            expected_version = "0.4.0-alpha.2" if linux_alpha else "0.4.0-alpha.1"
        assert expected_version in {"0.4.0-alpha.1", "0.4.0-alpha.2"}
        if linux_alpha:
            assert expected_version == "0.4.0-alpha.2"
        assert bootstrap["version"] == expected_version
        assert bootstrap["alpha"] == {
            "label": (
                "Haven 42 0.4 Alpha 2"
                if expected_version == "0.4.0-alpha.2"
                else "Haven 42 0.4 Alpha 1"
            ),
            "windowsOnly": expected_version == "0.4.0-alpha.1",
            "chatOnly": False,
            "textOnly": True,
            "unsigned": True,
            "productionReady": False,
            "managedSetupRuntimeAdmitted": False,
            "managedSetupCandidateAvailable": bootstrap["runtime"]["platform"] in {"windows", "linux"},
            "managedSetupCompletedCandidate": False,
        }
        token = bootstrap.pop("sessionToken")
        authority = {
            "Origin": origin,
            "Content-Type": "application/json",
            "X-Haven-Token": token,
        }
        with request(
            origin + "/api/readiness", "POST", token, b'{"force":true}',
        ) as response:
            readiness = json.load(response)
            assert readiness["kind"] == "system-readiness"
            assert readiness["effects"] == {
                "networkUsed": False,
                "filesWritten": False,
                "installationPerformed": False,
                "elevationRequested": False,
                "servicesChanged": False,
                "driversChanged": False,
            }
        with request(
            origin + "/api/assurance", "POST", token, b"{}",
        ) as response:
            assurance = json.load(response)
            assert assurance["kind"] == "read-only-assurance-summary"
            assert assurance["status"] == "ready"
            assert assurance["sources"] == {
                "evidenceCatalog": "config/evidence-catalog.tsv",
                "surfaceMatrix": "config/agent-surface-capabilities.json",
                "surfaceSolutions": "config/agent-surface-solutions.json",
            }
            assert assurance["evidence"]["recordCount"] >= 1
            assert assurance["surfaces"]
            assert all(value is False for value in assurance["effects"].values())
        plan_body = json.dumps({
            "snapshotId": readiness["snapshotId"],
            "intent": "guided-setup",
        }).encode("utf-8")
        managed = None
        expected_managed = False
        setup_response = None
        try:
            setup_response = request(
                origin + "/api/setup-plan", "POST", token, plan_body,
            )
        except urllib.error.HTTPError as error:
            detail = error.read(4096).decode("utf-8", errors="replace")
            if bootstrap["runtime"]["platform"] not in {"windows", "linux"}:
                assert error.code == 501
                assert json.loads(detail) == {"error": "unsupported-platform-operation"}
            else:
                raise AssertionError(
                    f"setup-plan returned HTTP {error.code}: {detail}"
                ) from error
        if setup_response is not None:
            with setup_response as response:
                plan = json.load(response)
            assert plan["kind"] == "setup-plan"
            assert len(plan["actions"]) >= 2
            assert plan["installationAllowed"] is False
            assert all(action["installControl"] == "disabled" for action in plan["actions"])
            alpha_plan = plan["alphaCandidate"]
            assert alpha_plan["version"] == expected_version
            assert alpha_plan["quantizationDecision"] == "use-pinned-prequantized-model"
            automatic_allowed = alpha_plan["modelSelection"]["automaticExecutionAllowed"] is True
            runtime_admitted = alpha_plan["managedSetupRuntimeAdmitted"] is True
            assert isinstance(alpha_plan["managedSetupRuntimeAdmitted"], bool)
            if expected_version == "0.4.0-alpha.2" and automatic_allowed:
                compatibility = alpha_plan["runtimeCompatibility"]
                if bootstrap["runtime"]["platform"] in {"windows", "linux"}:
                    assert isinstance(compatibility, dict)
                    assert runtime_admitted is (
                        compatibility.get("decision") == "install"
                    )
                else:
                    # macOS recommends a model for the detected hardware, but
                    # deliberately uses the separately installed Ollama app
                    # instead of Haven 42's managed runtime-install path.
                    assert bootstrap["runtime"]["platform"] == "darwin"
                    assert compatibility is None
                    assert runtime_admitted is False
            managed = alpha_plan.get("managedPlan")
            expected_managed = (
                bootstrap["runtime"]["platform"] in {"windows", "linux"}
                and automatic_allowed
                and runtime_admitted
            )
            assert alpha_plan["managedSetupCandidateAvailable"] is expected_managed
            if expected_managed:
                assert managed is not None
                assert managed["kind"] == (
                    "linux-alpha-setup-plan" if linux_alpha else "windows-alpha-setup-plan"
                )
                assert managed["effects"] == [
                    "network-download", "portable-folder-files", "owned-process",
                    "local-model-validation",
                ]
                assert managed["backendMode"] in {"cpu", "cuda", "rocm", "vulkan"}
                assert isinstance(managed["gpuAccelerationRequired"], bool)
                assert (
                    isinstance(managed["requiredStorageBytes"], int)
                    and not isinstance(managed["requiredStorageBytes"], bool)
                    and managed["requiredStorageBytes"] > 0
                )
                selected_storage = alpha_plan["modelSelection"]["selected"]["requiredStorageGiB"]
                assert isinstance(selected_storage, (int, float)) and selected_storage > 0
                assert managed["requiredStorageBytes"] <= int(selected_storage * (1024 ** 3))
                renderer_plan = json.dumps(managed, sort_keys=True)
                assert "http://" not in renderer_plan and "https://" not in renderer_plan
                assert "ollama.exe" not in renderer_plan and "\\\\" not in renderer_plan
            else:
                assert managed is None
        with request(origin + "/api/alpha/resources") as response:
            resources = json.load(response)
            runtime_platform = bootstrap["runtime"]["platform"]
            assert runtime_platform in {"windows", "linux", "darwin"}
            expected_metrics_platform = "macos" if runtime_platform == "darwin" else runtime_platform
            assert resources["kind"] == f"{expected_metrics_platform}-alpha-local-metrics"
            assert resources["persisted"] is False
            assert resources["externalTelemetryUsed"] is False
            assert resources["sample"]["persisted"] is False
            assert resources["sample"]["externalTelemetryUsed"] is False
            assert resources["sessionTokens"]["persisted"] is False
        with request(
            origin + "/api/alpha/diagnostics", "POST", token, b"{}",
        ) as response:
            diagnostics = json.load(response)
            assert diagnostics["kind"] == "haven42-sanitized-diagnostics"
            assert diagnostics["storageDirectoryName"] == "Haven42-Logs"
            assert diagnostics["storageScope"] == "inside-extracted-folder"
            assert diagnostics["removedForSession"] is False
            assert all(value is False for value in diagnostics["privacy"].values())
            assert all(set(event) == {
                "schemaVersion", "timestamp", "eventId", "category", "code", "outcome", "appVersion",
            } for event in diagnostics["events"])
            if expected_managed and diagnostics["available"]:
                diagnostic_codes = {event["code"] for event in diagnostics["events"]}
                assert (
                    f"SETUP_BACKEND_{managed['backendMode'].upper()}_SELECTED"
                    in diagnostic_codes
                )
                assert len([
                    code for code in diagnostic_codes
                    if code.startswith("SETUP_COMPONENT_") and code.endswith("_SELECTED")
                ]) == len(managed["components"])
                assert len([
                    code for code in diagnostic_codes
                    if code.startswith("SETUP_MODEL_") and code.endswith("_SELECTED")
                ]) == 1
            if not diagnostics["available"]:
                assert diagnostics["events"] == []
                assert diagnostics["error"] == "diagnostic-data-unavailable"
        expect_http_error(
            origin + "/api/workflows",
            authority,
            b"{}",
            404,
            "alpha-text-only",
        )
        if bootstrap["runtime"]["platform"] in {"windows", "linux"}:
            with request(origin + "/api/alpha/setup-status") as response:
                setup_status = json.load(response)
                assert setup_status["phase"] == "idle"
                assert setup_status["planId"] == (managed["planId"] if managed else None)
                assert setup_status["driverChanges"] is False
                assert setup_status["serviceChanges"] is False
                assert setup_status["firewallChanges"] is False
                assert setup_status["elevationRequested"] is False
            rejected_approval = json.dumps({
                "planId": setup_status["planId"] or ("0" * 32),
                "effects": ["driver-install"],
                "confirmed": True,
            }).encode("utf-8")
            expect_http_error(
                origin + "/api/alpha/setup-approve",
                authority,
                rejected_approval,
                409,
                (
                    "approval-does-not-match-plan"
                    if expected_managed or expected_version != "0.4.0-alpha.2"
                    else "alpha2-runtime-binding-unavailable"
                ),
            )
            with request(origin + "/api/alpha/setup-status") as response:
                assert json.load(response)["phase"] == "idle"
        expect_http_error(
            origin + "/api/shutdown",
            {"Origin": origin, "Content-Type": "application/json"},
            b"{}",
            403,
            "invalid-session-token",
        )
        expect_http_error(
            origin + "/api/shutdown",
            {**authority, "Origin": "http://127.0.0.1:1"},
            b"{}",
            403,
            "invalid-origin",
        )
        expect_http_error(
            origin + "/api/shutdown",
            {**authority, "Content-Type": "text/plain"},
            b"{}",
            415,
            "json-content-type-required",
        )
        expect_http_error(
            origin + "/api/shutdown",
            authority,
            b'{"unexpected":true}',
            400,
            "invalid-shutdown-fields",
        )
        with request(origin + "/api/bootstrap") as response:
            assert response.status == 200
        if diagnostics["available"]:
            with request(
                origin + "/api/alpha/diagnostics/remove", "POST", token, b'{"confirmed":true}',
            ) as response:
                assert json.load(response) == {
                    "removed": True, "directoryName": "Haven42-Logs",
                }
        with request(
            origin + "/api/shutdown", "POST", token, b"{}",
        ) as response:
            assert json.load(response) == {
                "shutdownAccepted": True, "modelCleanupVerified": True,
            }
        process.wait(timeout=10)
        assert process.returncode == 0
        return {
            "capabilities": bootstrap["capabilities"],
            "updates": bootstrap["updates"],
            "privacy": bootstrap["privacy"],
            "appDigest": app_digest,
            "accessibilityDigest": accessibility_digest,
            "assurance": assurance,
        }
    finally:
        if process.poll() is None:
            process.kill()


def assert_integrity_failure(executable: Path, mutate) -> None:
    package_dir, executable_relative, internal_relative = packaged_layout(executable)
    signed_app = sys.platform == "darwin" and package_dir.suffix == ".app"
    if signed_app:
        # Verify the original before testing rejection: a pre-existing broken
        # signature must never make the negative test pass.
        subprocess.run(
            ["/usr/bin/codesign", "--verify", "--deep", "--strict", str(package_dir)],
            check=True, capture_output=True, text=True, timeout=15,
        )
    with tempfile.TemporaryDirectory(prefix="haven42-hostile-package-") as temporary:
        copied = Path(temporary) / package_dir.name
        shutil.copytree(package_dir, copied, symlinks=True)
        copied_executable = copied / executable_relative
        internal = copied / internal_relative
        if signed_app:
            subprocess.run(
                ["/usr/bin/codesign", "--verify", "--deep", "--strict", str(copied)],
                check=True, capture_output=True, text=True, timeout=15,
            )
        mutate(internal)
        if signed_app:
            # macOS can stop modified signed code in dyld before our resource
            # verifier executes. Require explicit sealed-resource rejection;
            # never interpret a launch timeout as successful enforcement.
            rejected = subprocess.run(
                ["/usr/bin/codesign", "--verify", "--deep", "--strict", str(copied)],
                capture_output=True, text=True, timeout=15,
            )
            assert rejected.returncode != 0, "tampered signed app was accepted"
            assert "a sealed resource is missing or invalid" in rejected.stderr, rejected.stderr
            return
        result = subprocess.run(
            [str(copied_executable), "--port", "0", "--no-open"],
            cwd=copied,
            capture_output=True,
            text=True,
            timeout=15,
        )
        assert result.returncode != 0
        assert "Packaged resource integrity verification failed." in (result.stdout + result.stderr)


def test_hostile_packages(executable: Path) -> None:
    assert_integrity_failure(
        executable,
        lambda root: (root / "web/static/app.js").write_text("tampered", encoding="utf-8"),
    )
    assert_integrity_failure(
        executable,
        lambda root: (root / "web/static/styles.css").unlink(),
    )
    assert_integrity_failure(
        executable,
        lambda root: (root / "config/unexpected.json").write_text("{}", encoding="utf-8"),
    )
    def unexpected_source(root: Path) -> None:
        (root / "scripts").mkdir(exist_ok=True)
        (root / "scripts/unexpected.py").write_text("pass\n", encoding="utf-8")

    assert_integrity_failure(executable, unexpected_source)

    def traversal(root: Path) -> None:
        path = root / "package/resource-integrity.json"
        value = json.loads(path.read_text(encoding="utf-8"))
        value["resources"][0]["path"] = "../escape"
        path.write_text(json.dumps(value), encoding="utf-8")

    assert_integrity_failure(executable, traversal)

    def duplicate(root: Path) -> None:
        path = root / "package/resource-integrity.json"
        value = json.loads(path.read_text(encoding="utf-8"))
        value["resources"].append(dict(value["resources"][0]))
        path.write_text(json.dumps(value), encoding="utf-8")

    assert_integrity_failure(executable, duplicate)

    def absolute(root: Path) -> None:
        path = root / "package/resource-integrity.json"
        value = json.loads(path.read_text(encoding="utf-8"))
        value["resources"][0]["path"] = str((root / "web/static/app.js").resolve())
        path.write_text(json.dumps(value), encoding="utf-8")

    assert_integrity_failure(executable, absolute)

    if hasattr(os, "symlink"):
        def symlink(root: Path) -> None:
            target = root / "web/static/app.js"
            outside = root.parent / "external-app.js"
            outside.write_bytes(target.read_bytes())
            target.unlink()
            target.symlink_to(outside)

        try:
            assert_integrity_failure(executable, symlink)
        except OSError:
            # Unprivileged Windows runners may not permit symlink creation.
            pass


def test_relocation_and_hostile_environment(
    executable: Path, expected: dict, expected_version: str | None,
) -> None:
    package_dir, executable_relative, _ = packaged_layout(executable)
    with tempfile.TemporaryDirectory(prefix="haven42-relocated-package-") as temporary:
        relocated = Path(temporary) / "directory with spaces" / package_dir.name
        shutil.copytree(package_dir, relocated, symlinks=True)
        relocated_executable = relocated / executable_relative
        actual = probe(
            [str(relocated_executable)],
            True,
            cwd=Path(temporary),
            environment={
                "PYTHONPATH": str(Path(temporary) / "untrusted-python"),
                "HTTP_PROXY": "http://127.0.0.1:1",
                "HTTPS_PROXY": "http://127.0.0.1:1",
                "NO_PROXY": "",
                "BROWSER": "untrusted-browser-command",
            },
            expected_version=expected_version,
        )
        assert actual == expected


def restore_writable(root: Path) -> None:
    for path in [root, *root.rglob("*")]:
        try:
            path.chmod(path.stat().st_mode | stat.S_IWUSR)
        except OSError:
            pass


def test_read_only_package(
    executable: Path, expected: dict, expected_version: str | None,
) -> None:
    package_dir, executable_relative, _ = packaged_layout(executable)
    with tempfile.TemporaryDirectory(prefix="haven42-read-only-package-") as temporary:
        copied = Path(temporary) / package_dir.name
        shutil.copytree(package_dir, copied, symlinks=True)
        copied_executable = copied / executable_relative
        try:
            for path in copied.rglob("*"):
                mode = path.stat().st_mode
                if path.is_dir():
                    path.chmod(mode & ~stat.S_IWUSR & ~stat.S_IWGRP & ~stat.S_IWOTH)
                else:
                    path.chmod(mode & ~stat.S_IWUSR & ~stat.S_IWGRP & ~stat.S_IWOTH)
            copied.chmod(copied.stat().st_mode & ~stat.S_IWUSR & ~stat.S_IWGRP & ~stat.S_IWOTH)
            assert probe(
                [str(copied_executable)], True, cwd=copied,
                expected_version=expected_version,
            ) == expected
        finally:
            restore_writable(copied)


def test_abrupt_exit_recovery(
    executable: Path, expected: dict, expected_version: str | None,
) -> None:
    process, origin = launch([str(executable)], executable.parent)
    try:
        with request(origin + "/api/bootstrap") as response:
            assert json.load(response)["package"]["verified"] is True
        process.kill()
        process.wait(timeout=10)
        assert process.returncode != 0
    finally:
        if process.poll() is None:
            process.kill()
    assert probe(
        [str(executable)], True, cwd=executable.parent,
        expected_version=expected_version,
    ) == expected


def test_port_collision(command: list[str]) -> None:
    listener = socket.socket(socket.AF_INET, socket.SOCK_STREAM)
    listener.bind(("127.0.0.1", 0))
    listener.listen(1)
    port = listener.getsockname()[1]
    try:
        result = subprocess.run(
            command + ["--port", str(port), "--no-open"],
            cwd=ROOT,
            capture_output=True,
            text=True,
            timeout=15,
        )
        assert result.returncode != 0
        assert "Could not start Haven 42 local web server" in (result.stdout + result.stderr)
    finally:
        listener.close()


def test_existing_instance_reopen(executable: Path) -> None:
    process, origin = launch([str(executable)], executable.parent)
    port = urllib.parse.urlsplit(origin).port
    assert port is not None
    try:
        result = subprocess.run(
            [str(executable), "--port", str(port), "--no-open"],
            cwd=executable.parent,
            capture_output=True,
            text=True,
            timeout=15,
        )
        assert result.returncode == 0
        assert f"Haven 42 is already running at {origin}" in (result.stdout + result.stderr)
        with urllib.request.urlopen(origin + "/api/bootstrap", timeout=5) as response:
            assert json.load(response)["kind"] == "haven42-web-status"
    finally:
        terminate(process)


def test_harness() -> None:
    """Exercise deadline/cleanup and framework copying independently of an app."""
    from unittest.mock import patch

    original_popen = subprocess.Popen
    children = []

    def record_child(*args, **kwargs):
        child = original_popen(*args, **kwargs)
        children.append(child)
        return child

    with patch.object(subprocess, "Popen", side_effect=record_child):
        for code in (
            "import time; time.sleep(30)",
            "import sys,time; sys.stdout.write('partial'); sys.stdout.flush(); time.sleep(30)",
            "raise SystemExit(1)",
        ):
            started = time.monotonic()
            try:
                launch([sys.executable, "-c", code], startup_timeout=0.5)
            except AssertionError as error:
                assert "loopback URL" in str(error)
            else:
                raise AssertionError("unannounced child was accepted")
            assert time.monotonic() - started < 5, "startup deadline was not bounded"
            assert children[-1].poll() is not None, "failed child was not reaped"
        try:
            launch([
                sys.executable, "-c",
                "import time; "
                "print('private credential must not be echoed', flush=True); "
                "print('  File \"/private/test-user/socket.py\", line 123 in getfqdn', flush=True); "
                "time.sleep(30)",
            ], startup_timeout=0.5)
        except AssertionError as error:
            assert "socket.py:123 in getfqdn" in str(error)
            assert "private" not in str(error) and "test-user" not in str(error)
            assert "credential" not in str(error)
        else:
            raise AssertionError("stalled child with a traceback was accepted")
        assert children[-1].poll() is not None
        child, origin = launch([
            sys.executable, "-c",
            "import time; print('http://127.0.0.1:12345', flush=True); time.sleep(30)",
        ])
        try:
            assert origin == "http://127.0.0.1:12345"
        finally:
            terminate(child)

    if sys.platform != "win32":
        with tempfile.TemporaryDirectory(prefix="haven42-framework-copy-test-") as temporary:
            app = Path(temporary) / "Haven 42.app"
            executable = app / "Contents/MacOS/haven42"
            executable.parent.mkdir(parents=True)
            executable.write_text("test fixture", encoding="utf-8")
            framework = app / "Contents/Frameworks/Python.framework"
            version = framework / "Versions/3.14"
            version.mkdir(parents=True)
            (version / "Python").write_text("framework fixture", encoding="utf-8")
            (framework / "Versions/Current").symlink_to("3.14", target_is_directory=True)
            (framework / "Python").symlink_to("Versions/Current/Python")

            def verify_copy(command, *args, **kwargs):
                copied_app, _, _ = packaged_layout(Path(command[0]))
                copied_framework = copied_app / "Contents/Frameworks/Python.framework"
                assert (copied_framework / "Versions/Current").is_symlink()
                assert (copied_framework / "Python").is_symlink()
                assert os.readlink(copied_framework / "Python") == "Versions/Current/Python"
                return {}

            with patch.dict(globals(), probe=verify_copy):
                test_relocation_and_hostile_environment(executable, {}, None)
                test_read_only_package(executable, {}, None)
    print("Portable test harness deadline, child cleanup and framework-copy checks passed.")


def main() -> int:
    parser = argparse.ArgumentParser()
    parser.add_argument("--executable")
    parser.add_argument("--self-test", action="store_true")
    parser.add_argument(
        "--expected-version",
        choices=("0.4.0-alpha.1", "0.4.0-alpha.2"),
        help="Require this embedded packaged release identity.",
    )
    args = parser.parse_args()
    if not args.executable and not args.self_test:
        parser.error("--executable is required unless --self-test is selected")
    test_harness()
    if args.self_test:
        return 0
    source_command = [
        sys.executable,
        str(ROOT / "scripts/run-haven42-web-browser-test.py"),
    ]
    if args.expected_version:
        source_command.extend([
            "--source-version-for-package-parity",
            args.expected_version,
        ])
    source = probe(
        source_command, False, expected_version=args.expected_version,
        environment={"HAVEN42_TEST_STARTUP_TRACE": "1"},
    )
    executable = Path(args.executable).resolve()
    packaged = probe(
        [str(executable)], True, expected_version=args.expected_version,
    )
    assert source == packaged, "source and packaged behavior diverged"
    assert probe(
        [str(executable)], True, expected_version=args.expected_version,
    ) == packaged
    test_relocation_and_hostile_environment(
        executable, packaged, args.expected_version,
    )
    test_read_only_package(executable, packaged, args.expected_version)
    test_abrupt_exit_recovery(executable, packaged, args.expected_version)
    test_existing_instance_reopen(executable)
    test_port_collision([str(executable)])
    test_hostile_packages(executable)
    remove_test_diagnostics(executable.parent)
    print(
        "Portable package parity, relocation, read-only startup, abrupt-exit recovery, "
        "repeated lifecycle, port collision, shutdown authority, hostile environment, "
        "and integrity tests passed."
    )
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
