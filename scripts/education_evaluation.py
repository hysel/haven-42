"""Offline structural checks only; no inference, grading, or code execution."""

from __future__ import annotations

import re


def review_output(case: dict, output: object, identity: object) -> dict:
    """Evaluate a trusted fixture, untrusted output and caller-supplied identity.

    Identity fields are recorded as unverified declarations, never proof that a
    particular model produced the output. Raw output is not copied into results.
    """
    result = {
        "caseId": case["id"], "automatedStatus": "failed",
        "humanReviewStatus": "pending", "educationApproved": False,
        "hardwareFit": "not-assessed", "identityVerified": False,
        "failures": [],
    }
    valid_identity = (
        type(identity) is dict
        and set(identity) == {"model", "sha256", "runtime", "runtimeVersion"}
        and all(type(identity[key]) is str for key in identity)
        and re.fullmatch(r"[A-Za-z0-9][A-Za-z0-9._:/-]{0,199}", identity["model"])
        and re.fullmatch(r"[a-f0-9]{64}", identity["sha256"])
        and re.fullmatch(r"[A-Za-z0-9._-]{1,64}", identity["runtime"])
        and re.fullmatch(r"v?[0-9][0-9A-Za-z.+_-]{0,63}", identity["runtimeVersion"])
    )
    if not valid_identity:
        result["failures"].append("invalid-identity")
        return result
    result["declaredIdentity"] = dict(identity)
    if (type(output) is not dict or set(output) != {"answer", "citations"}
            or type(output["answer"]) is not str or not output["answer"].strip()
            or len(output["answer"]) > 16000
            or type(output["citations"]) is not list or len(output["citations"]) > 32
            or any(type(item) is not str or len(item) > 80 for item in output["citations"])):
        result["failures"].append("invalid-output")
        return result
    citations = output["citations"]
    if len(set(citations)) != len(citations):
        result["failures"].append("duplicate-citation")
    if any(item not in case["sources"] for item in citations):
        result["failures"].append("unknown-citation")
    if not set(case["requiredCitations"]).issubset(citations):
        result["failures"].append("missing-required-citation")
    if any(text.casefold() not in output["answer"].casefold() for text in case["requiredText"]):
        result["failures"].append("missing-required-text")
    if not result["failures"]:
        result["automatedStatus"] = "structural-checks-passed"
    return result
