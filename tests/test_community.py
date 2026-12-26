import concurrent.futures
import http.client
import json
import os
from pathlib import Path
import sys
from tempfile import TemporaryDirectory
from threading import Thread
import unittest

sys.path.insert(0, str(Path(__file__).resolve().parents[1] / "community"))
from registry import Registry, unpack, validate
from server import CatalogServer


PRESET = dict(schema="screenfit.community/v1", panel="apple-ipad-mini-a17", orientation="landscape",
              width=2266, height=1488, hiDPI=True, margin=0, usage="fit")
SUBMISSION = {"profile": PRESET, "consent": True}


class ReviewTests(unittest.TestCase):
    def setUp(self):
        temp = TemporaryDirectory()
        self.addCleanup(temp.cleanup)
        self.registry = Registry(Path(temp.name) / "queue.sqlite3")

    def publish(self):
        result = self.registry.submit(SUBMISSION)
        self.assertEqual(result["state"], "pending")
        self.assertEqual(self.registry.published(), [])
        pending = self.registry.entries(pending=True)
        self.assertEqual(len(pending), 1)
        self.registry.moderate(pending[0]["id"], approve=True)
        return result["receipt"]

    @unittest.skipUnless(os.environ.get("SCREENFIT_TEST_PRESETS"), "run scripts/test-community.sh for interoperability")
    def test_website_files(self):
        files = Path(os.environ["SCREENFIT_TEST_PRESETS"]).read_bytes().splitlines()
        self.assertTrue(files)
        for data in files:
            profile = unpack(data)
            self.assertEqual(validate(profile), profile)

    def test_profile_bounds_and_strict_input(self):
        validate(PRESET)
        for changes in [dict(panel="not-a-panel"), dict(width=2265), dict(width=True), dict(margin=6),
                        dict(height=1024), dict(orientation="portrait"), dict(alias="do not collect"),
                        dict(hiDPI=1), dict(hiDPI="true"), dict(usage="not-a-usage"), dict(meta={}),
                        dict(margin=0.0), dict(width=20000), dict(schema="screenfit.community/v2"),
                        dict(autoSelect=True), dict(name="private")]:
            with self.subTest(changes=changes), self.assertRaises(ValueError):
                validate(dict(PRESET, **changes))
        for value in (b'{"a":1,"a":2}', b'{"p":{"x":"1","x":"1"}}', b'{"a":"\xff"}', b'x'*5000):
            with self.assertRaises(ValueError):
                unpack(value)
        for bad in ({"profile":PRESET}, dict(SUBMISSION, consent=False), dict(SUBMISSION, private="value")):
            with self.assertRaises(ValueError):
                self.registry.submit(bad)
        self.assertEqual(self.registry.entries(), [])

    def test_review_feedback_withdrawal(self):
        author = self.publish()
        row = self.registry.published()[0]
        self.assertEqual(row["profile"], PRESET)
        self.assertEqual(row["votes"], {})
        self.assertNotIn(author, json.dumps(row))
        duplicate = self.registry.submit(SUBMISSION)
        self.assertEqual(duplicate, {"state": "duplicate", "id": row["id"]})
        for data in (dict(id=999, vote="good", consent=True), dict(id=row["id"], vote="other", consent=True),
                     dict(id=row["id"], vote="good", consent=False)):
            with self.assertRaises(ValueError):
                self.registry.feedback(data)
        def vote(reason):
            reply = self.registry.feedback(dict(id=row["id"], vote=reason, consent=True))
            self.assertNotIn(reason, self.registry.published()[0]["votes"])
            item = self.registry.entries(pending=True)[0]
            self.registry.moderate(item["id"], approve=True)
            return reply["receipt"]
        code = vote("good")
        vote("smallText")
        self.assertEqual(self.registry.published()[0]["votes"], {"good": 1, "smallText": 1})
        self.registry.withdraw({"receipt": code})
        self.assertEqual(self.registry.published()[0]["votes"], {"smallText": 1})
        with self.assertRaises(ValueError):
            self.registry.withdraw({"receipt": code})
        self.registry.withdraw({"receipt": author})
        self.assertEqual(self.registry.entries(), [])

    def test_concurrent_duplicates(self):
        with concurrent.futures.ThreadPoolExecutor(max_workers=6) as pool:
            results = list(pool.map(self.registry.submit, [SUBMISSION] * 12))
        self.assertEqual(sum("receipt" in row for row in results), 1)
        self.assertEqual(len(self.registry.entries()), 1)
        self.assertEqual(self.registry.published(), [])
        self.registry.moderate(self.registry.entries()[0]["id"])
        self.assertEqual(self.registry.entries(), [])

    def test_loopback_http(self):
        server = CatalogServer(0, self.registry)
        worker = Thread(target=server.serve_forever, daemon=True)
        worker.start()
        def request(path, value=None, origin=None):
            connection = http.client.HTTPConnection("127.0.0.1", server.server_port, timeout=4)
            try:
                connection.request("GET" if value is None else "POST", path,
                    None if value is None else json.dumps(value),
                    headers={"Origin": origin or f"http://127.0.0.1:{server.server_port}", "Content-Type":"application/json"})
                response = connection.getresponse()
                return response.status, response.read()
            finally:
                connection.close()
        try:
            self.assertEqual(request("/")[0], 200)
            self.assertIn(b'name="screenfit-api" content="v1"', request("/library/")[1])
            self.assertIn(b'name="screenfit-api" content="v1"', request("/library/index.html")[1])
            self.assertEqual(request("/library/text.json")[0], 404)
            self.assertEqual(request("/../community/server.py")[0], 404)
            self.assertEqual(request("/api/v1/submissions", SUBMISSION)[0], 403)
            server.intake = True
            self.assertEqual(request("/api/v1/submissions", SUBMISSION, "https://example.org")[0], 403)
            self.assertEqual(request("/api/v1/submissions", {"devices": []})[0], 400)
            code, body = request("/api/v1/submissions", SUBMISSION)
            self.assertEqual(code, 200)
            receipt = json.loads(body)["receipt"]
            self.assertEqual(json.loads(request("/api/v1/profiles")[1])["items"], [])
            self.registry.moderate(self.registry.entries(pending=True)[0]["id"], approve=True)
            item = json.loads(request("/api/v1/profiles")[1])["items"][0]
            self.assertEqual(item["profile"], PRESET)
            self.assertEqual(request("/api/v1/feedback", dict(id=item["id"], vote="good", consent=True))[0], 200)
            server.intake = False
            self.assertEqual(request("/api/v1/withdraw", {"receipt": receipt})[0], 200)
            self.assertEqual(self.registry.entries(), [])
        finally:
            server.shutdown()
            worker.join(3)
            server.server_close()


if __name__ == "__main__":
    unittest.main()
