#!/usr/bin/env python3
"""Offline approval and rollback-contract tests for managed runtime updates."""

from __future__ import annotations

import tempfile
from pathlib import Path
import sys
import json
import threading
from unittest.mock import Mock, patch
import managed_runtime_update as updates
from managed_lifecycle import ManagedLifecycle


ROOT = Path(__file__).resolve().parent.parent
sys.path.insert(0, str(ROOT / "scripts"))
from managed_runtime_update import (  # noqa: E402
    ManagedRuntimeUpdateCoordinator,
    ManagedRuntimeUpdateError,
    read_runtime_selection,
)


CERTIFIED = {
    "version": "0.32.14", "sha256": "a" * 64, "byteLength": 100,
}


class Process:
    def stop(self):
        return True


class Setup:
    def __init__(self, root: Path) -> None:
        self.root = root
        self.process = Process()


def regression_checks():
    # Cross-operation exclusion, failure cleanup, and shutdown admission are real
    # thread tests. No runtime, network, or model weights are used.
    gate = ManagedLifecycle()
    entered, leave = threading.Event(), threading.Event()
    def blocked():
        entered.set()
        leave.wait(5)
    worker = gate.launch(ManagedRuntimeUpdateError, blocked)
    try:
        assert entered.wait(2)
        for action in (
            lambda: gate.launch(ManagedRuntimeUpdateError, lambda: None),
            lambda: gate.operation(ManagedRuntimeUpdateError).__enter__(),
        ):
            try:
                action()
                raise AssertionError("competing lifecycle operation admitted")
            except ManagedRuntimeUpdateError as error:
                assert str(error) == "managed-operation-in-progress"
    finally:
        leave.set()
        worker.join(5)
    with gate.operation(ManagedRuntimeUpdateError):
        pass
    assert gate.close(lambda: None, lambda: True)
    start = Mock()
    try:
        gate.start_process(ManagedRuntimeUpdateError, start)
        raise AssertionError("engine restarted after shutdown")
    except ManagedRuntimeUpdateError:
        assert not start.called

    with tempfile.TemporaryDirectory(prefix="haven42-update-regressions-") as raw:
        root = Path(raw).resolve()
        setup = Setup(root)
        setup._plan = {"backendMode": "cpu"}
        coordinator = ManagedRuntimeUpdateCoordinator("r" * 32, setup)
        coordinator._root = lambda create: root
        component = {"latestStableVersion": "0.40.16", "sha256": "b" * 64,
                     "certificationStatus": "official-unverified", "downloadBytes": 101,
                     "newerOfficialVersionAvailable": True, "artifactName": "ollama-windows-amd64.zip"}
        # ROCm metadata is selected and approved with core, never silently omitted.
        setup._plan["backendMode"] = "rocm"
        try:
            coordinator.prepare(component, "latest-official")
            raise AssertionError("ROCm update without a companion was admitted")
        except ManagedRuntimeUpdateError as error:
            assert str(error) == "runtime-update-amd-artifact-required"
        companion = {**component, "artifactName": "ollama-windows-amd64-rocm.zip", "sha256": "c" * 64}
        review = coordinator.prepare({**component, "additionalArtifacts": [companion]}, "latest-official")
        assert review["downloadBytes"] == 202
        internal = coordinator.pending[review["planId"]]
        assert [item["artifactName"] for item in internal["artifacts"]] == [component["artifactName"], companion["artifactName"]]

        # Interruption before publication must not create a reusable runtime.
        def download(component, destination, *_args): destination.write_bytes(b"archive")
        def extract(archive, destination):
            destination.mkdir(parents=True, exist_ok=True)
            binary = destination / ("ollama.exe" if updates.os.name == "nt" else "bin/ollama")
            binary.parent.mkdir(parents=True, exist_ok=True)
            binary.write_bytes(b"fixture")
        def inventory(destination_root, key, runtime):
            (destination_root / f"runtime-integrity-{key}.json").write_text("{}")
        if updates.os.name == "nt":
            import windows_alpha_setup as platform_setup
            extractor, writer, verifier = "extract_validated_zip", "write_runtime_integrity", "verify_runtime_integrity"
        else:
            import linux_alpha_setup as platform_setup
            import linux_alpha_runtime
            extractor, writer, verifier = None, "_write_integrity", "_verify_integrity"
        from contextlib import ExitStack
        plan = {"version": "0.40.16", "component": component}
        with ExitStack() as stack:
            downloads = stack.enter_context(patch.object(updates, "download_official_asset", side_effect=download))
            if extractor:
                stack.enter_context(patch.object(platform_setup, extractor, side_effect=extract))
                stack.enter_context(patch.object(platform_setup, "verify_authenticode"))
            else:
                stack.enter_context(patch.object(linux_alpha_runtime, "extract_official_update_archive", side_effect=lambda a, d, c: extract(a, d)))
            write = stack.enter_context(patch.object(platform_setup, writer, side_effect=OSError("simulated full disk")))
            stack.enter_context(patch.object(platform_setup, verifier))
            try:
                coordinator._install_official(plan, root)
                raise AssertionError("failed inventory write accepted")
            except OSError:
                pass
            assert not (root / "runtime" / plan["runtimeDirectory"]).exists()
            write.side_effect = inventory
            coordinator._install_official(plan, root)
            assert (root / "runtime" / plan["runtimeDirectory"]).is_dir()
            assert downloads.call_count == 2
            coordinator._install_official(plan, root)
            assert downloads.call_count == 2  # Verified same artifact is reusable.
            original_key = plan["runtimeDirectory"]
            changed = {"version": plan["version"], "component": {**component, "sha256": "d" * 64}}
            coordinator._install_official(changed, root)
            assert changed["runtimeDirectory"] != original_key
            assert (root / "runtime" / original_key).is_dir()
            # Valid marker round trip, including exact directory; never traversal.
            coordinator._write_selection(root, {"version": plan["version"], "sha256": component["sha256"],
                "certificationStatus": "official-unverified", "runtimeDirectory": original_key})
            assert read_runtime_selection(root, CERTIFIED)["runtimeDirectory"] == original_key
            (root / "active-runtime.json").write_text(json.dumps({"schemaVersion": 1, "version": plan["version"],
                "sha256": "b" * 64, "certificationStatus": "official-unverified", "runtimeDirectory": "../escape"}))
            assert "runtimeDirectory" not in read_runtime_selection(root, CERTIFIED)

        # Engine-only recovery is allowed for incomplete setup, not mislabeled as
        # a completed model test. Completed setups still require their model.
        from windows_alpha import load_model_catalog
        model = load_model_catalog()["models"][0]
        setup._plan = {"backendMode": "cpu", "modelId": model["id"], "gpuAccelerationRequired": False}
        setup.completed_setup_identity = lambda: None
        setup.process = Mock()
        runtime = root / "runtime" / "0.40.16"
        runtime.mkdir(parents=True)
        if updates.os.name == "nt":
            (runtime / "ollama.exe").write_bytes(b"fixture")
            with patch.object(platform_setup, "verify_runtime_integrity"), patch.object(platform_setup, "verify_authenticode"), patch.object(platform_setup, "_assert_safe_root"), patch.object(platform_setup, "wait_for_managed_provider"), patch.object(platform_setup, "registered_model_present", return_value=False), patch.object(platform_setup, "validate_managed_inference") as inference:
                coordinator._activate("0.40.16")
                assert setup.process.start.called and not inference.called
                setup.completed_setup_identity = lambda: {"modelId": model["id"]}
                try:
                    coordinator._activate("0.40.16")
                    raise AssertionError("completed setup lost its model silently")
                except ManagedRuntimeUpdateError:
                    pass
        else:
            setup._start_runtime = Mock()
            with patch.object(platform_setup, "_verify_integrity"), patch.object(platform_setup, "_wait_provider"), patch.object(platform_setup, "_model_record", return_value=False), patch.object(platform_setup, "_validate_inference") as inference:
                coordinator._activate("0.40.16")
                assert setup._start_runtime.called and not inference.called
    print("Runtime recovery, shared lifecycle, immutable artifact and ROCm regression checks passed.")


def main() -> int:
    original = ManagedRuntimeUpdateCoordinator._certified_component
    ManagedRuntimeUpdateCoordinator._certified_component = staticmethod(lambda: dict(CERTIFIED))
    try:
        with tempfile.TemporaryDirectory(prefix="haven42-runtime-update-") as temporary:
            root = Path(temporary)
            coordinator = ManagedRuntimeUpdateCoordinator("s" * 32, Setup(root))
            coordinator._root = lambda create: root  # type: ignore[method-assign]
            component = {
                "id": "ollama-runtime",
                "displayName": "Ollama local AI engine",
                "managedVersion": "0.32.14",
                "latestStableVersion": "0.32.15",
                "newerOfficialVersionAvailable": True,
                "managedVersionIsLatest": False,
                "availableForManagedSetup": False,
                "certificationStatus": "official-unverified",
                "releaseUrl": "https://github.com/ollama/ollama/releases/tag/v0.32.15",
                "downloadUrl": "https://github.com/ollama/ollama/releases/download/v0.32.15/ollama-windows-amd64.zip",
                "artifactName": "ollama-windows-amd64.zip",
                "downloadBytes": 101,
                "sha256": "b" * 64,
            }
            plan = coordinator.prepare(component, "latest-official")
            assert plan["certificationStatus"] == "official-unverified"
            assert plan["warning"] and plan["modelsAndUserDataKept"] is True
            assert "downloadUrl" not in plan and plan["certifiedVersionRetained"] == "0.32.14"
            try:
                coordinator.approve(plan["planId"], [])
                raise AssertionError("mismatched effects were accepted")
            except ManagedRuntimeUpdateError:
                pass
            plan = coordinator.prepare(component, "latest-official")
            token = coordinator.approve(plan["planId"], plan["effects"])
            coordinator._run = lambda value: coordinator._progress("complete", 100)  # type: ignore[method-assign]
            coordinator.start(token)
            coordinator.thread.join(timeout=5)
            assert coordinator.public_status()["phase"] == "complete"

            coordinator._write_selection(root, {
                "version": "0.32.15", "certificationStatus": "official-unverified",
                "sha256": "b" * 64,
            })
            status = coordinator.public_status()
            assert status["rollbackAvailable"] is True and status["activeVersion"] == "0.32.15"
            rollback = coordinator.prepare({}, "certified")
            assert rollback["version"] == "0.32.14" and rollback["certificationStatus"] == "certified"

            (root / "active-runtime.json").write_text("not-json", encoding="ascii")
            assert read_runtime_selection(root, CERTIFIED)["version"] == "0.32.14"
            transitions = []
            transaction = ManagedRuntimeUpdateCoordinator(
                "t" * 32, Setup(root),
                lambda version, certification: transitions.append(("connected", version, certification)),
            )
            transaction._root = lambda create: root
            transaction._install_official = lambda plan, destination: transitions.append(("installed", plan["version"]))
            transaction._activate = lambda version, directory=None: transitions.append(("activated", version))
            sentinel = root / "retained-model"
            sentinel.write_bytes(b"keep-model")
            update = {"target": "latest-official", "version": "0.40.16", "sha256": "c" * 64,
                      "certificationStatus": "official-unverified", "component": dict(component)}
            transaction._run(update)
            assert transaction.public_status()["phase"] == "complete"
            assert transaction.public_status()["activeVersion"] == "0.40.16"
            assert read_runtime_selection(root, CERTIFIED)["sha256"] == "c" * 64
            assert transitions[-1] == ("connected", "0.40.16", "official-unverified")
            def activate_or_fail(version, directory=None):
                transitions.append(("activated", version))
                if version == "0.40.17":
                    raise ManagedRuntimeUpdateError("runtime-self-test-failed")
            transaction._activate = activate_or_fail
            transaction._run({**update, "version": "0.40.17"})
            assert transaction.public_status()["phase"] == "failed"
            assert transaction.public_status()["rollbackPerformed"] is True
            assert transaction.public_status()["activeVersion"] == "0.40.16"
            assert sentinel.read_bytes() == b"keep-model"
            assert transitions[-1] == ("connected", "0.40.16", "official-unverified")
    finally:
        ManagedRuntimeUpdateCoordinator._certified_component = staticmethod(original)
    print("Managed runtime update approval and rollback contract passed 25 checks.")
    regression_checks()
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
