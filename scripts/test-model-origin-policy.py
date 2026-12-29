#!/usr/bin/env python3
"""Offline origin-policy tests; do not download models or confer qualification."""

from __future__ import annotations

from copy import deepcopy
import json
from pathlib import Path
import tempfile
from types import SimpleNamespace
import unittest
from unittest import mock

from model_origin_policy import (
    ModelOriginPolicyError, load_policy, origin_eligible, validate_policy,
)


class OriginPolicyTests(unittest.TestCase):
    def setUp(self):
        self.policy = load_policy()
        self.artifact = self.policy["artifacts"][0]

    def test_all_reviewed_exact_identities_are_origin_eligible(self):
        for artifact in self.policy["artifacts"]:
            with self.subTest(model=artifact["model"]):
                self.assertTrue(origin_eligible(artifact["model"], artifact["manifestDigest"]))

    def test_eligibility_is_not_a_qualification_claim(self):
        self.assertIs(self.policy["eligibilityIsQualification"], False)
        self.assertNotIn("automaticSelectionAllowed", self.policy)

    def test_changed_digest_requires_review(self):
        self.assertFalse(origin_eligible(self.artifact["model"], "0" * 64))

    def test_unknown_models_are_denied(self):
        self.assertFalse(origin_eligible("unreviewed-model:1b", self.artifact["manifestDigest"]))

    def test_a_us_distributor_does_not_inherit_origin(self):
        self.assertFalse(origin_eligible("us-distributor/" + self.artifact["model"],
                                         self.artifact["manifestDigest"]))

    def test_family_prefix_does_not_authorize_a_derivative(self):
        self.assertFalse(origin_eligible(self.artifact["model"].replace(":", "-derivative:"),
                                         self.artifact["manifestDigest"]))

    def test_arbitrary_tag_does_not_inherit_origin(self):
        self.assertFalse(origin_eligible(self.artifact["model"].split(":")[0] + ":latest",
                                         self.artifact["manifestDigest"]))

    def test_malformed_identity_is_denied(self):
        for name, digest in ((None, None), ([], {}), ("../model:tag", "0" * 64),
                             (self.artifact["model"], None),
                             (self.artifact["model"], "sha256:" + self.artifact["manifestDigest"]),
                             (self.artifact["model"], self.artifact["manifestDigest"].upper())):
            with self.subTest(name=name, digest=digest):
                self.assertFalse(origin_eligible(name, digest, policy=self.policy))

    def test_unknown_developer_is_rejected(self):
        self.policy["artifacts"][0]["developer"] = "unreviewed-developer"
        with self.assertRaisesRegex(ModelOriginPolicyError, "invalid-model-origin-artifact"):
            validate_policy(self.policy)

    def test_non_us_developer_is_rejected(self):
        self.policy["organizations"][0]["country"] = "ZZ"
        with self.assertRaisesRegex(ModelOriginPolicyError, "invalid-model-developer"):
            validate_policy(self.policy)

    def test_unknown_base_lineage_is_rejected(self):
        self.policy["artifacts"][0]["baseModelDevelopers"].append("unreviewed-base")
        with self.assertRaisesRegex(ModelOriginPolicyError, "invalid-model-origin-artifact"):
            validate_policy(self.policy)

    def test_empty_lineage_is_not_treated_as_us(self):
        self.policy["artifacts"][0]["baseModelDevelopers"] = []
        with self.assertRaises(ModelOriginPolicyError):
            validate_policy(self.policy)

    def test_duplicate_artifact_is_rejected(self):
        self.policy["artifacts"].append(deepcopy(self.artifact))
        with self.assertRaisesRegex(ModelOriginPolicyError, "duplicate-model-origin-artifact"):
            validate_policy(self.policy)

    def test_duplicate_organization_is_rejected(self):
        self.policy["organizations"].append(deepcopy(self.policy["organizations"][0]))
        with self.assertRaises(ModelOriginPolicyError):
            validate_policy(self.policy)

    def test_missing_provenance_is_rejected(self):
        for field in ("developmentSource", "artifactSource", "baseModelDevelopers"):
            with self.subTest(field=field):
                changed = deepcopy(self.policy)
                del changed["artifacts"][0][field]
                with self.assertRaises(ModelOriginPolicyError):
                    validate_policy(changed)

    def test_invalid_policy_never_grants_eligibility(self):
        for field, invalid in (("defaultDecision", "allow"), ("eligibilityIsQualification", True),
                               ("schemaVersion", True), ("organizations", {}), ("artifacts", {})):
            with self.subTest(field=field):
                changed = deepcopy(self.policy)
                changed[field] = invalid
                with self.assertRaises(ModelOriginPolicyError):
                    origin_eligible(self.artifact["model"], self.artifact["manifestDigest"], policy=changed)

    def test_source_must_be_https_without_embedded_credentials(self):
        for source in ("http://example.org/source",
                       "https://example.org:999999/source", "https://example.org/source?token=x",
                       "https://example.org/source\n", None):
            with self.subTest(source=source):
                changed = deepcopy(self.policy)
                changed["artifacts"][0]["developmentSource"] = source
                with self.assertRaises(ModelOriginPolicyError):
                    validate_policy(changed)

    def test_parsed_userinfo_is_rejected_without_storing_a_credential_url(self):
        for userinfo in ({"username": "fixture-user", "password": None},
                         {"username": "", "password": None},
                         {"username": None, "password": ""},
                         {"username": None, "password": "fixture-password"}):
            parsed = SimpleNamespace(scheme="https", hostname="example.org", port=None,
                                     fragment="", query="", **userinfo)
            with self.subTest(userinfo=userinfo):
                with mock.patch("model_origin_policy.urlsplit", return_value=parsed):
                    with self.assertRaises(ModelOriginPolicyError):
                        validate_policy(self.policy)

    def test_unreadable_or_malformed_policy_fails_closed(self):
        with tempfile.TemporaryDirectory(prefix="haven42-origin-policy-") as directory:
            missing = Path(directory) / "missing.json"
            with self.assertRaises(ModelOriginPolicyError):
                load_policy(missing)
            with self.assertRaises(ModelOriginPolicyError):
                load_policy(Path(directory))
        with self.assertRaises(ModelOriginPolicyError):
            validate_policy(None)
        with self.assertRaises(ModelOriginPolicyError):
            validate_policy(json.loads("{}"))


if __name__ == "__main__":
    unittest.main()
