from http.client import HTTPConnection
from http.server import HTTPServer
import json
from threading import Thread
import unittest
from unittest.mock import Mock

from routing.preview import Handler, ORIGIN


class BoundaryTest(unittest.TestCase):
    def setUp(self):
        server = HTTPServer(("127.0.0.1", 0), Handler)
        self.server = server
        server.router = Mock()
        thread = Thread(target=server.serve_forever, args=(0.02,), daemon=True)
        thread.start()
        self.addCleanup(server.server_close)
        self.addCleanup(thread.join)
        self.addCleanup(server.shutdown)

    def request(self, payload, origin=ORIGIN, path="/intent", method="POST"):
        client = HTTPConnection("127.0.0.1", self.server.server_port, timeout=2)
        self.addCleanup(client.close)
        headers = {"Origin": origin, "X-Frigo-Install": "preview", "Content-Type": "application/json"}
        client.request(method, path, json.dumps(payload, ensure_ascii=False).encode(), headers)
        response = client.getresponse()
        return response.status, response.read(), response.headers

    def test_exact_input_only(self):
        for text in ("A recipe for dinner", "وصفة للعشا"):
            for extra in ("history", "image", "system", "inventory", "install"):
                self.assertEqual(self.request({"question": text, extra: []})[0], 400)
            self.assertEqual(self.request({"question": text}, origin="https://example.com")[0], 403)
            self.assertEqual(self.request({"question": text}, path="/intent?input")[0], 403)
        self.server.router.route.assert_not_called()

    def test_non_cacheable_route_and_failure(self):
        self.assertEqual(self.request({}, method="OPTIONS")[0], 204)
        self.server.router.route.return_value = {"recipe", "pantry"}
        for text in ("Dinner from my kitchen", "عشا من مطبخي"):
            status, body, headers = self.request({"question": text})
            self.assertEqual(status, 200)
            self.assertEqual(headers["Cache-Control"], "no-store")
            self.assertEqual(headers["Access-Control-Allow-Origin"], ORIGIN)
            self.assertEqual(json.loads(body), {"intents": ["pantry", "recipe"]})
            self.server.router.route.assert_called_with(text)
        self.server.router.route.side_effect = RuntimeError("private")
        self.assertEqual(self.request({"question": "hello"})[:2], (503, b""))
