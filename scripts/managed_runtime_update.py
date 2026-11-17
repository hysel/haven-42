#!/usr/bin/env python3
"""Approval-gated managed Ollama updates with a retained certified fallback."""

from __future__ import annotations

import json
import os
from pathlib import Path
import re
import secrets
import shutil
import threading
import time
import hashlib
from contextlib import nullcontext
from typing import Any, Callable

from software_update_service import SoftwareUpdateError, download_official_asset
from managed_lifecycle import ManagedLifecycle


VERSION = re.compile(r"^[0-9]+\.[0-9]+\.[0-9]+$")
HEX64 = re.compile(r"^[0-9a-f]{64}$")
ACTIVE_RUNTIME_FILE = "active-runtime.json"
APPROVAL_TTL_SECONDS = 15 * 60


def runtime_key(selection: dict[str, str]) -> str:
    return selection.get("runtimeDirectory", selection["version"])


class ManagedRuntimeUpdateError(ValueError):
    """A managed runtime update or rollback failed closed."""


def read_runtime_selection(root: Path, certified: dict[str, Any]) -> dict[str, str]:
    """Read the bounded active-runtime marker or fail safely to certified."""
    fallback = {
        "version": str(certified["version"]),
        "certificationStatus": "certified",
        "sha256": str(certified["sha256"]),
    }
    try:
        path = root / ACTIVE_RUNTIME_FILE
        if path.is_symlink() or not path.is_file() or path.stat().st_size > 1024:
            return fallback
        value = json.loads(path.read_text(encoding="ascii"))
        if (
            not isinstance(value, dict)
            or set(value) not in ({"schemaVersion", "version", "certificationStatus", "sha256"},
                                 {"schemaVersion", "version", "certificationStatus", "sha256", "runtimeDirectory"})
            or value.get("schemaVersion") != 1
            or not VERSION.fullmatch(str(value.get("version", "")))
            or value.get("certificationStatus") not in {"certified", "official-unverified"}
            or not HEX64.fullmatch(str(value.get("sha256", "")))
            or ("runtimeDirectory" in value and not re.fullmatch(
                re.escape(str(value.get("version"))) + r"-[0-9a-f]{16}", str(value["runtimeDirectory"])))
        ):
            return fallback
        return {
            "version": value["version"],
            "certificationStatus": value["certificationStatus"],
            "sha256": value["sha256"],
            **({"runtimeDirectory": value["runtimeDirectory"]} if "runtimeDirectory" in value else {}),
        }
    except (OSError, UnicodeError, json.JSONDecodeError):
        return fallback


class ManagedRuntimeUpdateCoordinator:
    """One memory-only approval flow around a persistent runtime selection."""

    def __init__(
        self, session_id: str, setup: Any,
        on_activated: Callable[[str, str], None] | None = None,
        *, operation_lock=None,
    ) -> None:
        if not isinstance(session_id, str) or len(session_id) < 16:
            raise ManagedRuntimeUpdateError("invalid-runtime-update-session")
        self.session_id = session_id
        self.setup = setup
        self.on_activated = on_activated
        self.operation_lock = operation_lock
        self.lifecycle = getattr(setup, "lifecycle", None) or ManagedLifecycle()
        setup.lifecycle = self.lifecycle
        self.lock = threading.Lock()
        self.cancel_event = self.lifecycle.cancelled
        self.pending: dict[str, dict[str, Any]] = {}
        self.approvals: dict[str, dict[str, Any]] = {}
        self.thread: threading.Thread | None = None
        self.value: dict[str, Any] = {
            "phase": "idle", "progressPercent": 0, "error": None,
            "targetVersion": None, "targetCertification": None,
            "rollbackPerformed": False,
        }

    @staticmethod
    def _certified_component() -> dict[str, Any]:
        if os.name == "nt":
            from windows_alpha import load_component_registry
            return dict(load_component_registry()["components"][0])
        from linux_alpha import load_registry
        return dict(load_registry()["components"][0])

    def _root(self, create: bool) -> Path:
        if os.name == "nt":
            from windows_alpha_setup import _owned_state_root
            return _owned_state_root(self.setup.root, create=create)
        from linux_alpha_setup import _owned_root
        return _owned_root(self.setup.root, create=create)

    def _selection_path(self, root: Path) -> Path:
        return root / ACTIVE_RUNTIME_FILE

    def _active_selection(self) -> dict[str, str]:
        try:
            root = self._root(False)
            return read_runtime_selection(root, self._certified_component())
        except Exception:
            component = self._certified_component()
            return {
                "version": str(component["version"]),
                "certificationStatus": "certified",
                "sha256": str(component["sha256"]),
            }

    def _write_selection(self, root: Path, value: dict[str, str]) -> None:
        path = self._selection_path(root)
        temporary = path.with_name(f".{path.name}.{secrets.token_hex(8)}.tmp")
        payload = {
            "schemaVersion": 1,
            "version": value["version"],
            "certificationStatus": value["certificationStatus"],
            "sha256": value["sha256"],
            **({"runtimeDirectory": value["runtimeDirectory"]} if "runtimeDirectory" in value else {}),
        }
        try:
            with temporary.open("x", encoding="ascii", newline="\n") as handle:
                json.dump(payload, handle, sort_keys=True, separators=(",", ":"))
                handle.write("\n")
            temporary.replace(path)
        except OSError as error:
            temporary.unlink(missing_ok=True)
            raise ManagedRuntimeUpdateError("runtime-selection-write-failed") from error

    def public_status(self) -> dict[str, Any]:
        active = self._active_selection()
        certified = self._certified_component()
        with self.lock:
            value = dict(self.value)
            running = self.thread is not None and self.thread.is_alive()
        return {
            "schemaVersion": 1,
            "kind": "haven42-managed-runtime-update-status",
            "activeVersion": active["version"],
            "activeCertificationStatus": active["certificationStatus"],
            "certifiedVersion": certified["version"],
            "activeSha256": active["sha256"],
            "rollbackAvailable": (active["version"] != certified["version"]
                                  or active["sha256"] != certified["sha256"]
                                  or "runtimeDirectory" in active),
            "updateInProgress": running,
            **value,
        }

    def prepare(self, component: dict[str, Any], target: str) -> dict[str, Any]:
        if self.thread is not None and self.thread.is_alive():
            raise ManagedRuntimeUpdateError("runtime-update-already-running")
        if target not in {"latest-official", "certified"}:
            raise ManagedRuntimeUpdateError("invalid-runtime-update-target")
        certified = self._certified_component()
        if target == "latest-official":
            version = component.get("latestStableVersion")
            sha256 = component.get("sha256")
            certification = component.get("certificationStatus")
            download_bytes = component.get("downloadBytes")
            if (
                not VERSION.fullmatch(str(version or ""))
                or not HEX64.fullmatch(str(sha256 or ""))
                or certification not in {"certified", "official-unverified"}
                or type(download_bytes) is not int
                or not (
                    component.get("newerOfficialVersionAvailable") is True
                    or component.get("managedVersionIsLatest") is True
                )
            ):
                raise ManagedRuntimeUpdateError("invalid-runtime-update-component")
            retained = certified["version"]
            setup_plan = getattr(self.setup, "_plan", None) or getattr(self.setup, "plan", None) or {}
            artifacts = [{key: value for key, value in component.items() if key != "additionalArtifacts"}]
            if setup_plan.get("backendMode") == "rocm":
                companions = component.get("additionalArtifacts", [])
                if (not isinstance(companions, list) or len(companions) != 1 or not isinstance(companions[0], dict)
                    or companions[0].get("artifactName") != "ollama-windows-amd64-rocm.zip"
                    or companions[0].get("latestStableVersion") != version
                    or not HEX64.fullmatch(str(companions[0].get("sha256", "")))
                    or type(companions[0].get("downloadBytes")) is not int
                    or not 1 <= companions[0]["downloadBytes"] <= 4 * 1024**3):
                    raise ManagedRuntimeUpdateError("runtime-update-amd-artifact-required")
                artifacts.append(dict(companions[0]))
                download_bytes += companions[0]["downloadBytes"]
                if companions[0].get("certificationStatus") != "certified":
                    certification = "official-unverified"
        else:
            version = certified["version"]
            sha256 = certified["sha256"]
            certification = "certified"
            download_bytes = certified["byteLength"]
            retained = self._active_selection()["version"]
        effects = [
            "download-runtime-files" if target == "latest-official" else "select-certified-runtime",
            "stop-and-restart-owned-local-ai",
            "keep-models-and-user-data",
            "retain-certified-rollback",
        ]
        plan_id = secrets.token_urlsafe(18)
        internal = {
            "planId": plan_id, "target": target, "version": version,
            "sha256": sha256, "certificationStatus": certification,
            "downloadBytes": download_bytes, "effects": effects,
            "component": dict(component) if target == "latest-official" else None,
            "artifacts": artifacts if target == "latest-official" else [],
            "expires": time.monotonic() + APPROVAL_TTL_SECONDS,
        }
        with self.lock:
            self.pending = {plan_id: internal}
        return {
            "schemaVersion": 1,
            "kind": "haven42-managed-runtime-update-plan",
            "planId": plan_id,
            "target": target,
            "version": version,
            "certificationStatus": certification,
            "downloadBytes": download_bytes,
            "certifiedVersionRetained": retained,
            "modelsAndUserDataKept": True,
            "approvalRequired": True,
            "effects": effects,
            "warning": (
                "This official release has not yet been compatibility-tested by Haven 42."
                if certification == "official-unverified" else None
            ),
        }

    def approve(self, plan_id: object, effects: object) -> str:
        if not isinstance(plan_id, str) or not isinstance(effects, list):
            raise ManagedRuntimeUpdateError("runtime-update-approval-mismatch")
        with self.lock:
            plan = self.pending.pop(plan_id, None)
        if plan is None or plan["expires"] < time.monotonic() or effects != plan["effects"]:
            raise ManagedRuntimeUpdateError("runtime-update-approval-mismatch")
        token = secrets.token_urlsafe(32)
        with self.lock:
            self.approvals[token] = {**plan, "expires": time.monotonic() + APPROVAL_TTL_SECONDS}
        return token

    def start(self, approval_token: object) -> dict[str, Any]:
        if not isinstance(approval_token, str):
            raise ManagedRuntimeUpdateError("invalid-runtime-update-approval")
        with self.lock:
            plan = self.approvals.pop(approval_token, None)
            if plan is None or plan["expires"] < time.monotonic():
                raise ManagedRuntimeUpdateError("invalid-runtime-update-approval")
            if self.thread is not None and self.thread.is_alive():
                raise ManagedRuntimeUpdateError("runtime-update-already-running")
            previous_status = self.value
            self.value = {
                "phase": "starting", "progressPercent": 0, "error": None,
                "targetVersion": plan["version"],
                "targetCertification": plan["certificationStatus"],
                "rollbackPerformed": False,
            }
            try:
                self.thread = self.lifecycle.launch(ManagedRuntimeUpdateError, self._run_guarded, (plan,), kind="update")
            except BaseException:
                self.value = previous_status
                raise
        return self.public_status()

    def _run_guarded(self, plan):
        with self.operation_lock if self.operation_lock is not None else nullcontext():
            self._run(plan)

    def _progress(self, phase: str, percent: int) -> None:
        with self.lock:
            self.value.update(phase=phase, progressPercent=max(0, min(100, percent)))

    def _plan(self) -> dict[str, Any]:
        plan = getattr(self.setup, "_plan", None)
        if plan is None:
            plan = getattr(self.setup, "plan", None)
        if not isinstance(plan, dict):
            raise ManagedRuntimeUpdateError("managed-setup-plan-required")
        return dict(plan)

    def _activate(self, version: str, directory: str | None = None) -> None:
        plan = self._plan()
        root = self._root(False)
        key = directory or version
        runtime = root / "runtime" / key
        if os.name == "nt":
            from windows_alpha import load_model_catalog
            from windows_alpha_setup import (
                MANAGED_OLLAMA_HOST, MANAGED_OLLAMA_URL, _assert_safe_root,
                registered_model_present, validate_managed_inference,
                verify_authenticode, verify_runtime_integrity,
                wait_for_managed_provider,
            )
            verify_runtime_integrity(root, key, runtime)
            executables = [item for item in runtime.rglob("ollama.exe") if item.is_file()]
            if len(executables) != 1:
                raise ManagedRuntimeUpdateError("runtime-executable-missing")
            executable = executables[0]
            verify_authenticode(executable)
            models = root / "models"
            directories = {
                "HOME": root / "home", "USERPROFILE": root / "home",
                "LOCALAPPDATA": root / "appdata" / "local",
                "APPDATA": root / "appdata" / "roaming",
                "TEMP": root / "temp", "TMP": root / "temp",
            }
            for directory in {models, *directories.values()}:
                _assert_safe_root(directory, create=True)
            environment = {
                "OLLAMA_HOST": MANAGED_OLLAMA_HOST,
                "OLLAMA_MODELS": str(models.resolve()),
                "OLLAMA_ORIGINS": "http://127.0.0.1",
                "OLLAMA_NO_CLOUD": "1", "OLLAMA_NOHISTORY": "1",
                **{name: str(path.resolve()) for name, path in directories.items()},
            }
            if plan["backendMode"] == "vulkan":
                environment["OLLAMA_VULKAN"] = "1"
            elif plan["backendMode"] == "cpu":
                environment["OLLAMA_LLM_LIBRARY"] = "cpu"
            self.lifecycle.start_process(ManagedRuntimeUpdateError, self.setup.process.start, executable, ("serve",), environment, plan["backendMode"])
            wait_for_managed_provider(version, process_running=self.setup.process.is_running)
            model = next(item for item in load_model_catalog()["models"] if item["id"] == plan["modelId"])
            if registered_model_present(model):
                validate_managed_inference(model, plan["gpuAccelerationRequired"])
            elif self.setup.completed_setup_identity() is not None:
                raise ManagedRuntimeUpdateError("registered-model-not-present")
            return
        from linux_alpha import load_catalog
        from linux_alpha_setup import _model_record, _validate_inference, _verify_integrity, _wait_provider
        _verify_integrity(root, key, runtime)
        self.setup._start_runtime(root, runtime, plan["backendMode"])
        _wait_provider(version, self.setup.process, self.cancel_event)
        model = next(item for item in load_catalog()["models"] if item["id"] == plan["modelId"])
        if _model_record(model):
            _validate_inference(model, plan["gpuAccelerationRequired"])
        elif self.setup.completed_setup_identity() is not None:
            raise ManagedRuntimeUpdateError("managed-model-not-present")

    def _install_official(self, plan: dict[str, Any], root: Path) -> None:
        version = plan["version"]
        artifacts = plan.get("artifacts") or [plan["component"]]
        identity = [{"name": item["artifactName"], "sha256": item["sha256"],
                     "size": item["downloadBytes"]} for item in artifacts]
        suffix = hashlib.sha256(json.dumps(identity, sort_keys=True).encode("ascii")).hexdigest()[:16]
        key = f"{version}-{suffix}"
        plan["runtimeDirectory"] = key
        runtime = root / "runtime" / key
        receipt = root / f"runtime-update-{key}.json"
        if runtime.is_symlink() or getattr(runtime, "is_junction", lambda: False)():
            raise ManagedRuntimeUpdateError("unsafe-runtime-update-directory")
        if runtime.is_dir():
            try:
                if receipt.is_symlink() or receipt.stat().st_size > 8192 or json.loads(receipt.read_text(encoding="ascii")) != identity:
                    raise ValueError("runtime-update-artifact-mismatch")
                if os.name == "nt":
                    from windows_alpha_setup import verify_runtime_integrity
                    verify_runtime_integrity(root, key, runtime)
                else:
                    from linux_alpha_setup import _verify_integrity
                    _verify_integrity(root, key, runtime)
                return
            except (OSError, ValueError):
                pass  # Build a verified replacement; retain the incomplete copy.
        downloads = root / "downloads"
        downloads.mkdir(parents=True, exist_ok=True)
        staging = root / "staging" / f"runtime-update-{secrets.token_hex(8)}"
        archives = []
        temporary_receipt = receipt.with_name(f".{receipt.name}.{secrets.token_hex(8)}.tmp")
        try:
            for component in artifacts:
                if self.cancel_event.is_set():
                    raise ManagedRuntimeUpdateError("managed-session-closing")
                archive = downloads / f"update-{key}-{component['artifactName']}"
                if archive.is_symlink() or getattr(archive, "is_junction", lambda: False)():
                    raise ManagedRuntimeUpdateError("unsafe-runtime-update-download")
                archive.unlink(missing_ok=True)
                archives.append(archive)
                self._progress("downloading", 5)
                download_official_asset(component, archive, self.cancel_event,
                    lambda done, total: self._progress("downloading", 5 + done * 55 // total))
            self._progress("extracting", 65)
            if os.name == "nt":
                from windows_alpha_setup import extract_validated_zip, verify_authenticode, write_runtime_integrity
                for archive in archives:
                    extract_validated_zip(archive, staging)
                executables = [item for item in staging.rglob("ollama.exe") if item.is_file()]
                if len(executables) != 1:
                    raise ManagedRuntimeUpdateError("runtime-executable-missing")
                verify_authenticode(executables[0])
                write_runtime_integrity(root, key, staging)
            else:
                from linux_alpha_runtime import extract_official_update_archive
                from linux_alpha_setup import _write_integrity
                extract_official_update_archive(archives[0], staging, artifacts[0])
                _write_integrity(root, key, staging)
            with temporary_receipt.open("x", encoding="ascii", newline="\n") as handle:
                json.dump(identity, handle, sort_keys=True)
                handle.flush()
                os.fsync(handle.fileno())
            if self.cancel_event.is_set():
                raise ManagedRuntimeUpdateError("managed-session-closing")
            runtime.parent.mkdir(parents=True, exist_ok=True)
            if runtime.exists():
                runtime.rename(staging.with_name(f"retained-incomplete-{key}-{secrets.token_hex(8)}"))
            temporary_receipt.replace(receipt)
            staging.replace(runtime)
        finally:
            for archive in archives:
                archive.unlink(missing_ok=True)
            temporary_receipt.unlink(missing_ok=True)
            if staging.exists():
                shutil.rmtree(staging, ignore_errors=True)

    def _run(self, plan: dict[str, Any]) -> None:
        previous = self._active_selection()
        root: Path | None = None
        try:
            if self.cancel_event.is_set():
                raise ManagedRuntimeUpdateError("managed-session-closing")
            root = self._root(True)
            if self.setup.process.stop() is False:
                raise ManagedRuntimeUpdateError("runtime-update-stop-failed")
            if plan["target"] == "latest-official":
                self._install_official(plan, root)
            self._progress("validating", 80)
            self._activate(plan["version"], plan.get("runtimeDirectory"))
            if self.on_activated is not None:
                self.on_activated(plan["version"], plan["certificationStatus"])
            self._write_selection(root, {
                "version": plan["version"],
                "certificationStatus": plan["certificationStatus"],
                "sha256": plan["sha256"],
                **({"runtimeDirectory": plan["runtimeDirectory"]} if "runtimeDirectory" in plan else {}),
            })
            self._progress("complete", 100)
        except Exception as error:
            rollback_performed = False
            try:
                if self.cancel_event.is_set():
                    raise ManagedRuntimeUpdateError("managed-session-closing")
                if self.setup.process.stop() is False:
                    raise ManagedRuntimeUpdateError("runtime-update-stop-failed")
                self._activate(previous["version"], previous.get("runtimeDirectory"))
                if self.on_activated is not None:
                    self.on_activated(previous["version"], previous["certificationStatus"])
                rollback_performed = True
            except Exception:
                pass
            with self.lock:
                self.value.update(
                    phase="failed", error=(
                        str(error) if isinstance(error, (ManagedRuntimeUpdateError, SoftwareUpdateError))
                        else "runtime-update-failed"
                    ), rollbackPerformed=rollback_performed,
                )
