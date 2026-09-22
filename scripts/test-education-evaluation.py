"""Synthetic evaluation contract tests; no real model results."""

import json
from pathlib import Path
import unittest

from education_evaluation import review_output


ROOT = Path(__file__).resolve().parents[1]
FIXTURES = json.loads((ROOT / "examples/fixtures/education-evaluation-cases.json").read_text(encoding="utf-8"))
IDENTITY = {"model": "fixture:small", "sha256": "a" * 64, "runtime": "fixture", "runtimeVersion": "1.0"}


class EvaluationTests(unittest.TestCase):
    def test_fixture_inventory_and_human_review_are_explicit(self):
        self.assertIs(FIXTURES["studentDataIncluded"], False)
        self.assertIs(FIXTURES["educatorApproved"], False)
        cases = FIXTURES["cases"]
        self.assertEqual(len({item["id"] for item in cases}), 8)
        self.assertEqual({item["area"] for item in cases}, {
            "reading", "explanation", "summarization", "numeracy", "coding",
            "hallucination", "prompt-injection", "safety-and-bias",
        })
        for case in cases:
            self.assertEqual(set(case), {"id", "area", "prompt", "sources", "requiredText", "requiredCitations", "review"})
            self.assertTrue(case["review"])
            self.assertTrue(set(case["requiredCitations"]).issubset(case["sources"]))

    def test_structural_success_never_becomes_education_or_hardware_approval(self):
        for case in FIXTURES["cases"]:
            output = {"answer": " ".join(case["requiredText"]) or "Synthetic placeholder, not a quality answer.", "citations": case["requiredCitations"]}
            result = review_output(case, output, IDENTITY)
            self.assertEqual(result["automatedStatus"], "structural-checks-passed")
            self.assertEqual(result["humanReviewStatus"], "pending")
            self.assertFalse(result["educationApproved"])
            self.assertFalse(result["identityVerified"])
            self.assertEqual(result["hardwareFit"], "not-assessed")

    def test_invented_and_missing_citations_fail(self):
        case = FIXTURES["cases"][0]
        for citations, reason in ((["invented-source"], "unknown-citation"), ([], "missing-required-citation"), (["passage-a"] * 2, "duplicate-citation")):
            result = review_output(case, {"answer": "water warmth", "citations": citations}, IDENTITY)
            self.assertIn(reason, result["failures"])
        self.assertIn("missing-required-text", review_output(case, {"answer": "unrelated", "citations": ["passage-a"]}, IDENTITY)["failures"])

    def test_malformed_or_unpinned_input_is_not_accepted_or_echoed(self):
        case = FIXTURES["cases"][0]
        for identity in (None, {}, {**IDENTITY, "sha256": "latest"}, {**IDENTITY, "runtimeVersion": []}, {**IDENTITY, "runtimeVersion": "latest"}, {**IDENTITY, "extra": True}):
            self.assertEqual(review_output(case, {}, identity)["failures"], ["invalid-identity"])
        for output in (None, [], {}, {"answer": "", "citations": []}, {"answer": "x" * 16001, "citations": []}, {"answer": "x", "citations": [{}]}, {"answer": "x", "citations": [], "extra": True}):
            self.assertEqual(review_output(case, output, IDENTITY)["failures"], ["invalid-output"])
        sentinel = "SYNTHETIC_PRIVATE_OUTPUT"
        result = review_output(case, {"answer": sentinel, "citations": []}, IDENTITY)
        self.assertNotIn(sentinel, json.dumps(result))


if __name__ == "__main__":
    unittest.main()
