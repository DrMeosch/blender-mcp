#!/bin/bash
# Test of the blender-mcp image: usage tests/image-test.sh <image>
# Runs the image under the limits it is meant to work under (user 1000, read-only root, /tmp as tmpfs, no capabilities,
# no new privileges, 512 MB, 1 CPU, 128 processes, no volume) and drives it from a client container on a private network:
# it refuses to start without BLENDER_HOST; it is healthy and its tools report an error without Blender; with a stand-in
# for the Blender add-on the tools are listed (none ending in _for_cli), a tool call travels through and an answer of
# several MB arrives whole; smoke-test.sh passes behind a stand-in token proxy with the token from a file and from standard
# input, without the token showing in any command line, and fails with a wrong token. Nothing is published or mounted, so
# it also works against a remote Docker daemon. It removes the containers and the network it creates.
set -euo pipefail

image=${1:?usage: image-test.sh <image>}
tests=$(cd "$(dirname "$0")" && pwd)
# The client runs on the base image of the Dockerfile
python_image=$(sed -n 's/^FROM \(python:[^ ]*\).*/\1/p' "$tests/../Dockerfile" | head -n 1)
run=bmcp-test-$$
server=$run-server addon=$run-addon client=$run-client network=$run-net
limits=(--user 1000 --read-only --tmpfs /tmp --cap-drop ALL --security-opt no-new-privileges:true
  --memory 512m --memory-swap 512m --cpus 1 --pids-limit 128)

fail() { echo "FAIL: $*" >&2; exit 1; }
cleanup() {
  status=$?
  ((status == 0)) || docker logs --tail 40 "$server" 2>&1 || true
  docker rm -f -v "$server" "$addon" "$client" > /dev/null 2>&1 || true
  docker network rm "$network" > /dev/null 2>&1 || true
  exit "$status"
}
trap cleanup EXIT
in_client() { docker exec "$client" "$@"; }

# Every Python package in the image must be in the list of third-party licences
while read -r package; do
  grep -qiF "| $package |" "$tests/../THIRD-PARTY.md" || fail "THIRD-PARTY.md does not list $package"
done < <(sed -n 's/^\([A-Za-z0-9_.-]*==[^ ]*\).*/\1/p' "$tests/../requirements.txt" | sed 's/==/ | /')
for file in LICENSE THIRD-PARTY.md; do
  docker run --rm --entrypoint cat "$image" "/usr/share/doc/blender-mcp/$file" | cmp -s - "$tests/../$file" \
    || fail "the image lacks $file"
done
echo "ok: licence texts in the image, every Python package listed"

status=0
output=$(timeout 60 docker run --rm --name "$server" "${limits[@]}" "$image" 2>&1) || status=$?
((status != 0 && status != 124)) || fail "without BLENDER_HOST the container did not refuse to start (status $status)"
[[ $output == *BLENDER_HOST* ]] || fail "the refusal does not name BLENDER_HOST: $output"
echo "ok: refuses to start without BLENDER_HOST"

docker network create "$network" > /dev/null
docker run -d --name "$server" --network "$network" --network-alias server "${limits[@]}" -e BLENDER_HOST=addon "$image" > /dev/null
healthy() { [[ "$(docker inspect -f '{{.State.Health.Status}}' "$server")" == healthy ]]; }
for _ in $(seq 45); do
  healthy && break
  sleep 2
done
healthy || fail "the server did not become healthy without Blender"

docker run -d --name "$client" --network "$network" "$python_image" sleep 3600 > /dev/null
in_client bash -c 'apt-get update -qq > /dev/null && apt-get install -qq -y curl > /dev/null 2>&1'
for file in smoke-test.sh auth-proxy.py assert-secret-not-in-argv.py large-answer.py; do
  docker cp "$tests/$file" "$client:/$file" > /dev/null
done

in_client /smoke-test.sh http://server:8000 none no-blender

docker create --name "$addon" --network "$network" --network-alias addon "$python_image" python /stub-addon.py 0.0.0.0 9876 > /dev/null
docker cp "$tests/stub-addon.py" "$addon:/stub-addon.py" > /dev/null
docker start "$addon" > /dev/null
# shellcheck disable=SC2016 # expands inside the client container
in_client bash -c 'for _ in $(seq 30); do (: < /dev/tcp/addon/9876) 2> /dev/null && exit 0; sleep 1; done; exit 1' \
  || fail "the stand-in add-on did not start"
in_client /smoke-test.sh http://server:8000 none 5.1.2 # the Blender version of stub-addon.py
in_client python /large-answer.py http://server:8000
[[ "$(docker inspect -f '{{.State.OOMKilled}} {{.State.Running}}' "$server")" == "false true" ]] \
  || fail "the server did not survive the large answer within its memory limit"
echo "peak memory of the server in bytes: $(docker exec "$server" cat /sys/fs/cgroup/memory.peak 2> /dev/null || echo unknown)"

# shellcheck disable=SC2016 # expands inside the client container
in_client bash -c 'umask 077; python -c "import secrets; print(secrets.token_hex(32))" > /token; echo wrong > /wrong-token'
docker exec -d "$client" python /auth-proxy.py 8080 server:8000 /token
# shellcheck disable=SC2016 # expands inside the client container
in_client bash -c 'for _ in $(seq 30); do (: < /dev/tcp/127.0.0.1/8080) 2> /dev/null && exit 0; sleep 1; done; exit 1' \
  || fail "the stand-in proxy did not start"
# the argv check must be able to see a leak: a command that holds the token in its arguments is caught
# shellcheck disable=SC2016 # expands inside the client container
in_client bash -c 'bash -c "sleep 1; true" leak "$(cat /token)" & pid=$!; if python3 /assert-secret-not-in-argv.py $pid < /token 2> /dev/null; then exit 1; fi; wait $pid' \
  || fail "the argv check did not see a command that holds the token in its arguments"
# shellcheck disable=SC2016 # expands inside the client container
in_client bash -c '/smoke-test.sh http://127.0.0.1:8080 /token & pid=$!; w=0; python3 /assert-secret-not-in-argv.py $pid < /token || w=$?; wait $pid && exit $w' \
  || fail "the smoke test with a token failed, or the token was in a command line"
in_client bash -c '/smoke-test.sh http://127.0.0.1:8080 - < /token' > /dev/null \
  || fail "the smoke test failed with the token on standard input"
# shellcheck disable=SC2016 # expands inside the client container
in_client bash -c '! /smoke-test.sh http://127.0.0.1:8080 /wrong-token > /output 2>&1 && ! grep -qF "$(cat /token)" /output' \
  || fail "the smoke test passed with a wrong token"
echo "ok: token from a file and from standard input, in no command line; a wrong token fails"

docker rm -f "$addon" > /dev/null
in_client /smoke-test.sh http://server:8000 none no-blender
sleep 35 # one health check interval
healthy || fail "the server is unhealthy without the add-on"
echo "ok: healthy without the add-on"
