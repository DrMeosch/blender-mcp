#!/usr/bin/env python3
"""A tool answer of several MB must arrive whole: usage large-answer.py <base-url>, against the stand-in add-on."""
import json
import sys
import urllib.request

SIZE = 8 * 1024 * 1024

request = urllib.request.Request(
    sys.argv[1] + "/",
    json.dumps({
        "jsonrpc": "2.0",
        "id": 1,
        "method": "tools/call",
        "params": {"name": "execute_blender_code", "arguments": {"code": f"result = {{'data': 'x' * {SIZE}}}"}},
    }).encode(),
    {"Content-Type": "application/json", "Accept": "application/json, text/event-stream"},
)
with urllib.request.urlopen(request, timeout=240) as response:
    body = response.read().decode()
reply = json.loads(next(line[6:] for line in body.splitlines() if line.startswith("data: ")))["result"]
data = reply["structuredContent"]["result"]["data"]
if data != "x" * SIZE:
    sys.exit(f"FAIL: expected {SIZE} characters, got {len(data)}")
print(f"ok: an answer of {SIZE} characters arrived whole ({len(body)} bytes on the wire)")
