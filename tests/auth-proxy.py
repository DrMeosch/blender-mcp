#!/usr/bin/env python3
"""Stand-in for the token-checking proxy, for the image test: usage auth-proxy.py <port> <upstream host:port> <token-file>.

Listens on 127.0.0.1 and forwards a POST to the MCP server only with "Authorization: Bearer <token>"; anything else gets
401. Test double only: it lets the test run smoke-test.sh the way it runs against a deployed service.
"""
import http.client
import http.server
import sys

port, upstream, token_file = sys.argv[1:]
with open(token_file) as f:
    expected = "Bearer " + f.readline().strip()


class Handler(http.server.BaseHTTPRequestHandler):
    def do_POST(self):
        body = self.rfile.read(int(self.headers["Content-Length"]))
        if self.headers["Authorization"] != expected:
            self.send_error(401)
            return
        connection = http.client.HTTPConnection(upstream, timeout=240)
        headers = {name: self.headers[name] for name in ("Accept", "Content-Type")}
        connection.request("POST", self.path, body, headers)
        response = connection.getresponse()
        data = response.read()
        self.send_response(response.status)
        self.send_header("Content-Type", response.headers["Content-Type"])
        self.send_header("Content-Length", str(len(data)))
        self.end_headers()
        self.wfile.write(data)
        connection.close()


http.server.ThreadingHTTPServer(("127.0.0.1", int(port)), Handler).serve_forever()
