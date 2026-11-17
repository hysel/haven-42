#!/usr/bin/env python3
"""Bounded, candidate-only search of the public Ollama model catalog."""

from __future__ import annotations

from html.parser import HTMLParser
from concurrent.futures import ThreadPoolExecutor, wait
from pathlib import Path
import re
import json
import os
import tempfile
import threading
import time
import ssl
import sys
import urllib.error
import urllib.parse
import urllib.request


CATALOG_ORIGIN = "https://ollama.com"
MAX_CATALOG_BYTES = 2 * 1024 * 1024
MAX_QUERY_CHARACTERS = 64
MAX_RESULTS = 200
MAX_FAMILIES = 256
MAX_TAG_REQUESTS = 16
SEARCH_DEADLINE_SECONDS = 15
MODEL_NAME = re.compile(r"^[A-Za-z0-9][A-Za-z0-9._/:+-]{0,255}$")
QUERY = re.compile(r"^[A-Za-z0-9][A-Za-z0-9 ._/:+-]{0,63}$")
MACOS_SYSTEM_CA_BUNDLES = (Path("/etc/ssl/cert.pem"),)


class ModelCatalogSearchError(ValueError):
    """A fail-closed public catalog search error."""


def load_bundled_model_sizes(path: Path) -> dict[str, int]:
    """Offline approximate catalog sizes, never hardware-fit or install authority."""
    try:
        data = json.loads(path.read_text(encoding="utf-8"))
        if data.get("schemaVersion") != 1 or data.get("source") != CATALOG_ORIGIN:
            return {}
        return {name: size for name, size in data["sizes"].items()
                if MODEL_NAME.fullmatch(name) and type(size) is int and 0 < size <= 16 * 1024 ** 4}
    except (OSError, ValueError, TypeError, KeyError, AttributeError):
        return {}


class CatalogResults(list):
    """Catalog matches with an explicit notice when tag expansion was partial."""

    def __init__(self, values: list[str], incomplete: bool = False, sizes: dict[str, int] | None = None):
        super().__init__(values)
        self.incomplete = incomplete
        self.sizes = {name: size for name, size in (sizes or {}).items() if name in values}


class ModelSizeCache:
    """Disposable public metadata only; never an install authorization or inventory."""

    TTL = 7 * 24 * 60 * 60
    LIMIT = 1024
    MAX_BYTES = 512 * 1024

    def __init__(self, root: Path | None = None, persistence_allowed=None):
        self.root = root
        self.persistence_allowed = persistence_allowed or (lambda: True)
        self.lock = threading.RLock()
        self.records = {}
        if root is not None:
            try:
                path = self._path()
                if path.stat().st_size > self.MAX_BYTES:
                    return
                with path.open("rb") as stream:
                    raw = stream.read(self.MAX_BYTES + 1)
                if len(raw) > self.MAX_BYTES:
                    return
                data = json.loads(raw)
                if set(data) != {"schemaVersion", "models"} or data["schemaVersion"] != 1:
                    return
                if not isinstance(data["models"], dict) or len(data["models"]) > self.LIMIT:
                    return
                for name, record in data["models"].items():
                    if self._valid(name, record):
                        self.records[name] = record
            except (OSError, ValueError, TypeError):
                pass  # Corrupt/unwritable cache must not block the app.

    def _path(self):
        path = self.root / "model-size-cache.json"
        if any(p.is_symlink() or getattr(p, "is_junction", lambda: False)() for p in (self.root, path)):
            raise ValueError("unsafe-model-size-cache-path")
        return path

    @staticmethod
    def _valid(name, record):
        return (isinstance(name, str) and bool(MODEL_NAME.fullmatch(name))
                and isinstance(record, dict) and set(record) == {"bytes", "checkedAt"}
                and (record["bytes"] is None or type(record["bytes"]) is int and 0 < record["bytes"] <= 16 * 1024 ** 4)
                and type(record["checkedAt"]) is int and 0 <= record["checkedAt"] <= time.time() + 60)

    def get(self, name):
        with self.lock:
            record = self.records.get(name)
            return record["bytes"] if record and time.time() - record["checkedAt"] < self.TTL else None

    def update(self, sizes):
        with self.lock:
            now = int(time.time())
            for name, size in sizes.items():
                if size is None and name in self.records:
                    continue  # Missing metadata must not renew an older size's TTL.
                record = {"bytes": size, "checkedAt": now}
                if self._valid(name, record):
                    self.records[name] = record
            self.records = dict(sorted(self.records.items(), key=lambda item: item[1]["checkedAt"], reverse=True)[:self.LIMIT])
            if self.root is None:
                return False
            temporary = None
            try:
                if not self.persistence_allowed():
                    return False
                path = self._path()
                self.root.mkdir(parents=True, exist_ok=True)
                with tempfile.NamedTemporaryFile(mode="w", encoding="utf-8", dir=self.root, prefix=".model-size-", suffix=".tmp", delete=False) as stream:
                    temporary = Path(stream.name)
                    json.dump({"schemaVersion": 1, "models": self.records}, stream, ensure_ascii=True)
                self._path()  # Reject a link substitution before replacement.
                os.replace(temporary, path)
                return True
            except (OSError, ValueError):
                return False
            finally:
                if temporary is not None:
                    try:
                        temporary.unlink(missing_ok=True)
                    except OSError:
                        pass


def lookup_ollama_model_size(name: str) -> int | None:
    """Read an exact tag's catalog row; never fetch model blobs or follow redirects."""
    if not isinstance(name, str) or not MODEL_NAME.fullmatch(name):
        raise ModelCatalogSearchError("invalid-model-name")
    family = name.rsplit(":", 1)[0] if ":" in name.rsplit("/", 1)[-1] else name
    target = name if family != name else name + ":latest"
    path = f"/{family}/tags" if "/" in family else f"/library/{family}/tags"
    variants = parse_ollama_search_html(_fetch_catalog_html(path, 5), None)
    return variants.sizes.get(target)


class _NoRedirect(urllib.request.HTTPRedirectHandler):
    def redirect_request(self, request, file_pointer, code, message, headers, new_url):
        del request, file_pointer, code, message, headers, new_url
        return None


class _LibraryLinkParser(HTMLParser):
    def __init__(self) -> None:
        super().__init__(convert_charrefs=True)
        self.models: list[str] = []
        self.sizes: dict[str, int] = {}
        self._size_model: str | None = None
        self._size_text: list[str] = []

    def handle_starttag(self, tag: str, attributes: list[tuple[str, str | None]]) -> None:
        if tag.lower() != "a":
            return
        self._size_model = None
        self._size_text = []
        href = next((value for name, value in attributes if name.lower() == "href"), None)
        if not href:
            return
        url = urllib.parse.urlsplit(href)
        if url.netloc and (url.scheme != "https" or url.netloc != "ollama.com"):
            return
        path = urllib.parse.unquote(url.path).strip("/")
        if path.startswith("library/"):
            candidate = path.removeprefix("library/")
        else:
            # Community model cards use /publisher/model rather than /library/model.
            # Require a model-card marker (or a tag link), not arbitrary site navigation.
            parts = path.split("/")
            classes = next((value or "" for name, value in attributes if name == "class"), "").split()
            if (
                len(parts) != 2
                or parts[0] in {"docs", "blog", "settings", "account", "api", "signin", "search"}
                or not ("group" in classes and "w-full" in classes or ":" in parts[1])
            ):
                return
            candidate = path
        if (
            not candidate
            or candidate.endswith(":cloud")
            or not MODEL_NAME.fullmatch(candidate)
        ):
            return
        self._size_model = candidate
        if candidate not in self.models:
            self.models.append(candidate)

    def handle_data(self, data: str) -> None:
        if self._size_model and sum(map(len, self._size_text)) < 8192:
            self._size_text.append(data[:8192])

    def handle_endtag(self, tag: str) -> None:
        if tag.lower() != "a" or not self._size_model:
            return
        # Only size text inside this exact model's link is attributable to it.
        # Never take a sibling/next row's size or infer bytes from parameter count.
        matches = re.findall(r"(?<![\w.-])([0-9]{1,4}(?:\.[0-9]{1,3})?)\s*(KB|MB|GB|TB)\b", " ".join(self._size_text))
        if len(matches) == 1:
            amount, unit = matches[0]
            size = round(float(amount) * 1000 ** ({"KB": 1, "MB": 2, "GB": 3, "TB": 4}[unit]))
            if 0 < size <= 16 * 1024 ** 4:
                self.sizes[self._size_model] = size
        self._size_model = None
        self._size_text = []


def validate_query(value: object) -> str:
    if not isinstance(value, str):
        raise ModelCatalogSearchError("invalid-model-search-query")
    query = " ".join(value.split())
    if (
        not query
        or len(query) > MAX_QUERY_CHARACTERS
        or len(query.encode("utf-8")) > 256
        or not QUERY.fullmatch(query)
    ):
        raise ModelCatalogSearchError("invalid-model-search-query")
    return query


def parse_ollama_search_html(content: str, limit: int | None = 20) -> list[str]:
    parser = _LibraryLinkParser()
    try:
        parser.feed(content)
        parser.close()
    except (UnicodeError, ValueError) as error:
        raise ModelCatalogSearchError("invalid-model-catalog-response") from error
    return CatalogResults(parser.models if limit is None else parser.models[:limit], sizes=parser.sizes)


def _catalog_ssl_context() -> ssl.SSLContext:
    """Use interpreter trust, or the fixed macOS system bundle when it is empty."""
    context = ssl.create_default_context()
    if context.get_ca_certs() or sys.platform != "darwin":
        return context
    for candidate in MACOS_SYSTEM_CA_BUNDLES:
        try:
            resolved = candidate.resolve(strict=True)
        except OSError:
            continue
        if resolved.is_file() and resolved.stat().st_size > 0:
            return ssl.create_default_context(cafile=str(resolved))
    raise ModelCatalogSearchError("model-catalog-system-trust-unavailable")


def _fetch_catalog_html(path: str, timeout_seconds: int, query: str | None = None) -> str:
    if not path.startswith("/") or ".." in path or not re.fullmatch(r"/[A-Za-z0-9._/:+-]+", path):
        raise ModelCatalogSearchError("invalid-model-catalog-path")
    url = CATALOG_ORIGIN + path
    if query is not None:
        url += "?" + urllib.parse.urlencode({"q": query})
    request = urllib.request.Request(
        url,
        headers={
            "Accept": "text/html",
            "User-Agent": "Haven-42-model-catalog-search/1",
        },
        method="GET",
    )
    # Search consent covers the fixed catalog origin, not an inherited proxy.
    try:
        opener = urllib.request.build_opener(
            urllib.request.ProxyHandler({}),
            urllib.request.HTTPSHandler(context=_catalog_ssl_context()),
            _NoRedirect(),
        )
        with opener.open(request, timeout=timeout_seconds) as response:
            final = urllib.parse.urlsplit(response.geturl())
            if (
                final.scheme != "https"
                or final.netloc != "ollama.com"
                or final.path != path
                or response.status != 200
            ):
                raise ModelCatalogSearchError("invalid-model-catalog-response")
            content_type = response.headers.get_content_type()
            declared = response.headers.get("Content-Length")
            if content_type != "text/html" or (
                declared is not None and int(declared) > MAX_CATALOG_BYTES
            ):
                raise ModelCatalogSearchError("invalid-model-catalog-response")
            data = response.read(MAX_CATALOG_BYTES + 1)
            if len(data) > MAX_CATALOG_BYTES:
                raise ModelCatalogSearchError("model-catalog-response-too-large")
    except (OSError, urllib.error.HTTPError, ValueError) as error:
        if isinstance(error, ModelCatalogSearchError):
            raise
        raise ModelCatalogSearchError("model-catalog-search-failed") from error
    return data.decode("utf-8", errors="strict")


def search_ollama_catalog(query: str, timeout_seconds: int = 10) -> list[str]:
    """Return matching families and their bounded official Ollama tag variants."""
    query = validate_query(query)
    if timeout_seconds < 1 or timeout_seconds > 15:
        raise ModelCatalogSearchError("invalid-model-search-timeout")
    normalized_query = query.casefold()
    deadline = time.monotonic() + SEARCH_DEADLINE_SECONDS

    # A tag-like query must be admitted by the official family tag page. The
    # general search page may echo an unknown tag in navigation markup, which
    # is not evidence that Ollama can actually pull it.
    requested_leaf = normalized_query.rsplit("/", 1)[-1]
    if ":" in requested_leaf:
        family = query.rsplit(":", 1)[0]
        encoded = urllib.parse.quote(family, safe="._+-/")
        tag_path = f"/{encoded}/tags" if "/" in family else f"/library/{encoded}/tags"
        variants = parse_ollama_search_html(
            _fetch_catalog_html(tag_path, timeout_seconds), None,
        )
        return CatalogResults([model for model in variants if model.casefold() == normalized_query][:1], sizes=variants.sizes)

    # Format terms describe tags, not family names. Search families first and
    # inspect their tags before applying the output bound or the format filter.
    terms = normalized_query.split()
    formats = {
        term for term in terms
        if term in {"mlx", "nvfp4", "mxfp8", "bf16", "fp16", "f16", "fp32", "f32"}
        or re.fullmatch(r"q[2-8](?:_[a-z0-9]+)+|[0-9]+(?:\.[0-9]+)?[bm]", term)
    }
    family_query = " ".join(term for term in terms if term not in formats)
    models = parse_ollama_search_html(
        _fetch_catalog_html("/search", timeout_seconds, family_query)
        if family_query else _fetch_catalog_html("/library", timeout_seconds), None,
    )
    families = [
        model for model in models
        if ":" not in model.rsplit("/", 1)[-1]
    ][:MAX_FAMILIES]
    expanded: list[str] = []
    exact_family = next(
        (family for family in families if family.casefold() == family_query),
        None,
    )
    selected_families = [exact_family] if exact_family else families[:MAX_TAG_REQUESTS]
    sizes = dict(models.sizes)
    def family_variants(family: str) -> tuple[list[str], bool, dict[str, int]]:
        remaining = deadline - time.monotonic()
        if remaining <= 0:
            return [family], True, {}
        encoded = urllib.parse.quote(family, safe="._+-/")
        tag_path = f"/{encoded}/tags" if "/" in family else f"/library/{encoded}/tags"
        try:
            variants = parse_ollama_search_html(
                _fetch_catalog_html(tag_path, min(timeout_seconds, remaining)), None,
            )
        except ModelCatalogSearchError:
            # The search page already established this family's existence.
            # A failed tag request must not erase every other search result.
            return [family], True, {}
        family_sizes = dict(variants.sizes)
        if family + ":latest" in family_sizes:
            family_sizes[family] = family_sizes[family + ":latest"]
        return [family, *(model for model in variants if model.startswith(family + ":"))], False, family_sizes

    # Keep requests bounded and preserve catalog order regardless of completion order.
    incomplete = not exact_family and len(selected_families) < len(families)
    pool = ThreadPoolExecutor(max_workers=4)
    pending = [pool.submit(family_variants, family) for family in selected_families]
    try:
        done, _ = wait(pending, timeout=max(0, deadline - time.monotonic()))
        for family, future in zip(selected_families, pending):
            if future in done:
                variants, failed, variant_sizes = future.result()
            else:
                variants, failed, variant_sizes = [family], True, {}
            incomplete = incomplete or failed
            sizes.update(variant_sizes)
            expanded.extend(model for model in variants if model not in expanded)
    finally:
        # Queued requests must not continue after the overall budget expires.
        pool.shutdown(wait=False, cancel_futures=True)
    expanded.extend(
        model for model in models if model not in expanded
        and (not exact_family or model.startswith(exact_family + ":"))
    )
    if formats:
        expanded = [model for model in expanded if all(term in model.casefold() for term in formats)]
    return CatalogResults(expanded[:MAX_RESULTS], incomplete, sizes)
