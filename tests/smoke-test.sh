#!/bin/bash
# Check of a running blender-mcp: usage smoke-test.sh <base-url> <token-file | - | none> [expected-blender-version | no-blender]
# The token is the first line of the file, or of standard input for "-"; it is never an argument of this script or of
# curl (curl gets the Authorization header as configuration on its standard input), so it does not show in `ps`.
# With a token, the proxy in front of the server must refuse a missing and a wrong one. "none" is for the bare container,
# which has no token check: no header is sent and nothing is expected to be refused. Then the MCP server must list its
# tools, and a tool call must travel through to the add-on and back. With the optional version it also asks the add-on
# for its Blender version, which needs a real Blender behind the server (use it by hand against a deployed service; the
# image test uses stub-addon.py). With no-blender it instead expects no add-on to be reachable: the tool call must come
# back as an error naming Blender.
# SMOKE_TEST_INSECURE=1 makes curl accept a self-signed certificate (for a throwaway test proxy only).
# Needs curl and python3. Never prints the token.
set -euo pipefail

usage='usage: smoke-test.sh <base-url> <token-file | - | none> [expected-blender-version | no-blender]'
url=${1:?$usage}
token_source=${2:?$usage}
expected=${3:-}
token=
if [[ $token_source != none ]]; then
  if [[ $token_source == - ]]; then IFS= read -r token || true; else IFS= read -r token < "$token_source" || true; fi
  [[ -n $token ]] || { echo "FAIL: no token read from $token_source" >&2; exit 1; }
fi
accept='Accept: application/json, text/event-stream'
curl_tls=()
[[ ${SMOKE_TEST_INSECURE:-} == 1 ]] && curl_tls=(-k)

# printf is a shell builtin: no process argument holds the token
auth() { [[ -z $token ]] || printf 'header = "Authorization: Bearer %s"\n' "$token"; }
rpc() { # method params-json; prints the JSON-RPC response
  local body
  body=$(python3 -c 'import json,sys; print(json.dumps({"jsonrpc":"2.0","id":1,"method":sys.argv[1],"params":json.loads(sys.argv[2])}))' "$1" "$2")
  auth | curl -sS "${curl_tls[@]}" --config - --max-time 240 -H 'Content-Type: application/json' -H "$accept" -X POST "$url/" -d "$body" | sed -n 's/^data: //p'
}
code() { # status code of a tools/list request with the given extra curl arguments
  curl -sS "${curl_tls[@]}" -o /dev/null -w '%{http_code}' --max-time 30 -H 'Content-Type: application/json' -H "$accept" "$@" -X POST "$url/" -d '{"jsonrpc":"2.0","id":1,"method":"tools/list"}'
}
execute() { # python-code; prints the JSON-RPC response of execute_blender_code
  rpc tools/call "$(python3 -c 'import json,sys; print(json.dumps({"name":"execute_blender_code","arguments":{"code":sys.argv[1]}}))' "$1")"
}
call() { # python-code; runs it in Blender through execute_blender_code and prints the `result` as JSON
  local res
  res=$(execute "$1")
  python3 -c '
import json, sys
r = json.loads(sys.argv[1])["result"]
sc = r.get("structuredContent") or {}
if r.get("isError") or sc.get("status") != "ok":
    sys.exit("FAIL: execute_blender_code: " + json.dumps(r)[:600])
print(json.dumps(sc["result"]))' "$res"
}
fail() { echo "FAIL: $*" >&2; exit 1; }

if [[ -n $token ]]; then
  [[ $(code) == 401 ]] || fail "a request without a token was not refused"
  [[ $(code -H 'Authorization: Bearer wrong') == 401 ]] || fail "a request with a wrong token was not refused"
  echo "ok: a missing and a wrong token are refused"
fi

tools=$(rpc tools/list '{}')
python3 -c 'import json,sys; names={t["name"] for t in json.loads(sys.argv[1])["result"]["tools"]}; sys.exit(0 if {"execute_blender_code","get_objects_summary","search_api_docs"} <= names else 1)' "$tools" \
  || fail "tools/list lacks the expected tools"
# serve.py drops the *_for_cli tools (they need a local Blender); a new release with other names would show up here
python3 -c 'import json,sys; bad=[t["name"] for t in json.loads(sys.argv[1])["result"]["tools"] if t["name"].endswith("_for_cli")]; sys.exit("FAIL: tools that need a local Blender are served: " + ", ".join(bad) if bad else 0)' "$tools"
echo "ok: tools listed"

if [[ $expected == no-blender ]]; then
  res=$(execute 'result = {"answer": 6 * 7}')
  python3 -c '
import json, sys
r = json.loads(sys.argv[1])["result"]
text = " ".join(c.get("text", "") for c in r.get("content", []))
sys.exit(0 if r.get("isError") is True and "Blender" in text else "FAIL: expected an error naming Blender, got " + json.dumps(r)[:600])' "$res"
  echo "ok: without Blender the tool call reports an error"
  exit 0
fi

[[ $(call 'result = {"answer": 6 * 7}') == '{"answer": 42}' ]] || fail "execute_blender_code did not return the add-on's result"
echo "ok: a tool call reached the add-on and returned"

if [[ -n $expected ]]; then
  version=$(call 'import bpy
result = {"version": bpy.app.version_string}')
  [[ $version == "{\"version\": \"$expected\"}" ]] || fail "Blender is $version, expected $expected"
  echo "ok: Blender $expected"
fi
