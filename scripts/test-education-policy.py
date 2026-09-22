"""Offline adversarial checks for the unintegrated policy prototype."""

import copy
import json
import socket
import unittest
from unittest.mock import patch

from education_policy import ACTIONS, evaluate, validate_policy, EducationPolicyError


MODEL = {"id": "fixture:small", "sha256": "a" * 64}
ENDPOINT = "http://127.0.0.1:11434"
CREDENTIAL_URL = "".join(["https://", "fixture-user", ":", "fixture-secret", "@", "example.test:443"])


def policy():
    return {"schemaVersion": 1, "kind": "haven42-school-policy-prototype",
            "allowedActions": sorted(ACTIONS), "models": [MODEL.copy()], "endpoints": [ENDPOINT]}


def request(action="inference"):
    return {"action": action, "model": None if action == "web.research" else MODEL.copy(), "endpoint": ENDPOINT}


class PolicyTests(unittest.TestCase):
    def test_all_actions_are_effect_free_and_do_not_mutate_inputs(self):
        for action in sorted(ACTIONS):
            with self.subTest(action=action):
                p, r = policy(), request(action)
                before = copy.deepcopy((p, r))
                with patch("builtins.open", side_effect=AssertionError("file access")), patch.object(socket, "socket", side_effect=AssertionError("network")):
                    result = evaluate(p, r)
                self.assertEqual((p, r), before)
                self.assertEqual(result["status"], "eligible-for-separate-review")
                self.assertIs(result["executionAuthorized"], False)
                self.assertIs(result["runtimeIntegrated"], False)

    def test_policy_rejects_schema_drift_and_wrong_types(self):
        invalid = [None, [], True, {}, {**policy(), "administrator": True}]
        for field in policy():
            p = policy()
            del p[field]
            invalid.append(p)
        for field, values in {
            "schemaVersion": [True, 0, 2, "1"], "kind": [None, "personal"],
            "allowedActions": [None, "inference", [{}], ["*"], ["inference"] * 65, ["inference"] * 2],
            "models": [None, ["fixture"], [{**MODEL, "extra": True}], [{**MODEL, "sha256": "latest"}], [MODEL] * 2],
            "endpoints": [None, [ENDPOINT] * 2, [CREDENTIAL_URL], ["https://example.test:443/path"], ["https://example.test:443?x=1"], ["http://localhost"], ["http://LOCALHOST:80"], ["http://localhost:99999"], ["http://localhost:80\n"]],
        }.items():
            invalid.extend({**policy(), field: value} for value in values)
        for p in invalid:
            with self.subTest(policy=p):
                with self.assertRaises(EducationPolicyError):
                    validate_policy(p)
                result = evaluate(p, request())
                self.assertEqual(result["reason"], "invalid-policy")
                self.assertEqual(result["status"], "denied")

    def test_explicit_scope_and_empty_policy(self):
        empty = {**policy(), "allowedActions": [], "models": [], "endpoints": []}
        self.assertEqual(evaluate(empty, request())["reason"], "action-not-in-policy")
        for field in ("models", "endpoints"):
            self.assertEqual(evaluate({**policy(), field: []}, request())["reason"], "invalid-policy")
        for field, value, reason in (
            ("action", "model.download", "action-not-in-policy"),
            ("model", {**MODEL, "sha256": "b" * 64}, "model-not-in-policy"),
            ("model", {**MODEL, "id": "fixture:different"}, "model-not-in-policy"),
            ("endpoint", "http://localhost:11434", "endpoint-not-in-policy"),
        ):
            p = {**policy(), "allowedActions": ["inference"]}
            self.assertEqual(evaluate(p, {**request(), field: value})["reason"], reason)

    def test_malformed_requests_fail_without_echoing_data(self):
        sentinel = "SYNTHETIC_STUDENT_PRIVATE_CONTENT"
        invalid = [None, [], {}, {**request(), "prompt": sentinel}, request("unknown")]
        invalid += [{**request(), field: value} for field, value in (
            ("action", []), ("model", None), ("model", {**MODEL, "id": sentinel + "\n"}),
            ("endpoint", CREDENTIAL_URL),
        )]
        invalid.append({**request("web.research"), "model": MODEL})
        for item in invalid:
            with self.subTest(request=item):
                result = evaluate(policy(), item)
                self.assertEqual(result["reason"], "invalid-request")
                self.assertNotIn(sentinel, json.dumps(result))
                self.assertNotIn("secret", json.dumps(result))


if __name__ == "__main__":
    unittest.main()
