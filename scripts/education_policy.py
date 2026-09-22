"""Effect-free school-policy prototype; never an execution authorization.

No environment, disk, network, provider, or application integration. Callers must
still perform trusted-policy loading, ordinary approval, hardware/transport and
artifact verification. Eligibility here cannot replace any of those boundaries.
"""

from __future__ import annotations

import re
from urllib.parse import urlsplit


ACTIONS = frozenset({"inference", "model.download", "attachment.text", "attachment.image", "web.research"})
MODEL_ID = re.compile(r"[A-Za-z0-9][A-Za-z0-9._:/-]{0,199}")
DIGEST = re.compile(r"[a-f0-9]{64}")
MAX_ENTRIES = 64


class EducationPolicyError(ValueError):
    """A constant error code, never the rejected policy or user data."""


def _fields(value: object, expected: set[str]) -> dict:
    if type(value) is not dict or set(value) != expected:
        raise EducationPolicyError("invalid-fields")
    return value


def _model(value: object) -> tuple[str, str]:
    item = _fields(value, {"id", "sha256"})
    if (type(item["id"]) is not str or not MODEL_ID.fullmatch(item["id"])
            or type(item["sha256"]) is not str or not DIGEST.fullmatch(item["sha256"])):
        raise EducationPolicyError("invalid-model-identity")
    return item["id"], item["sha256"]


def _endpoint(value: object) -> str:
    # Deliberately narrow canonical form, not a DNS or destination safety check.
    if type(value) is not str or not 1 <= len(value) <= 300 or not value.isascii():
        raise EducationPolicyError("invalid-endpoint")
    try:
        parts = urlsplit(value)
        if (parts.scheme not in {"http", "https"} or not parts.hostname
                or parts.username is not None or parts.password is not None
                or parts.path or parts.query or parts.fragment
                or not parts.port or not re.fullmatch(r"[a-z0-9.-]+", parts.hostname)
                or value != f"{parts.scheme}://{parts.hostname}:{parts.port}"):
            raise ValueError
    except ValueError:
        raise EducationPolicyError("invalid-endpoint") from None
    return value


def _list(value: object) -> list:
    if type(value) is not list or len(value) > MAX_ENTRIES:
        raise EducationPolicyError("invalid-list")
    return value


def validate_policy(value: object) -> tuple[frozenset, frozenset, frozenset]:
    policy = _fields(value, {"schemaVersion", "kind", "allowedActions", "models", "endpoints"})
    if type(policy["schemaVersion"]) is not int or policy["schemaVersion"] != 1:
        raise EducationPolicyError("unsupported-version")
    if policy["kind"] != "haven42-school-policy-prototype":
        raise EducationPolicyError("invalid-kind")
    actions = _list(policy["allowedActions"])
    if any(type(action) is not str or action not in ACTIONS for action in actions):
        raise EducationPolicyError("invalid-action")
    models = [_model(item) for item in _list(policy["models"])]
    endpoints = [_endpoint(item) for item in _list(policy["endpoints"])]
    if len(set(actions)) != len(actions) or len(set(models)) != len(models) or len(set(endpoints)) != len(endpoints):
        raise EducationPolicyError("duplicate-entry")
    if any(action != "web.research" for action in actions) and (not models or not endpoints):
        raise EducationPolicyError("missing-model-scope")
    if "web.research" in actions and not endpoints:
        raise EducationPolicyError("missing-research-scope")
    return frozenset(actions), frozenset(models), frozenset(endpoints)


def evaluate(policy: object, request: object) -> dict:
    """Return policy eligibility only. Invalid inputs are denied, not defaulted."""
    result = {
        "schemaVersion": 1, "status": "denied", "reason": "invalid-policy",
        "executionAuthorized": False, "runtimeIntegrated": False,
    }
    try:
        actions, models, endpoints = validate_policy(policy)
    except EducationPolicyError:
        return result
    result["reason"] = "invalid-request"
    try:
        item = _fields(request, {"action", "model", "endpoint"})
        action = item["action"]
        if type(action) is not str or action not in ACTIONS:
            raise EducationPolicyError("invalid-action")
        endpoint = _endpoint(item["endpoint"])
        if action == "web.research":
            if item["model"] is not None:
                raise EducationPolicyError("unexpected-model")
            model = None
        else:
            model = _model(item["model"])
    except EducationPolicyError:
        return result
    if action not in actions:
        result["reason"] = "action-not-in-policy"
    elif endpoint not in endpoints:
        result["reason"] = "endpoint-not-in-policy"
    elif model is not None and model not in models:
        result["reason"] = "model-not-in-policy"
    else:
        result.update(status="eligible-for-separate-review", reason="policy-match")
    return result
