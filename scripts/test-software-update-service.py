#!/usr/bin/env python3
"""Offline hostile tests for explicit managed-software release checks."""

from __future__ import annotations

import copy
import sys
import tempfile
import threading
import importlib.util
import json
from unittest import mock
from pathlib import Path


ROOT = Path(__file__).resolve().parent.parent
sys.path.insert(0, str(ROOT / "scripts"))
import software_update_service as service  # noqa: E402


def release(version: str = "0.32.14") -> dict:
    artifact = service._asset_name()
    baseline = service._managed_component()
    return {
        "tag_name": f"v{version}",
        "html_url": f"https://github.com/ollama/ollama/releases/tag/v{version}",
        "draft": False,
        "prerelease": False,
        "assets": [{
            "name": artifact,
            "size": baseline["byteLength"] if version == baseline["version"] else 123456,
            "digest": "sha256:" + (baseline["sha256"] if version == baseline["version"] else "a" * 64),
            "browser_download_url": f"https://github.com/ollama/ollama/releases/download/v{version}/{artifact}",
        }],
    }


def refused(value: dict) -> bool:
    try:
        service.check_for_updates(lambda: value)
    except service.SoftwareUpdateError:
        return True
    return False


def main() -> int:
    with tempfile.TemporaryDirectory(prefix="haven42-frozen-update-resources-") as temporary:
        resources = Path(temporary).resolve()
        (resources / "config").mkdir()
        registry_name = "linux-alpha-component-registry.json" if sys.platform.startswith("linux") else "windows-alpha-component-registry.json"
        component_fixture = {"version": "0.40.16", "sha256": "a" * 64, "byteLength": 123}
        (resources / "config" / registry_name).write_text(json.dumps({"components": [component_fixture]}))
        with mock.patch.object(sys, "_MEIPASS", str(resources), create=True):
            spec = importlib.util.spec_from_file_location("frozen_update_probe", ROOT / "scripts/software_update_service.py")
            frozen_service = importlib.util.module_from_spec(spec)
            spec.loader.exec_module(frozen_service)
            assert frozen_service.ROOT == resources
            assert frozen_service._managed_component() == component_fixture
    result = service.check_for_updates(release)
    assert result["checkedBecauseUserRequested"] is True
    assert result["automaticChecksEnabled"] is False
    assert result["configurationPersisted"] is False
    assert result["userContentSent"] is False
    component = result["components"][0]
    assert component["managedVersion"] == "0.32.14"
    assert component["latestStableVersion"] == "0.32.14"
    assert component["managedVersionIsLatest"] is True
    assert component["availableForManagedSetup"] is True
    assert component["certificationStatus"] == "certified"
    assert component["downloadUrl"].endswith("/v0.32.14/" + service._asset_name())

    newer = service.check_for_updates(lambda: release("0.32.15"))["components"][0]
    assert newer["newerOfficialVersionAvailable"] is True
    assert newer["availableForManagedSetup"] is True
    assert newer["certificationStatus"] == "official-unverified"
    republished = release()
    republished["assets"][0]["digest"] = "sha256:" + "b" * 64
    assert service.check_for_updates(lambda: republished)["components"][0]["certificationStatus"] == "official-unverified"
    baseline = service._managed_component()
    with mock.patch.object(service.sys, "platform", "win32"), mock.patch.object(service, "_managed_component", return_value=baseline):
        pair = release("0.40.16")
        companion_name = "ollama-windows-amd64-rocm.zip"
        pair["assets"].append({"name": companion_name, "size": 98765, "digest": "sha256:" + "b" * 64,
            "browser_download_url": f"https://github.com/ollama/ollama/releases/download/v0.40.16/{companion_name}"})
        checked = service.check_for_updates(lambda: pair)["components"][0]
        companion = checked["additionalArtifacts"][0]
        assert companion["artifactName"] == companion_name and companion["latestStableVersion"] == checked["latestStableVersion"]
        assert companion["sha256"] == "b" * 64 and companion["downloadBytes"] == 98765
        pair["assets"][1]["digest"] = "invalid"
        assert "additionalArtifacts" not in service.check_for_updates(lambda: pair)["components"][0]

    hostile = []
    for mutation in (
        lambda value: value.update(draft=True),
        lambda value: value.update(prerelease=True),
        lambda value: value.update(tag_name="latest"),
        lambda value: value.update(html_url="https://example.invalid/release"),
        lambda value: value["assets"][0].update(digest="sha256:bad"),
        lambda value: value["assets"][0].update(browser_download_url="https://example.invalid/file"),
        lambda value: value["assets"][0].update(size=0),
        lambda value: value["assets"][0].update(size=True),
        lambda value: value.update(assets=[]),
    ):
        candidate = copy.deepcopy(release())
        mutation(candidate)
        hostile.append(candidate)
    assert all(refused(candidate) for candidate in hostile)
    hostile_component = dict(newer)
    hostile_component["downloadUrl"] = "https://example.invalid/ollama.zip"
    with tempfile.TemporaryDirectory(prefix="haven42-update-download-") as temporary:
        try:
            service.download_official_asset(
                hostile_component, Path(temporary) / "runtime.zip",
                threading.Event(), lambda _done, _total: None,
            )
            raise AssertionError("hostile update download URL was accepted")
        except service.SoftwareUpdateError:
            pass
    print(f"Software update service passed {13 + len(hostile)} policy and hostile checks.")
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
