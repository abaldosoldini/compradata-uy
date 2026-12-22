"""Capture ARCE monthly RSS, release packages and optional history for a pilot."""

import argparse
import gzip
import hashlib
import json
import re
import sys
import time
import xml.etree.ElementTree as ET
from datetime import datetime, timezone
from http.client import HTTPException
from pathlib import Path
from urllib.error import HTTPError, URLError
from urllib.parse import urlsplit
from urllib.request import HTTPRedirectHandler, Request, build_opener
from uuid import uuid4
from zoneinfo import ZoneInfo


HOST = "www.comprasestatales.gub.uy"
BASE = f"https://{HOST}"
TITLE = re.compile(r"id_compra:\s*([0-9]+)\s*,\s*release_id:\s*([A-Za-z0-9_-]+)")
RELEASE_PATH = re.compile(r"/ocds/release/([A-Za-z0-9_-]+)")
MAX_BODY = 32 * 1024 * 1024


class NoRedirect(HTTPRedirectHandler):
    def redirect_request(self, req, fp, code, msg, headers, newurl):
        return None


def utc_now():
    return datetime.now(timezone.utc).isoformat()


def current_period(now=None):
    local = now if now is not None else datetime.now(ZoneInfo('America/Montevideo'))
    return local.year, local.month


def release_url(link):
    parsed = urlsplit(link.strip())
    match = RELEASE_PATH.fullmatch(parsed.path)
    if (
        parsed.scheme not in ("http", "https")
        or parsed.netloc.lower() != HOST
        or not match
        or parsed.query
        or parsed.fragment
    ):
        raise ValueError("Enlace de release fuera del origen o formato esperado")
    return BASE + parsed.path, match[1]


class Capture:
    def __init__(self, run, args):
        self.run = run
        self.raw = run / "raw"
        self.raw.mkdir(parents=True, exist_ok=False)
        self.opener = build_opener(NoRedirect())
        self.max_releases = args.max_releases
        self.releases = {}
        self.manifest = {
            "schema_version": 1,
            "run_id": run.name,
            "year": args.year,
            "month": args.month,
            "started_at": utc_now(),
            "finished_at": None,
            "status": "running",
            "limit": args.limit,
            "max_releases": args.max_releases,
            "history": args.history,
            "artifacts": [],
            "errors": [],
        }
        self.write_manifest()

    def write_manifest(self):
        candidate = self.run / ".manifest.tmp"
        candidate.write_text(
            json.dumps(self.manifest, ensure_ascii=False, indent=2) + "\n",
            encoding="utf-8",
        )
        candidate.replace(self.run / "manifest.json")

    def error(self, kind, url, error, **details):
        self.manifest["errors"].append({
            "kind": kind, "url": url, "at": utc_now(),
            "error_type": type(error).__name__, "message": str(error), **details,
        })

    def request(self, url):
        request = Request(url, headers={
            "User-Agent": "CompraData-UY-pilot/1.0",
            "Accept-Encoding": "identity",
        })
        for attempt in range(1, 4):
            try:
                return self.opener.open(request, timeout=20), attempt
            except HTTPError as exc:
                if attempt == 3 or exc.code not in {429, 500, 502, 503, 504}:
                    return exc, attempt
                delay = exc.headers.get("Retry-After", "")
                exc.close()
                time.sleep(min(int(delay), 30) if delay.isascii() and delay.isdigit() else 2**attempt)
            except (URLError, TimeoutError):
                if attempt == 3:
                    raise
                time.sleep(2**attempt)

    def get(self, kind, url, **details):
        try:
            response, attempts = self.request(url)
            with response:
                status, headers = response.status, response.headers
                data = response.read(MAX_BODY + 1)
            if len(data) > MAX_BODY:
                raise ValueError(f"Respuesta superior a {MAX_BODY} bytes")
            path = self.raw / f"{len(self.manifest['artifacts']) + 1:05d}-{kind}.gz"
            with gzip.GzipFile(path, mode="xb", mtime=0) as target:
                target.write(data)
            artifact = {
                "kind": kind, "url": url, "path": path.relative_to(self.run).as_posix(),
                "fetched_at": utc_now(), "status_code": status, "attempts": attempts,
                "content_type": headers.get("Content-Type"),
                "etag": headers.get("ETag"), "last_modified": headers.get("Last-Modified"),
                "size_bytes": len(data), "gzip_size_bytes": path.stat().st_size,
                "sha256": hashlib.sha256(data).hexdigest(), "valid": False, **details,
            }
            self.manifest["artifacts"].append(artifact)
            if status != 200:
                raise ValueError(f"HTTP {status}")
            return data, artifact
        except (OSError, HTTPException, ValueError) as exc:
            self.error(kind, url, exc, **details)
            return None, None

    def json_package(self, kind, url, key, **details):
        data, artifact = self.get(kind, url, **details)
        if artifact is None:
            return None, None
        try:
            document = json.loads(data)
            values = document.get(key) if isinstance(document, dict) else None
            if not isinstance(values, list) or not values or not all(isinstance(v, dict) for v in values):
                raise ValueError(f"Paquete JSON sin lista válida de {key}")
        except (ValueError, UnicodeError) as exc:
            self.error(kind, url, exc, **details)
            return None, None
        return values, artifact

    def fetch_release(self, url, release_id, procedure_id, origin, **details):
        previous = self.releases.get(release_id)
        if previous is not None:
            if previous != procedure_id:
                self.error("release", url, ValueError("Release asociado a dos compras"),
                           release_id=release_id, procedure_id=procedure_id)
            return
        if len(self.releases) >= self.max_releases:
            self.manifest["release_limit_reached"] = True
            self.error("release_limit", url, ValueError("Límite de releases alcanzado"),
                       release_id=release_id, procedure_id=procedure_id)
            return
        self.releases[release_id] = procedure_id
        context = {"release_id": release_id, "procedure_id": procedure_id, "origin": origin, **details}
        values, artifact = self.json_package("release", url, "releases", **context)
        if artifact is None:
            return
        if len(values) != 1 or values[0].get("id") != release_id or not values[0].get("ocid"):
            self.error("release", url, ValueError("El paquete no identifica el release esperado"), **context)
            return
        artifact["valid"] = True

    def read_feed(self, year, month, limit):
        url = f"{BASE}/ocds/rss/{year}/{month:02d}"
        data, artifact = self.get("rss", url)
        if artifact is None:
            return {}
        try:
            root = ET.fromstring(data)
            namespace, _, tag = root.tag.rpartition("}")
            if namespace:
                namespace += "}"
            channel = root.find(namespace + "channel") if tag == "rss" else None
            if channel is None:
                raise ValueError("Documento sin canal RSS")
        except (ET.ParseError, ValueError) as exc:
            self.error("rss", url, exc)
            return {}
        artifact["valid"] = True
        purchases = {}
        available = set()
        items = channel.findall(namespace + "item")
        self.manifest["feed_items"] = len(items)
        if not items:
            self.error("rss", url, ValueError("Ventana vacía pendiente de verificar"))
        for item in items:
            title = item.findtext(namespace + "title", "").strip()
            try:
                match = TITLE.fullmatch(title)
                if not match:
                    raise ValueError("Título RSS sin identificadores reconocibles")
                procedure_id, release_id = match.groups()
                link, linked_id = release_url(item.findtext(namespace + "link", ""))
                if linked_id != release_id:
                    raise ValueError("El identificador del release difiere del enlace RSS")
            except ValueError as exc:
                self.error("rss_item", url, exc, title=title)
                continue
            available.add(procedure_id)
            if procedure_id not in purchases and len(purchases) >= limit:
                continue
            purchases.setdefault(procedure_id, []).append((link, release_id, {
                "rss_guid": item.findtext(namespace + "guid"),
                "rss_pub_date": item.findtext(namespace + "pubDate"),
                "rss_category": item.findtext(namespace + "category"),
            }))
        self.manifest["selected_procedures"] = list(purchases)
        self.manifest["available_procedures"] = len(available)
        self.manifest["sample_limited"] = len(purchases) < len(available)
        return purchases

    def fetch_record(self, procedure_id):
        url = f"{BASE}/ocds/record/{procedure_id}"
        records, artifact = self.json_package("record", url, "records", procedure_id=procedure_id)
        if artifact is None:
            return
        if len(records) != 1 or not records[0].get("ocid") or not isinstance(records[0].get("releases"), list):
            self.error("record", url, ValueError("Paquete sin índice válido de releases"), procedure_id=procedure_id)
            return
        artifact["valid"] = True
        for reference in records[0]["releases"]:
            try:
                if not isinstance(reference, dict) or not isinstance(reference.get("url"), str):
                    raise ValueError("Referencia del historial sin enlace")
                link, release_id = release_url(reference["url"])
            except ValueError as exc:
                self.error("record_reference", url, exc, procedure_id=procedure_id)
                continue
            self.fetch_release(link, release_id, procedure_id, "history",
                               history_date=reference.get("date"), history_tag=reference.get("tag"))


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--year", type=int)
    parser.add_argument("--month", type=int, choices=range(1, 13))
    parser.add_argument("--out", type=Path, required=True, help="Directorio donde crear una corrida")
    parser.add_argument("--limit", type=int, default=10, help="Máximo de compras según orden del RSS")
    parser.add_argument("--max-releases", type=int, default=100, help="Máximo de descargas de releases")
    parser.add_argument("--history", action="store_true", help="Consultar record e historial por compra")
    args = parser.parse_args()
    if (args.year is None) != (args.month is None):
        parser.error("Indicá año y mes juntos, u omití ambos para usar el período de Montevideo")
    if args.year is None:
        args.year, args.month = current_period()
    if not 1 <= args.year <= 9999 or args.limit < 1 or args.max_releases < 1:
        parser.error("Año y límites fuera del rango admitido")
    run_id = datetime.now(timezone.utc).strftime("%Y%m%dT%H%M%SZ") + "-" + uuid4().hex[:8]
    capture = Capture(args.out / run_id, args)
    interrupted = True
    try:
        purchases = capture.read_feed(args.year, args.month, args.limit)
        for procedure_id, releases in purchases.items():
            for url, release_id, details in releases:
                capture.fetch_release(url, release_id, procedure_id, "feed", **details)
        if args.history:
            for procedure_id in purchases:
                capture.fetch_record(procedure_id)
        interrupted = False
    finally:
        manifest = capture.manifest
        status = "interrupted" if interrupted else "completed"
        if not interrupted and (manifest["errors"] or manifest.get("release_limit_reached")):
            status = "partial"
        manifest.update({"finished_at": utc_now(), "status": status})
        capture.write_manifest()
        print(capture.run / "manifest.json")
    return 1 if capture.manifest["status"] == "partial" else 0


if __name__ == "__main__":
    sys.exit(main())
