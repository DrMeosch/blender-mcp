#!/usr/bin/env python3
"""Stand-in for the blender-mcp add-on, for the image smoke test: usage stub-addon.py <host> <port>.

Speaks the add-on's wire protocol (one NUL-terminated JSON request per connection, one NUL-terminated JSON reply)
and answers "execute" requests by running the code with exec() and returning its `result` variable, which must
be a dict, as the add-on requires. `bpy` is a stand-in that only knows its version. Test double only: it runs whatever it is sent.
"""
import json
import socketserver
import sys
import types

sys.modules["bpy"] = types.SimpleNamespace(app=types.SimpleNamespace(version_string="5.1.2"))


class Handler(socketserver.BaseRequestHandler):
    def handle(self):
        data = b""
        while not data.endswith(b"\0"):
            chunk = self.request.recv(65536)
            if not chunk:
                return
            data += chunk
        request = json.loads(data[:-1])
        if request.get("type") != "execute":
            reply = {"status": "error", "message": "unsupported request " + repr(request.get("type"))}
        else:
            scope = {}
            try:
                exec(request["code"], scope)
                result = scope.get("result")
                if not isinstance(result, dict):
                    raise TypeError("The `result` variable must be a dict, not " + type(result).__name__)
                reply = {"status": "ok", "result": result}
            except Exception as ex:
                reply = {"status": "error", "message": repr(ex)}
        self.request.sendall(json.dumps(reply).encode() + b"\0")


class Server(socketserver.ThreadingTCPServer):
    allow_reuse_address = True


with Server((sys.argv[1], int(sys.argv[2])), Handler) as server:
    server.serve_forever()
