import gzip
import hashlib
import io
import json
import tempfile
import unittest
from argparse import Namespace
from datetime import datetime
from email.message import Message
from pathlib import Path
from unittest.mock import patch
from urllib.error import HTTPError

from pilot_extract import BASE, Capture, NoRedirect, current_period, release_url


RELEASE_ID = "adjudicacion-42"
RELEASE_URL = f"{BASE}/ocds/release/{RELEASE_ID}"


class Response(io.BytesIO):
    def __init__(self, body):
        super().__init__(body)
        self.status = 200
        self.headers = {"ETag": '"test"'}


class PilotExtractTest(unittest.TestCase):
    def setUp(self):
        directory = tempfile.TemporaryDirectory()
        self.addCleanup(directory.cleanup)
        args = Namespace(year=2026, month=12, limit=1, max_releases=2, history=True)
        self.capture = Capture(Path(directory.name) / "run", args)

    def test_current_period_rolls_over_without_an_allowlist(self):
        self.assertEqual(current_period(datetime(2027, 1, 1)), (2027, 1))
        self.assertEqual(current_period(datetime(2028, 1, 1)), (2028, 1))

    def set_responses(self, responses):
        def request(url):
            response = responses[url]
            return Response(response) if isinstance(response, bytes) else response, 1
        self.capture.request = request

    def test_feed_with_namespace_metadata_and_purchase_limit(self):
        rss_url = f"{BASE}/ocds/rss/2026/12"
        rss = f"""<rss xmlns="urn:rss" xmlns:atom="urn:atom"><channel>
          <atom:link href="{rss_url}"/>
          <item><title>id_compra:42,release_id:{RELEASE_ID}</title>
            <link>{RELEASE_URL.replace("https:", "http:")}</link>
            <guid>guid-1</guid><pubDate>Tue, 15 Dec 2026 20:19:00</pubDate>
            <category>Adjudicación</category>
          </item>
          <item><title>id_compra:43,release_id:adjudicacion-43</title>
            <link>{BASE}/ocds/release/adjudicacion-43</link>
          </item>
        </channel></rss>""".encode()
        package = json.dumps({"releases": [{"id": RELEASE_ID, "ocid": "ocds-example-42"}]}).encode()
        self.set_responses({rss_url: rss, RELEASE_URL: package})
        purchases = self.capture.read_feed(2026, 12, 1)
        self.assertEqual(list(purchases), ["42"])
        for url, release_id, metadata in purchases["42"]:
            self.capture.fetch_release(url, release_id, "42", "feed", **metadata)
        manifest = self.capture.manifest
        self.assertEqual(manifest["feed_items"], 2)
        rss_artifact, release = manifest["artifacts"]
        self.assertEqual(gzip.decompress((self.capture.run / rss_artifact["path"]).read_bytes()), rss)
        self.assertTrue(release["valid"])
        self.assertEqual(release["origin"], "feed")
        self.assertEqual(release["rss_pub_date"], "Tue, 15 Dec 2026 20:19:00")
        self.assertEqual(release["rss_category"], "Adjudicación")
        self.assertEqual(release["rss_guid"], "guid-1")
        self.assertEqual(release["sha256"], hashlib.sha256(package).hexdigest())

    def test_history_reuses_rss_release_and_downloads_other_release(self):
        older_id = "llamado-42"
        older_url = f"{BASE}/ocds/release/{older_id}"
        record_url = f"{BASE}/ocds/record/42"
        self.set_responses({
            RELEASE_URL: json.dumps({"releases": [{"id": RELEASE_ID, "ocid": "ocds-example-42"}]}).encode(),
            older_url: json.dumps({"releases": [{"id": older_id, "ocid": "ocds-example-42"}]}).encode(),
            record_url: json.dumps({"records": [{
                "ocid": "ocds-example-42", "releases": [
                    {"url": RELEASE_URL, "tag": ["award"]},
                    {"url": older_url, "tag": ["tender"]},
                ],
            }]}).encode(),
        })
        self.capture.fetch_release(RELEASE_URL, RELEASE_ID, "42", "feed")
        self.capture.fetch_record("42")
        feed, record, older = self.capture.manifest["artifacts"]
        self.assertEqual([entry["kind"] for entry in (feed, record, older)], ["release", "record", "release"])
        self.assertEqual(older["origin"], "history")
        self.assertEqual(older["history_tag"], ["tender"])

    def test_keeps_source_body_for_malformed_package_and_http_error(self):
        malformed = b'{"releases":['
        self.set_responses({RELEASE_URL: malformed})
        self.capture.fetch_release(RELEASE_URL, RELEASE_ID, "42", "feed")
        record_url = f"{BASE}/ocds/record/42"
        http_body = b"temporarily unavailable"
        self.set_responses({
            record_url: HTTPError(record_url, 503, "Unavailable", Message(), io.BytesIO(http_body)),
        })
        self.capture.fetch_record("42")
        artifacts = self.capture.manifest["artifacts"]
        self.assertEqual([artifact["status_code"] for artifact in artifacts], [200, 503])
        self.assertEqual(len(self.capture.manifest["errors"]), 2)
        for artifact, expected in zip(artifacts, (malformed, http_body)):
            self.assertFalse(artifact["valid"])
            self.assertEqual(gzip.decompress((self.capture.run / artifact["path"]).read_bytes()), expected)

    def test_refuses_foreign_links_and_redirects(self):
        for value in (
            "http://example.org/ocds/release/adjudicacion-42",
            f"{RELEASE_URL}?different=1",
            f"{BASE}/ocds/record/42",
        ):
            with self.subTest(value=value), self.assertRaises(ValueError):
                release_url(value)
        self.assertIsNone(NoRedirect().redirect_request(None, None, 302, "", {}, RELEASE_URL))

    def test_uses_retry_after_for_throttling(self):
        headers = Message()
        headers["Retry-After"] = "3"
        responses = [HTTPError(RELEASE_URL, 429, "Throttled", headers, io.BytesIO()), Response(b"test")]
        with patch.object(self.capture.opener, "open", side_effect=responses), patch("pilot_extract.time.sleep") as sleep:
            response, attempts = self.capture.request(RELEASE_URL)
        self.assertEqual(attempts, 2)
        self.assertEqual(response.read(), b"test")
        sleep.assert_called_once_with(3)


if __name__ == "__main__":
    unittest.main()
