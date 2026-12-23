#!/bin/bash
# Test of .github/scripts/update-pin.sh against a made-up deployment checkout and a stand-in for gh.
set -euo pipefail

script=$(cd "$(dirname "$0")/.." && pwd)/.github/scripts/update-pin.sh
work=$(mktemp -d)
trap 'rm -rf "$work"' EXIT
fail() { echo "FAIL: $*" >&2; exit 1; }

# GitHub's compare/<base>...<head> gives the status of head against base: $COMPARE for the deployed build aaaaaaa,
# $PENDING_COMPARE for the proposed build ccccccc, and no answer to any other request
mkdir "$work/bin"
cat > "$work/bin/gh" <<'EOF'
#!/bin/sh
case "$1 $2" in
  "api repos/example/example/compare/aaaaaaa...bbbbbbb") echo "$COMPARE" ;;
  "api repos/example/example/compare/ccccccc...bbbbbbb") echo "$PENDING_COMPARE" ;;
  *) exit 1 ;;
esac
EOF
chmod +x "$work/bin/gh"

reference=ghcr.io/drmeosch/blender-mcp:bbbbbbb@sha256:$(printf 'b%.0s' {1..64})
old=ghcr.io/drmeosch/blender-mcp:aaaaaaa@sha256:$(printf 'a%.0s' {1..64})
file=$work/repo/private-dir/compose.yml
git init -q "$work/repo"
mkdir "$work/repo/private-dir"

write() { # image-line
  printf 'services:\n  blender-mcp:\n    image: %s\n' "$1" > "$file"
  git -C "$work/repo" add -A
}
run() { # image-line compare-status [pending-ref pending-status]; prints the output, keeps the exit status
  write "$1"
  PATH=$work/bin:$PATH COMPARE=$2 PENDING_COMPARE=${4:-} GITHUB_REPOSITORY=example/example \
    "$script" "$work/repo" "$reference" "${3:-}" 2>&1
}
pinned() { sed -n 's/^    image: //p' "$file"; }
quiet() { [[ $1 != *private-dir* ]] || fail "the output names a file of the checkout: $1"; }

out=$(run "$old" ahead) || fail "a newer build was refused: $out"
quiet "$out"
[[ $(pinned) == "$reference" ]] || fail "a newer build was not set: $(pinned)"

for status in behind identical; do
  out=$(run "$old" "$status") || fail "$status is an error: $out"
  quiet "$out"
  [[ $(pinned) == "$old" ]] || fail "the reference changed although the status is $status"
done

out=$(run "$old" diverged) && fail "diverged builds were accepted"
quiet "$out"

write "ghcr.io/drmeosch/blender-mcp:ccccccc@sha256:$(printf 'c%.0s' {1..64})"
git -C "$work/repo" -c user.name=test -c user.email=test@example.com commit -qm pending
git -C "$work/repo" tag pending

out=$(run "$old" ahead pending behind) || fail "a newer pending build is an error: $out"
quiet "$out"
[[ $(pinned) == "$old" ]] || fail "an older build replaces the pending one"

for status in ahead identical; do
  out=$(run "$old" ahead pending "$status") || fail "pending $status is an error: $out"
  quiet "$out"
  [[ $(pinned) == "$reference" ]] || fail "the build was not set although the pending status is $status"
done

# shellcheck disable=SC2016 # the literal setting reference of the compose file
out=$(run '${BLENDER_MCP_IMAGE:-ghcr.io/drmeosch/blender-mcp:not-configured}' ahead) || fail "no pin yet is an error: $out"
[[ $out == *::notice::* ]] || fail "no pin yet is not announced: $out"

out=$(run ghcr.io/drmeosch/blender-mcp:latest ahead) && fail "a missing image line was accepted"
quiet "$out"
echo "ok: update-pin.sh"
