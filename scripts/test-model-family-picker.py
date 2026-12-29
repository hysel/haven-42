"""Offline tests for exact, deterministic model-family resolution."""

import unittest

from model_family_picker import FAMILIES, family_choices, family_first_run_decision


class FamilyChoicesTest(unittest.TestCase):
    def test_only_four_family_rows_and_no_uninstalled_choice(self):
        result = family_choices([], {}, ["chat"])
        self.assertEqual([row["id"] for row in result], ["granite", "phi", "olmo", "gemma"])
        self.assertTrue(all(row["choices"]["chat"] is None for row in result))

    def test_evidence_rank_fit_and_exact_revision(self):
        small, large = FAMILIES[0][2]
        options = [
            {"name": large[0], "capabilityStatus": {"chat": "validated"}},
            {"name": small[0], "capabilityStatus": {}},
        ]
        digests = dict((small, large))
        def chosen(task, **kwargs):
            return family_choices(options, digests, [task], **kwargs)[0]["choices"][task]

        self.assertEqual(chosen("chat"), large[0])
        self.assertEqual(chosen("write"), small[0])
        self.assertEqual(chosen("chat", fits=lambda name: "incompatible" if name == large[0] else "unknown"), small[0])
        digests[large[0]] = "0" * 64
        self.assertEqual(chosen("chat"), small[0])
        del digests[small[0]]
        self.assertIsNone(chosen("chat"))


class FamilyFirstRunTest(unittest.TestCase):
    windows = {"operatingSystem": "windows", "architecture": "AMD64",
               "systemMemoryGiB": 32, "availableStorageGiB": 8}
    mac = {"operatingSystem": "macos", "architecture": "arm64",
           "systemMemoryGiB": 16, "availableStorageGiB": 8}

    def decide(self, facts, **overrides):
        inputs = {"families_enabled": True, "backend": "cpu",
                  "runtime_version": "0.40.19", "runtime_verified": True}
        return family_first_run_decision(facts, **(inputs | overrides))

    def test_matched_windows_and_mac_profiles_return_only_pinned_granite(self):
        for facts, backend in [(self.windows, "cpu"), (self.mac, "metal")]:
            with self.subTest(backend=backend):
                result = self.decide(facts, backend=backend)
                self.assertEqual(result["status"], "ready-for-review")
                self.assertEqual((result["candidate"]["name"], result["candidate"]["manifestDigest"]),
                                 ("granite4.1:3b-q4_K_M",
                                  "6fd349357287c7ffc9e38189a93b48ea175d24fc566b38f09cfc564fb7f303eb"))

    def test_family_choice_is_opt_in_and_does_not_supply_a_general_default(self):
        for setting in (False, None, "true", 1):
            with self.subTest(setting=setting):
                self.assertEqual(self.decide(self.windows, families_enabled=setting),
                                 {"status": "not-enabled", "candidate": None})

    def test_unverified_runtime_and_unmeasured_backend_have_no_fallback(self):
        cases = [
            ({"runtime_version": "0.32.14"}, "runtime-not-verified"),
            ({"runtime_version": "0.40.20"}, "runtime-not-verified"),
            ({"runtime_verified": False}, "runtime-not-verified"),
            ({"backend": "vulkan"}, "profile-not-tested"),
        ]
        for override, status in cases:
            with self.subTest(override=override):
                self.assertEqual(self.decide(self.windows, **override),
                                 {"status": status, "candidate": None})

    def test_low_memory_unknown_capacity_and_insufficient_disk_never_select(self):
        for facts, status in [
            ({"systemMemoryGiB": 8}, "below-tested-memory"),
            ({"systemMemoryGiB": False}, "hardware-unverified"),
            ({"availableStorageGiB": float("nan")}, "hardware-unverified"),
            ({"availableStorageGiB": 3.9}, "insufficient-storage"),
        ]:
            with self.subTest(facts=facts):
                self.assertEqual(self.decide(self.windows | facts),
                                 {"status": status, "candidate": None})


if __name__ == "__main__":
    unittest.main()
