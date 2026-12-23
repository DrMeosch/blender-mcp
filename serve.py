"""Starts the blender-mcp server without its *_for_cli tools: python serve.py [blender-mcp arguments].

Those tools run `blender` as a subprocess of the MCP server and keep temporary copies of the open file next to it. With
the MCP server in this container and Blender on another machine there is no `blender` here, and the copy handling would
overwrite and leave behind files on the Blender machine. blender-mcp has no switch for this, so the registration of every
tool whose function name ends in `_for_cli` is skipped before the upstream main() registers its tools.
"""
import sys

from mcp.server.fastmcp import FastMCP

SKIPPED_SUFFIX = "_for_cli"
_tool = FastMCP.tool


def tool(self, *args, **kwargs):
    # Upstream uses @mcp.tool(annotations=...) only; refuse a form this filter has not been written for
    if args:
        raise RuntimeError("serve.py: unsupported FastMCP.tool() call, review the filter for this blender-mcp release")
    register = _tool(self, **kwargs)

    def decorate(fn):
        return fn if fn.__name__.endswith(SKIPPED_SUFFIX) else register(fn)

    return decorate


FastMCP.tool = tool

from blmcp import main  # noqa: E402  (after the patch: the tool modules are imported and registered by main())

sys.exit(main())
