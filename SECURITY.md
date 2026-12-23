# Security policy

## Reporting a vulnerability

Please report security issues privately through GitHub's private vulnerability reporting: open the
[Security tab](https://github.com/DrMeosch/blender-mcp/security) of this repository and choose
**Report a vulnerability**. Do not open a public issue or pull request for a vulnerability.

Include what is affected (the image tag or digest, or the file of this repository), how to reproduce it and what an
attacker could do with it. You will get an answer in the advisory, and a fix is published as a new image.

## Scope

- This repository: the [Dockerfile](Dockerfile), [serve.py](serve.py), [entrypoint.sh](entrypoint.sh), the test scripts,
  the [Blender machine guide](docs/blender-machine.md) and the GitHub Actions workflow.
- The published images `ghcr.io/drmeosch/blender-mcp`, as far as the way they are built and configured is concerned.

A vulnerability in Blender MCP, Blender, a Python package or a Debian package should be reported to that project (see
[THIRD-PARTY.md](THIRD-PARTY.md)); a report here is welcome when the image needs an update for it.

That the server has no authentication, and that its tools run arbitrary Python in Blender, is how it works and not a
vulnerability by itself.

## Supported versions

Only the latest published image gets fixes.

## Running the image safely

The server has no authentication, and whoever can reach it can run Python on the Blender machine. Never expose its port
to an untrusted network: put it behind a proxy that checks tokens, as the [README](README.md#run) describes.
