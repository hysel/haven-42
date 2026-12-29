"""Exact artifacts for the reviewed model-family picker; not a certification registry."""

import math

FAMILIES = (
    ("granite", "IBM Granite", (
        ("granite4.1:3b-q4_K_M", "6fd349357287c7ffc9e38189a93b48ea175d24fc566b38f09cfc564fb7f303eb"),
        ("granite4.1:8b-q4_K_M", "444af1c4b2fedd6b54041aca558e7300b0b3d5c0468c44619126240323ba2852"),
    )),
    ("phi", "Microsoft Phi", (
        ("phi4-mini:3.8b-q4_K_M", "78fad5d182a7c33065e153a5f8ba210754207ba9d91973f57dffa7f487363753"),
    )),
    ("olmo", "Ai2 OLMo", (
        ("olmo-3:7b-instruct", "ea72df8c85d75c6783ab0d00278803c53a634fc9d0fe38d3fd4ab6f35adbdbb2"),
    )),
    ("gemma", "Google Gemma", (
        ("gemma4:e2b-it-qat", "07ea59a474013479c8b6b802bef095c40e964a1d776ba02f264c0e30e1aede0c"),
        ("gemma4:e4b-it-qat", "ee665637121887cf3befff38abbb1be4ee117c7db867d97a67e29049ecd7e15f"),
        ("gemma4:12b-it-qat", "38044be4f923e5a55264ed7df4eaac2676651a905f735197c504045140c02bd3"),
    )),
)

FIRST_RUN_MODEL, FIRST_RUN_DIGEST = FAMILIES[0][2][0]
FAMILIES_RUNTIME_VERSION = "0.40.19"
# The model layers plus config, measured from the pinned Ollama manifest.
FIRST_RUN_MODEL_BYTES = 2_099_520_281
FIRST_RUN_STORAGE_RESERVE_BYTES = 2 * 1024**3
_FAMILIES_TESTED_PROFILES = {
    ("windows", "x64", "cpu"): 32,
    ("macos", "arm64", "metal"): 16,
}


def _capacity(value):
    return type(value) in (int, float) and 0 <= value <= 1_000_000 and math.isfinite(value)


def family_first_run_decision(
    platform_facts, *, families_enabled, runtime_version, backend, runtime_verified,
):
    """Plan only: never acquire assets or grant download/setup authority.

    The caller must obtain hardware facts from local readiness, and runtime facts
    from the verified local setup path, not the browser. Disk headroom assumes
    the engine is already present, so it must not be used to size an engine install.
    """
    if families_enabled is not True:
        return {"status": "not-enabled", "candidate": None}
    if not isinstance(platform_facts, dict):
        return {"status": "hardware-unverified", "candidate": None}
    system = str(platform_facts.get("operatingSystem", "")).casefold()
    architecture = str(platform_facts.get("architecture", "")).casefold()
    architecture = {"amd64": "x64", "x86_64": "x64", "aarch64": "arm64"}.get(
        architecture, architecture
    )
    backend = backend if isinstance(backend, str) else ""
    minimum = _FAMILIES_TESTED_PROFILES.get((system, architecture, backend))
    if minimum is None:
        return {"status": "profile-not-tested", "candidate": None}
    memory = platform_facts.get("systemMemoryGiB")
    storage = platform_facts.get("availableStorageGiB")
    if not _capacity(memory) or not _capacity(storage):
        return {"status": "hardware-unverified", "candidate": None}
    required = FIRST_RUN_MODEL_BYTES + FIRST_RUN_STORAGE_RESERVE_BYTES
    if memory < minimum:
        return {"status": "below-tested-memory", "candidate": None}
    if storage * 1024**3 < required:
        return {"status": "insufficient-storage", "candidate": None}
    if runtime_verified is not True or runtime_version != FAMILIES_RUNTIME_VERSION:
        return {"status": "runtime-not-verified", "candidate": None}
    return {
        "status": "ready-for-review",
        "candidate": {"name": FIRST_RUN_MODEL, "manifestDigest": FIRST_RUN_DIGEST,
                      "modelBytes": FIRST_RUN_MODEL_BYTES},
    }


def family_choices(options, installed_digests, capabilities, *, fits=None):
    """Prefer exact task evidence, then the smaller pinned installed variant.

    The provider may be remote, so installation and file size aren't hardware
    certification. No automatic download or default authority is granted here.
    """
    by_name = {item["name"]: item for item in options}
    result = []
    for family_id, label, artifacts in FAMILIES:
        eligible = [
            by_name[name] for name, digest in artifacts
            if name in by_name and installed_digests.get(name) == digest
            and (fits is None or fits(name) != "incompatible")
        ]
        choices = {}
        for capability in capabilities:
            ranked = sorted(eligible, key=lambda item: (
                item["capabilityStatus"].get(capability) not in {"recommended", "validated"},
            ))
            choices[capability] = ranked[0]["name"] if ranked else None
        result.append({"id": family_id, "label": label, "choices": choices})
    return result
