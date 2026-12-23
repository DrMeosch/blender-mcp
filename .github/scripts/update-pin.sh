#!/bin/bash
# Sets the image reference the deployment repository pins: usage update-pin.sh <checkout> <reference> [<pending>]
# <reference> is ghcr.io/drmeosch/blender-mcp:<short commit>@sha256:<digest> of a build of this repository, <pending>
# the commit of a still open pull request that proposes a build. Edits the
# files of the checkout and leaves them uncommitted; no change means there is nothing to propose. The logs of this
# repository are public and the deployment repository is not: never print a file name or a line of the checkout.
# Needs GITHUB_REPOSITORY and GH_TOKEN to compare commits.
set -euo pipefail

checkout=${1:?usage: update-pin.sh <checkout> <reference> [<pending>]}
reference=${2:?usage: update-pin.sh <checkout> <reference> [<pending>]}
pending=${3:-}
pattern='^ *image: ghcr\.io/drmeosch/blender-mcp:[0-9a-f]{7}@sha256:[0-9a-f]{64}$'
fail() { echo "::error::$*"; exit 1; }

[[ $reference =~ ^ghcr\.io/drmeosch/blender-mcp:([0-9a-f]{7})@sha256:[0-9a-f]{64}$ ]] || fail "$reference is not a pinned reference"
tag=${BASH_REMATCH[1]}

found=$(git -C "$checkout" grep -lE "$pattern" -- '*.yml' '*.yaml') || found=
if [[ -z $found ]]; then
  # Before the deployment first pins a published build, its image comes from a setting. Anything else is a surprise.
  # shellcheck disable=SC2016 # the literal text of the compose file
  git -C "$checkout" grep -qF 'image: ${BLENDER_MCP_IMAGE' -- '*.yml' '*.yaml' || fail "no image line to update"
  echo "::notice::the deployment does not pin a build yet, nothing to update"
  exit 0
fi
mapfile -t files <<< "$found"
cd "$checkout"

# Running an old workflow run again must not move the deployment or the open pull request back
builds() { sed -nE "\\#$pattern#s#.*:([0-9a-f]{7})@.*#\\1#p" "$@" | sort -u; }
stop_if() { # statuses of $tag against a pinned build (read from stdin) that leave nothing to do
  while read -r current; do
    status=$(gh api "repos/$GITHUB_REPOSITORY/compare/$current...$tag" --jq .status)
    [[ $status =~ ^(ahead|identical|behind)$ ]] || fail "cannot order the builds $current and $tag: $status"
    if [[ $status =~ ^($1)$ ]]; then
      echo "::notice::build $current is already pinned or proposed, $tag is $status"
      exit 0
    fi
  done
}
stop_if 'identical|behind' < <(builds -- "${files[@]}")
if [[ -n $pending ]]; then
  lines=$(git grep -hE "$pattern" "$pending" -- '*.yml' '*.yaml') || fail "the open pull request pins no build"
  # The same build goes on: an earlier run may have failed before it switched auto-merge on
  stop_if behind < <(builds <<< "$lines")
fi

sed -i -E "\\#$pattern#s#ghcr\\.io/.*#$reference#" -- "${files[@]}"
