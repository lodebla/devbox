import http.server
import json
import os
import pathlib
import socket
import subprocess
import tempfile
import threading
import time
import unittest


BIN = os.environ["OPENBOT_LINK_BIN"]


class OpenBotLink(unittest.TestCase):
    def test_acp_projects_map_to_devbox(self):
        transport = "\n".join(json.dumps(x) for x in [
            {"id": 1, "method": "initialize", "params": {"protocolVersion": 1}},
            {"id": 2, "method": "session/new", "params": {
                "cwd": "/data/OpenBot/Agents/Ada", "mcpServers": [{"name": "local", "url": "http://127.0.0.1:9000"}]}},
            {"id": 3, "method": "session/load", "params": {"sessionId": "kept", "cwd": "/tmp/openbot"}},
            {"id": 4, "method": "session/prompt", "params": {"sessionId": "kept", "prompt": []}},
        ]) + "\n"
        result = subprocess.run([BIN, "map-acp", "devbox"], input=transport, text=True, capture_output=True)
        self.assertEqual(result.returncode, 0, result.stderr)
        initialize, new, load, prompt = map(json.loads, result.stdout.splitlines())
        self.assertEqual(initialize["params"], {"protocolVersion": 1})
        self.assertEqual(new["params"], {"cwd": "/workspace/devbox", "mcpServers": []})
        self.assertEqual(load["params"], {"sessionId": "kept", "cwd": "/workspace/devbox", "mcpServers": []})
        self.assertEqual(prompt["params"], {"sessionId": "kept", "prompt": []})
        combined = subprocess.run([BIN, "map-acp devbox"], input=transport, text=True, capture_output=True)
        self.assertEqual(combined.returncode, 0, combined.stderr)
        self.assertEqual(combined.stdout, result.stdout)
        self.assertNotEqual(subprocess.run([BIN, "map-acp", "../persist"], input=transport, text=True, capture_output=True).returncode, 0)

    def test_local_scripts_proxy_only_allows_delegation(self):
        class Automation(http.server.BaseHTTPRequestHandler):
            def response(self, status, data):
                self.send_response(status)
                self.end_headers()
                self.wfile.write(json.dumps(data).encode())

            def authorized(self):
                if self.headers.get("Authorization") != "Bearer server-only":
                    self.response(401, {"error": "unauthorized"})
                    return False
                return True

            def do_GET(self):
                if not self.authorized():
                    return
                if self.path == "/v1/agents":
                    self.response(200, [{"id": "ada-1", "name": "Ada"}])
                elif self.path == "/v1/agents/ada-1/deliveries/d1":
                    self.response(200, {"id": "d1", "status": "completed", "answer": "Build passed"})
                else:
                    self.response(418, {"error": "the proxy must not forward this route"})

            def do_POST(self):
                if not self.authorized():
                    return
                if self.path == "/v1/agents/ada-1/messages":
                    message = json.loads(self.rfile.read(int(self.headers["Content-Length"])))
                    if message["text"] == "Run the build" and message["clientMessageId"]:
                        self.response(202, {"deliveries": [{"id": "d1"}]})
                        return
                self.response(418, {"error": "unexpected message"})

        with tempfile.TemporaryDirectory() as temp, http.server.HTTPServer(("127.0.0.1", 0), Automation) as upstream:
            worker = threading.Thread(target=upstream.serve_forever, daemon=True)
            worker.start()
            self.addCleanup(upstream.shutdown)
            root = pathlib.Path(temp)
            (root / "url").write_text(f"http://127.0.0.1:{upstream.server_port}\n")
            (root / "token").write_text("server-only\n")
            endpoint = root / "api.sock"
            with subprocess.Popen([BIN, "relay", str(root), str(endpoint)], stderr=subprocess.PIPE) as relay:
                try:
                    deadline = time.monotonic() + 3
                    while not endpoint.exists() and relay.poll() is None and time.monotonic() < deadline:
                        time.sleep(0.01)
                    self.assertIsNone(relay.poll(), relay.stderr.read().decode() if relay.poll() is not None else "")
                    env = {**os.environ, "OPENBOT_LINK_SOCKET": str(endpoint)}

                    def cli(*args):
                        return json.loads(subprocess.check_output([BIN, *args], env=env, text=True))

                    self.assertEqual(cli("list"), [{"id": "ada-1", "name": "Ada"}])
                    self.assertEqual(cli("run", "Ada", "Run the build")["answer"], "Build passed")
                    with socket.socket(socket.AF_UNIX) as client:
                        client.connect(str(endpoint))
                        client.sendall(b"POST /v1/agents/ada-1/settings HTTP/1.1\r\nHost: openbot\r\nConnection: close\r\nContent-Length: 0\r\n\r\n")
                        response = client.makefile("rb").read()
                    self.assertIn(b"HTTP/1.1 403", response)
                finally:
                    if relay.poll() is None:
                        relay.terminate()
                    upstream.shutdown()
                    worker.join()


if __name__ == "__main__":
    unittest.main()
