#!/usr/bin/env python3
"""Synthetic, no-model tests of opt-in System One boundaries and real loopback IO."""
from copy import deepcopy
from http.server import BaseHTTPRequestHandler, ThreadingHTTPServer
import json
from pathlib import Path
import subprocess
import sys
import threading
import unittest
from unittest.mock import patch
from urllib.parse import urlunsplit

import systemone_advisory as adapter


MODEL = "fixture:9b-q8_0"
DIGEST = "a" * 64
CAPABILITIES = [{"id": "general.chat", "description": "Answer general questions."}]
INVENTORY = {"models": [{"name": MODEL, "digest": DIGEST}]}
RESPONSE = {"model": MODEL, "answers": {"capability": {"type": "choice",
    "choice": "general.chat", "probabilities": {"general.chat": 0.9,
    adapter.UNKNOWN: 0.1}, "confidence": 0.8}}, "usage": {"input_tokens": 20, "output_tokens": 1}}


class AdvisoryTests(unittest.TestCase):
    def run_advisory(self, **overrides):
        values = dict(base_url="http://127.0.0.1:11434", model=MODEL,
                      manifest_sha256=DIGEST, text="private prompt marker",
                      capabilities=CAPABILITIES, execute=True)
        values.update(overrides)
        result = adapter.suggest(**values)
        self.assertIs(result["invocationAllowed"], False)
        serialized = json.dumps(result)
        self.assertNotIn("private prompt marker", serialized)
        self.assertNotIn("127.0.0.1", serialized)
        return result

    def mocked(self, response=None, after=None):
        return patch.object(adapter, "read_bounded", side_effect=[
            json.dumps(INVENTORY).encode(),
            json.dumps(RESPONSE if response is None else response).encode(),
            json.dumps(INVENTORY if after is None else after).encode()])

    def test_disabled_never_probes_or_validates_endpoint(self):
        with patch.object(adapter, "read_bounded") as network:
            self.assertEqual(self.run_advisory(execute=False, base_url="not a URL")["status"], "planned")
            network.assert_not_called()

    def test_valid_suggestion_remains_advisory(self):
        with self.mocked() as network:
            self.assertEqual(self.run_advisory()["capabilityId"], "general.chat")
            request, timeout, bound = network.call_args_list[1].args
            self.assertTrue(request.full_url.endswith("/v1/systemone"))
            payload = json.loads(request.data)
            self.assertEqual(set(payload), {"model", "state", "questions", "keep_alive"})
            self.assertEqual(payload["keep_alive"], 0)
            self.assertEqual(timeout, 15)
            self.assertEqual(bound, adapter.MAX_RESPONSE_BYTES)

    def test_invalid_configuration_never_uses_network(self):
        invalid = [dict(base_url=value) for value in (
            "https://example.com", "http://localhost:11434", "http://192.0.2.1",
            urlunsplit(("http", "synthetic-user:synthetic-pass@127.0.0.1", "", "", "")), "http://127.0.0.1/path",
            "http://127.0.0.1?token=secret", "http://127.0.0.1:bad")]
        invalid += [dict(model=value) for value in ("fixture", "fixture:latest", "fixture:cloud", "x:bad\n")]
        invalid += [dict(timeout_seconds=value) for value in (0, 61, True, 1.5)]
        invalid += [dict(manifest_sha256=value) for value in (None, "a" * 63)]
        invalid += [dict(text=value) for value in (None, " ", "x" * 65536, "\ud800")]
        invalid += [dict(capabilities=value) for value in ([], CAPABILITIES * 2,
            [{"id": adapter.UNKNOWN, "description": "reserved"}], [{"id": "bad", "description": None}])]
        with patch.object(adapter, "read_bounded") as network:
            for values in invalid:
                with self.subTest(values=repr(values)[:90]):
                    self.assertEqual(self.run_advisory(**values)["status"], "unknown")
            network.assert_not_called()

    def test_malformed_answers_fail_closed(self):
        cases = []
        for field, value in (("type", "score"), ("choice", "not.registered"), ("choice", []),
                             ("confidence", True), ("confidence", float("nan")),
                             ("probabilities", {"general.chat": 1}),
                             ("probabilities", {"general.chat": 0.5, adapter.UNKNOWN: 0.5}),
                             ("probabilities", {"general.chat": False, adapter.UNKNOWN: 1}),
                             ("probabilities", {"general.chat": 10**400, adapter.UNKNOWN: 0}),
                             ("probabilities", {"general.chat": 0.1, adapter.UNKNOWN: 0.9})):
            response = deepcopy(RESPONSE)
            response["answers"]["capability"][field] = value
            cases.append(response)
        for response in ({}, {"model": "different", "answers": RESPONSE["answers"]},
                         {"model": MODEL, "answers": []}):
            cases.append(response)
        for response in cases:
            with self.subTest(response=str(response)[:100]), self.mocked(response):
                self.assertEqual(self.run_advisory()["status"], "unknown")

    def test_unknown_choice_is_not_selected(self):
        response = deepcopy(RESPONSE)
        response["answers"]["capability"].update(choice=adapter.UNKNOWN,
            probabilities={"general.chat": 0.1, adapter.UNKNOWN: 0.9})
        with self.mocked(response):
            self.assertIsNone(self.run_advisory()["capabilityId"])

    def test_inventory_drift_discards_answer(self):
        with self.mocked(after={"models": []}):
            self.assertEqual(self.run_advisory()["reason"], "model-pin-mismatch")
        for inventory in ({"models": []}, {"models": INVENTORY["models"] * 2}, {"models": [None]}):
            with patch.object(adapter, "read_bounded", return_value=json.dumps(inventory).encode()) as network:
                self.assertEqual(self.run_advisory()["status"], "unknown")
                self.assertEqual(network.call_count, 1)

    def test_duplicate_nonfinite_invalid_json_rejected(self):
        for raw in (b'{"model":"a","model":"b"}', b'{"x":NaN}', b'[]', b'\xff', b'{'):
            with self.subTest(raw=raw), self.assertRaises(adapter.AdvisoryError):
                adapter._json(raw)

    def test_provider_errors_are_redacted_and_not_retried(self):
        for error in (TimeoutError("private prompt marker"), OSError("secret endpoint"),
                      adapter.HTTPException("private prompt marker"),
                      adapter.ProviderSecurityError("private prompt marker")):
            with patch.object(adapter, "read_bounded", side_effect=error) as network:
                self.assertEqual(self.run_advisory()["reason"], "provider-unavailable-or-invalid")
                self.assertEqual(network.call_count, 1)

    def test_real_transport_bounds_redirects_proxies_and_errors(self):
        outer = self
        class Handler(BaseHTTPRequestHandler):
            mode = "ok"
            calls = []

            def log_message(self, *_args):
                return

            def do_GET(self):
                self.calls.append(self.path)
                self.send_response(200)
                self.end_headers()
                self.wfile.write(json.dumps(INVENTORY).encode())

            def do_POST(self):
                self.calls.append(self.path)
                payload = json.loads(self.rfile.read(int(self.headers["Content-Length"])))
                outer.assertEqual(payload["model"], MODEL)
                if self.mode == "redirect":
                    self.send_response(302)
                    self.send_header("Location", "/redirect-target")
                    self.end_headers()
                    return
                self.send_response(500 if self.mode == "error" else 200)
                if self.mode == "oversized":
                    self.send_header("Content-Length", str(adapter.MAX_RESPONSE_BYTES + 1))
                self.end_headers()
                body = b'private prompt marker' if self.mode == "error" else json.dumps(RESPONSE).encode()
                if self.mode == "chunk-oversized":
                    body = b" " * (adapter.MAX_RESPONSE_BYTES + 1)
                self.wfile.write(body)

        server = ThreadingHTTPServer(("127.0.0.1", 0), Handler)
        thread = threading.Thread(target=server.serve_forever, daemon=True)
        thread.start()
        try:
            origin = f"http://127.0.0.1:{server.server_port}"
            with patch.dict("os.environ", {"http_proxy": "http://127.0.0.1:1", "HTTP_PROXY": "http://127.0.0.1:1", "NO_PROXY": ""}):
                for mode in ("ok", "redirect", "error", "oversized", "chunk-oversized"):
                    Handler.mode = mode
                    Handler.calls.clear()
                    result = self.run_advisory(base_url=origin)
                    self.assertEqual(result["status"], "suggested" if mode == "ok" else "unknown")
                    self.assertNotIn("/redirect-target", Handler.calls)
                    self.assertLessEqual(len(Handler.calls), 3)
        finally:
            server.shutdown()
            server.server_close()
            thread.join(timeout=5)

    def test_cli_defaults_and_fixture_cannot_bypass_systemone(self):
        root = Path(__file__).resolve().parents[1]
        command = [sys.executable, str(root / "scripts/suggest-capability-route.py"),
            "--registry", str(root / "config/capabilities.json"), "--model", MODEL,
            "--provider", "systemone", "--text-stdin", "--json"]
        planned = json.loads(subprocess.run(command, input="private prompt marker", text=True,
            capture_output=True, check=True, timeout=10).stdout)
        self.assertEqual(planned["Status"], "planned")
        blocked = json.loads(subprocess.run(command + ["--execute", "--response-fixture-path", "missing"],
            input="private prompt marker", text=True, capture_output=True, check=True, timeout=10).stdout)
        self.assertEqual(blocked["Status"], "rejected")
        self.assertIs(blocked["InvocationAllowed"], False)
        self.assertIsNone(blocked["Selected"])


if __name__ == "__main__":
    unittest.main()
