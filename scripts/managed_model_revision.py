"""Revision identity for managed Ollama models; catalog hashes are evidence, not tags.

Ollama verifies downloaded blob hashes. A valid installed manifest digest identifies
the revision to test locally; it does not inherit certification from a catalog tag.
Metadata retrieval is bounded and never downloads model weights. This module has
no process or filesystem effects.
"""
from __future__ import annotations

import re
import json
import hashlib
import urllib.request
import urllib.parse
from typing import Any
from http_transport import open_http


DIGEST = re.compile(r"[0-9a-f]{64}")


class _ConfigRedirect(urllib.request.HTTPRedirectHandler):
    """Only the registry's public Cloudflare storage may serve config metadata."""
    def __init__(self) -> None:
        self.count = 0

    def redirect_request(self, req, fp, code, msg, headers, newurl):
        self.count += 1
        try:
            parsed = urllib.parse.urlsplit(newurl)
            port = parsed.port
        except ValueError as error:
            raise ValueError("model-metadata-unavailable") from error
        if (self.count > 2 or parsed.scheme != "https" or parsed.username or parsed.password
            or any(ord(character) <= 32 or ord(character) == 127 for character in newurl)
            or parsed.fragment or port not in (None, 443)
            or not (parsed.hostname == "registry.ollama.ai" or re.fullmatch(
                r"[0-9a-f]{32}\.r2\.cloudflarestorage\.com", parsed.hostname or ""))):
            raise ValueError("model-metadata-unavailable")
        return super().redirect_request(req, fp, code, msg, headers, newurl)


def _read_config_blob(request: urllib.request.Request) -> bytes:
    # No credentials, cookies, device information, model weights, or arbitrary
    # hosts. Verify both the advertised size and content hash at the caller.
    opener = urllib.request.build_opener(_ConfigRedirect())
    with opener.open(request, timeout=20) as response:
        return response.read(65537)


def revision_size_budget(model: dict[str, Any]) -> int:
    # Leave room for the runtime, context and the OS on every machine eligible
    # for this automatic choice. A larger revision requires a new fit decision.
    return int(model["minimumSystemMemoryGiB"] * (1024 ** 3) // 2)


def revision_metadata(model: dict[str, Any], runtime_version: str | None = None) -> dict[str, int]:
    name = model["name"]
    if not re.fullmatch(r"[a-z0-9][a-z0-9.-]{0,63}:[a-z0-9][a-z0-9._-]{0,63}", name):
        raise ValueError("invalid-managed-model-record")
    family, tag = name.split(":")
    request = urllib.request.Request(
        f"https://registry.ollama.ai/v2/library/{family}/manifests/{tag}",
        headers={"Accept": "application/vnd.docker.distribution.manifest.v2+json"},
    )
    try:
        with open_http(request, timeout=20) as response:
            raw = response.read(256 * 1024 + 1)
        if len(raw) > 256 * 1024:
            raise ValueError("invalid-managed-model-record")
        manifest = json.loads(raw)
        layers = manifest.get("layers") if isinstance(manifest, dict) else None
        if not isinstance(layers, list) or not 1 <= len(layers) <= 64:
            raise ValueError("invalid-managed-model-record")
        total = 0
        for layer in layers:
            if not isinstance(layer, dict):
                raise ValueError("invalid-managed-model-record")
            normalized_digest(layer.get("digest"))
            size = layer.get("size")
            if type(size) is not int or not 0 <= size <= 128 * 1024 ** 3:
                raise ValueError("invalid-managed-model-record")
            total += size
        if not 0 < total <= revision_size_budget(model):
            raise ValueError("managed-model-revision-too-large")
        config = manifest.get("config")
        if config is not None:
            if not isinstance(config, dict) or type(config.get("size")) is not int or not 1 <= config["size"] <= 65536:
                raise ValueError("invalid-managed-model-record")
            config_digest = normalized_digest(config.get("digest"))
            total += config["size"]
            if total > revision_size_budget(model):
                raise ValueError("managed-model-revision-too-large")
            config_request = urllib.request.Request(
                f"https://registry.ollama.ai/v2/library/{family}/blobs/sha256:{config_digest}",
            )
            config_raw = _read_config_blob(config_request)
            if len(config_raw) != config["size"] or hashlib.sha256(config_raw).hexdigest() != config_digest:
                raise ValueError("invalid-managed-model-record")
            config_value = json.loads(config_raw)
            if not isinstance(config_value, dict):
                raise ValueError("invalid-managed-model-record")
            required = config_value.get("requires")
            if required is not None and runtime_version is not None:
                if not isinstance(required, str) or not re.fullmatch(r"\d{1,4}\.\d{1,4}\.\d{1,4}", required) or not re.fullmatch(r"\d{1,4}\.\d{1,4}\.\d{1,4}", runtime_version):
                    raise ValueError("model-runtime-compatibility-unknown")
                if tuple(map(int, runtime_version.split("."))) < tuple(map(int, required.split("."))):
                    raise ValueError("managed-model-runtime-update-required")
        return {"downloadBytes": total}
    except (OSError, UnicodeError, json.JSONDecodeError) as error:
        raise ValueError("model-metadata-unavailable") from error


class DownloadProgress:
    """Track each advertised layer once and reject growth after preflight."""
    def __init__(self, total: int):
        self.total = total
        self.completed: dict[str, int] = {}
        self.expected: dict[str, int] = {}

    def observe(self, item: dict[str, Any]) -> int | None:
        completed, expected, digest = item.get("completed"), item.get("total"), item.get("digest")
        if (type(completed) is not int or type(expected) is not int
            or not 0 <= completed <= expected or not isinstance(digest, str)
            or not re.fullmatch(r"(?:sha256:)?[0-9a-f]{64}", digest)):
            return None
        digest = normalized_digest(digest)
        if digest in self.expected and self.expected[digest] != expected:
            raise ValueError("managed-model-revision-changed")
        self.expected[digest] = expected
        if len(self.expected) > 65 or sum(self.expected.values()) > self.total:
            raise ValueError("managed-model-revision-changed")
        self.completed[digest] = max(self.completed.get(digest, 0), completed)
        return sum(self.completed.values())


def normalized_digest(value: Any) -> str:
    if not isinstance(value, str):
        raise ValueError("invalid-managed-model-record")
    value = value.removeprefix("sha256:")
    if not DIGEST.fullmatch(value):
        raise ValueError("invalid-managed-model-record")
    return value


def installed_revision(model: dict[str, Any], records: Any) -> dict[str, Any] | None:
    if not isinstance(records, list):
        raise ValueError("invalid-managed-model-record")
    matches = [item for item in records if isinstance(item, dict) and item.get("name") == model["name"]]
    if not matches:
        return None
    if len(matches) != 1:
        raise ValueError("invalid-managed-model-record")
    record = matches[0]
    digest = normalized_digest(record.get("digest"))
    if "size" in record and (type(record["size"]) is not int or not 0 < record["size"] <= 128 * 1024 ** 3):
        raise ValueError("invalid-managed-model-record")
    if digest != model["manifestDigest"]:
        size = record.get("size")
        if type(size) is not int or size <= 0:
            raise ValueError("invalid-managed-model-record")
        if size > revision_size_budget(model):
            raise ValueError("managed-model-revision-too-large")
    return {
        "name": model["name"], "manifestDigest": digest,
        "catalogDigestMatched": digest == model["manifestDigest"],
        "sizeBytes": record.get("size") if type(record.get("size")) is int and record["size"] > 0 else model["modelBytes"],
    }


def receipt_digest(receipt: dict[str, Any], model: dict[str, Any]) -> str:
    # Older completion receipts were accepted only for the pinned catalog digest.
    return normalized_digest(receipt.get("modelDigest", model["manifestDigest"]))


def valid_revision_receipt(receipt: Any, keys: set[str]) -> bool:
    if not isinstance(receipt, dict) or set(receipt) not in (keys, keys | {"modelDigest"}):
        return False
    try:
        if "modelDigest" in receipt:
            normalized_digest(receipt["modelDigest"])
    except ValueError:
        return False
    return True
