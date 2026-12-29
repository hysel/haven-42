#!/usr/bin/env python3
"""Effect-free origin eligibility; never grants qualification or downloads a model.

This module is a migration building block, not an activated application gate. Callers
must not claim enforcement until all entry points and replacement defaults migrate.
"""

from __future__ import annotations

import json
from pathlib import Path
import re
import sys
from urllib.parse import urlsplit


ROOT = Path(getattr(sys, "_MEIPASS", Path(__file__).resolve().parents[1]))
POLICY_PATH = ROOT / "config/model-origin-policy.json"
HEX64 = re.compile(r"[0-9a-f]{64}")
MODEL = re.compile(r"[a-z0-9][a-z0-9._/-]{0,127}:[a-zA-Z0-9._+-]{1,128}")
ID = re.compile(r"[a-z][a-z0-9-]{0,63}")


class ModelOriginPolicyError(ValueError):
    """Origin policy is invalid; no model may inherit permission from it."""


def _https_source(value: object) -> bool:
    if not isinstance(value, str) or len(value) > 1024:
        return False
    try:
        parsed = urlsplit(value)
        return bool(parsed.scheme == "https" and parsed.hostname and parsed.username is None
                    and parsed.password is None and parsed.port in (None, 443)
                    and not parsed.fragment and not parsed.query
                    and not any(ord(char) <= 32 for char in value))
    except ValueError:
        return False


def validate_policy(value: object) -> dict:
    """Validate reviewed records, including every recorded base-model developer."""
    if (not isinstance(value, dict)
            or set(value) != {"schemaVersion", "policyId", "reviewedOn", "scope",
                              "defaultDecision", "eligibilityIsQualification",
                              "organizations", "artifacts"}
            or type(value["schemaVersion"]) is not int or value["schemaVersion"] != 1
            or value["policyId"] != "haven42.us-model-developers"
            or value["scope"] != "original-developer-and-base-model-lineage"
            or value["defaultDecision"] != "deny"
            or value["eligibilityIsQualification"] is not False
            or not isinstance(value["reviewedOn"], str)
            or not re.fullmatch(r"\d{4}-\d{2}-\d{2}", value["reviewedOn"])):
        raise ModelOriginPolicyError("invalid-model-origin-policy")
    organizations, artifacts = value["organizations"], value["artifacts"]
    if (not isinstance(organizations, list) or not 1 <= len(organizations) <= 128
            or not isinstance(artifacts, list) or len(artifacts) > 4096):
        raise ModelOriginPolicyError("invalid-model-origin-records")
    organization_ids = set()
    for organization in organizations:
        if (not isinstance(organization, dict)
                or set(organization) != {"id", "name", "country", "locationSource"}
                or not isinstance(organization["id"], str)
                or not ID.fullmatch(organization["id"])
                or organization["id"] in organization_ids
                or not isinstance(organization["name"], str)
                or not 1 <= len(organization["name"]) <= 160
                or organization["country"] != "US"
                or not _https_source(organization["locationSource"])):
            raise ModelOriginPolicyError("invalid-model-developer")
        organization_ids.add(organization["id"])
    seen = set()
    for artifact in artifacts:
        if (not isinstance(artifact, dict)
                or set(artifact) != {"model", "manifestDigest", "developer",
                                     "baseModelDevelopers", "developmentSource", "artifactSource"}
                or not isinstance(artifact["model"], str)
                or not MODEL.fullmatch(artifact["model"])
                or not isinstance(artifact["manifestDigest"], str)
                or not HEX64.fullmatch(artifact["manifestDigest"])
                or not isinstance(artifact["developer"], str)
                or artifact["developer"] not in organization_ids
                or not isinstance(artifact["baseModelDevelopers"], list)
                or not 1 <= len(artifact["baseModelDevelopers"]) <= 32
                or any(not isinstance(item, str) or item not in organization_ids
                       for item in artifact["baseModelDevelopers"])
                or len(set(artifact["baseModelDevelopers"])) != len(artifact["baseModelDevelopers"])
                or not _https_source(artifact["developmentSource"])
                or not _https_source(artifact["artifactSource"])):
            raise ModelOriginPolicyError("invalid-model-origin-artifact")
        identity = (artifact["model"], artifact["manifestDigest"])
        if identity in seen:
            raise ModelOriginPolicyError("duplicate-model-origin-artifact")
        seen.add(identity)
    return value


def load_policy(path: Path = POLICY_PATH) -> dict:
    try:
        if path.is_symlink() or not path.is_file() or path.stat().st_size > 2 * 1024 * 1024:
            raise ModelOriginPolicyError("unsafe-model-origin-policy")
        return validate_policy(json.loads(path.read_text(encoding="utf-8")))
    except (OSError, UnicodeError, json.JSONDecodeError) as error:
        raise ModelOriginPolicyError("unreadable-model-origin-policy") from error


def origin_eligible(model: object, manifest_digest: object, *, policy: dict | None = None) -> bool:
    """Require a reviewed exact identity; a familiar name or US mirror is insufficient."""
    reviewed = load_policy() if policy is None else validate_policy(policy)
    if (not isinstance(model, str) or not MODEL.fullmatch(model)
            or not isinstance(manifest_digest, str) or not HEX64.fullmatch(manifest_digest)):
        return False
    return any(item["model"] == model and item["manifestDigest"] == manifest_digest
               for item in reviewed["artifacts"])
