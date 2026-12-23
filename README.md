# blender-mcp

Unofficial container image of the [Blender Lab MCP server](https://projects.blender.org/lab/blender_mcp), over
streamable HTTP. It is not published or endorsed by the Blender Foundation or Blender Lab.

The image contains only the MCP server. Blender runs on a separate machine with the Blender MCP add-on of the same
release; [docs/blender-machine.md](docs/blender-machine.md) sets one up on Linux or Windows.

> [!WARNING]
> **The server has no authentication, and its tools run arbitrary Python in Blender.** Whoever can reach port 8000 owns
> the account Blender runs as. Run it only behind a proxy that checks tokens, and let nothing but that proxy reach the
> container.

## Image

`ghcr.io/drmeosch/blender-mcp`, `linux/amd64`.

The tag is the first 7 characters of the commit that built the image. There are no moving tags such as `latest`. Deploy
the exact `ghcr.io/drmeosch/blender-mcp:<tag>@sha256:<digest>` reference that the workflow run prints in its summary.

| | |
|---|---|
| Upstream release | `v1.0.3`, commit `2cea8d566dde07fbac28a61d698909d69724e853` (also the image's version label) |
| Endpoint | port 8000, path `/`, streamable HTTP, **no authentication** |
| `BLENDER_HOST` | required: the machine where the add-on listens; the container refuses to start without it |
| `BLENDER_PORT` | port of the add-on, default `9876` |
| Health check | port 8000 answers; it does not depend on Blender |
| Tools | the upstream tools except those ending in `_for_cli`, which need a Blender inside the container |
| Runs with | user 1000, read-only root, `/tmp` as tmpfs, no capabilities, `no-new-privileges`, 512 MB, 1 CPU, 128 processes, no volume |

The screenshot and `jump_to_*` tools need a Blender with a window, not a headless one.

## Run

Put the container on a private network that only the authenticating proxy joins, and publish no port:

```sh
docker network create blender-mcp
docker run -d --name blender-mcp --network blender-mcp --restart unless-stopped \
  --read-only --tmpfs /tmp --cap-drop ALL --security-opt no-new-privileges:true \
  --memory 512m --cpus 1 --pids-limit 128 \
  -e BLENDER_HOST=blender.example.com \
  ghcr.io/drmeosch/blender-mcp:<tag>@sha256:<digest>
docker network connect blender-mcp <your-proxy-container>
```

The proxy forwards to `http://blender-mcp:8000/` after it has checked the token. Do not publish the port on the host
instead, not even on `127.0.0.1`: any local program, and possibly a web page in a local browser, could then use it.

The add-on socket on the Blender machine has no authentication either: allow only the Docker host to reach it, as the
[Blender machine guide](docs/blender-machine.md) describes.

## Check a running service

```sh
tests/smoke-test.sh https://blender-mcp.example.com ~/.blender-mcp-token          # behind the proxy
tests/smoke-test.sh https://blender-mcp.example.com ~/.blender-mcp-token 5.1.2    # also check the Blender version
```

It checks that a missing and a wrong token are refused, that the tools are listed and that a tool call reaches Blender.
The token is read from the first line of the file, or from standard input for `-`, and never appears in a process list.
`none` instead of a token file is for a bare container without a token check, from inside its private network. Run
`tests/smoke-test.sh` without arguments for the usage line. It needs `curl` and `python3`.

## Build and test

```sh
docker build -t blender-mcp:local .
tests/image-test.sh blender-mcp:local
```

The test runs the image under the limits above against a stand-in for the add-on. It needs Docker and internet access,
and works with a remote Docker daemon. `tests/update-pin-test.sh` tests the script behind the deployment update. Pull
requests build and test; a push to `main` also publishes the tested image and proposes it to the deployment.

## Upgrade

1. Change `BLENDER_MCP_VERSION` and `BLENDER_MCP_COMMIT` in the [Dockerfile](Dockerfile), regenerate
   `requirements.txt` with the command in its header, and update [THIRD-PARTY.md](THIRD-PARTY.md), this file and
   [docs/blender-machine.md](docs/blender-machine.md) (release, commit and zip name).
2. Merge. After publishing, the workflow opens a pull request with auto-merge that sets the new reference in the
   deployment repository.
3. Install the add-on of the same release on the Blender machine at the same time.

## Licence

GPL-3.0-or-later, see [LICENSE](LICENSE). The image also contains third-party software and documentation under their own
licences, listed in [THIRD-PARTY.md](THIRD-PARTY.md). Report vulnerabilities as described in [SECURITY.md](SECURITY.md).
