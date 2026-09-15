"""Bounded HTTP(S) requests with origin-preserving redirects.

Local/private provider requests bypass environment proxies. Public HTTPS requests
retain normal proxy support. No file/FTP handlers or cross-origin redirects.
"""
from __future__ import annotations

import ipaddress
import urllib.error
import urllib.parse
import urllib.request


MAX_RESPONSE_BYTES = 16 * 1024 * 1024


def origin(url: str) -> tuple[str, str, int]:
    try:
        if not isinstance(url, str) or any(ord(c) <= 32 or ord(c) == 127 for c in url):
            raise ValueError
        parsed = urllib.parse.urlsplit(url)
        if parsed.scheme not in {"http", "https"} or not parsed.hostname or parsed.username is not None or parsed.password is not None or parsed.fragment:
            raise ValueError
        port = parsed.port if parsed.port is not None else (443 if parsed.scheme == "https" else 80)
        if not 1 <= port <= 65535:
            raise ValueError
        return parsed.scheme, parsed.hostname.lower(), port
    except ValueError as error:
        raise urllib.error.URLError("http-endpoint-rejected") from error


class SameOriginRedirect(urllib.request.HTTPRedirectHandler):
    def redirect_request(self, req, fp, code, msg, headers, newurl):
        if origin(req.full_url) != origin(newurl):
            raise urllib.error.URLError("cross-origin-redirect-rejected")
        return super().redirect_request(req, fp, code, msg, headers, newurl)


class BoundedResponse:
    def __init__(self, response):
        self.response = response
        self.remaining = MAX_RESPONSE_BYTES

    def __enter__(self):
        return self

    def __exit__(self, *_args):
        self.close()

    def close(self):
        self.response.close()

    def __getattr__(self, name):
        return getattr(self.response, name)

    def _read(self, method, size):
        limit = self.remaining + 1 if size is None or size < 0 else min(size, self.remaining + 1)
        value = method(limit)
        self.remaining -= len(value)
        if self.remaining < 0:
            self.close()
            raise urllib.error.URLError("http-response-too-large")
        return value

    def read(self, size=-1):
        return self._read(self.response.read, size)

    def readline(self, size=-1):
        return self._read(self.response.readline, size)

    def __iter__(self):
        return self

    def __next__(self):
        value = self.readline()
        if not value:
            raise StopIteration
        return value


def open_http(request, timeout=30):
    url = request.full_url if isinstance(request, urllib.request.Request) else request
    _, host, _ = origin(url)
    try:
        address = ipaddress.ip_address(host)
        private = not address.is_global
    except ValueError:
        private = host == "localhost" or host.endswith(".localhost")
    handlers = [SameOriginRedirect()]
    if private:
        handlers.append(urllib.request.ProxyHandler({}))
    opener = urllib.request.build_opener(*handlers)
    return BoundedResponse(opener.open(request, timeout=timeout))
