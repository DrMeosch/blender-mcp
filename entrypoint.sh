#!/bin/bash
# Starts the MCP server (serve.py: blender-mcp without its *_for_cli tools), streamable HTTP on 0.0.0.0:8000, talking to
# the add-on socket on the Blender machine. There is no authentication here; a proxy in front of the container must do it.
set -euo pipefail

: "${BLENDER_HOST:?Set BLENDER_HOST to the host of the Blender VM}"

# blmcp reads these two to find the add-on
export BLENDER_MCP_HOST=$BLENDER_HOST BLENDER_MCP_PORT=${BLENDER_PORT:-9876}

exec python /usr/local/lib/serve.py --transport http --host 0.0.0.0 --port 8000
