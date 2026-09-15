#!/usr/bin/env python3
import io
import threading
import unittest
import urllib.error
import urllib.request
from http.server import BaseHTTPRequestHandler, ThreadingHTTPServer
from unittest.mock import patch

import http_transport as HTTP


class TransportTests(unittest.TestCase):
    def test_reject_before_network(self):
        for url in ("file:///fixture", "ftp://example.invalid/a", "http://fixture-user@localhost/", "http://localhost:0/", "http://[broken/", "http://localhost/#fragment", "\nhttp://localhost/"):
            with self.subTest(url=url), patch.object(HTTP.urllib.request, "build_opener") as build:
                with self.assertRaises(urllib.error.URLError):
                    HTTP.open_http(url)
                build.assert_not_called()

    def test_total_read_budget_and_cleanup(self):
        for read in (lambda r: r.read(), lambda r: list(r), lambda r: (r.read(4), r.read(4), r.read(4))):
            raw = io.BytesIO(b"abc\ndef\nxyz")
            with patch.object(HTTP, "MAX_RESPONSE_BYTES", 8):
                with self.assertRaises(urllib.error.URLError):
                    with HTTP.BoundedResponse(raw) as response:
                        read(response)
            self.assertTrue(raw.closed)
        with patch.object(HTTP, "MAX_RESPONSE_BYTES", 3):
            with HTTP.BoundedResponse(io.BytesIO(b"abc")) as response:
                self.assertEqual(response.read(), b"abc")
                self.assertEqual(response.read(), b"")

    def test_cross_origin_redirect_rejected_before_forwarding(self):
        request = urllib.request.Request("http://127.0.0.1:11434/api/tags")
        for url in ("http://127.0.0.1:11435/", "https://127.0.0.1:11434/", "file:///fixture", "https://example.invalid/"):
            with patch.object(urllib.request.HTTPRedirectHandler, "redirect_request") as forward:
                with self.assertRaises(urllib.error.URLError):
                    HTTP.SameOriginRedirect().redirect_request(request, None, 302, "Found", {}, url)
                forward.assert_not_called()

    def test_real_loopback_ignores_proxy_and_follows_same_origin(self):
        hits = []

        class Handler(BaseHTTPRequestHandler):
            def do_GET(self):
                hits.append(self.path)
                if self.path == "/redirect":
                    self.send_response(302)
                    self.send_header("Location", "/ok")
                    self.end_headers()
                else:
                    self.send_response(200)
                    self.end_headers()
                    self.wfile.write(b'{"ok":true}')

            def log_message(self, *_args):
                pass

        server = ThreadingHTTPServer(("127.0.0.1", 0), Handler)
        thread = threading.Thread(target=server.serve_forever, daemon=True)
        thread.start()
        try:
            with patch.dict("os.environ", {"http_proxy": "http://127.0.0.1:1", "HTTP_PROXY": "http://127.0.0.1:1", "no_proxy": "", "NO_PROXY": ""}):
                with HTTP.open_http(f"http://127.0.0.1:{server.server_port}/redirect", timeout=2) as response:
                    self.assertEqual(response.read(), b'{"ok":true}')
            self.assertEqual(hits, ["/redirect", "/ok"])
        finally:
            server.shutdown()
            server.server_close()
            thread.join(timeout=5)


if __name__ == "__main__":
    unittest.main()
