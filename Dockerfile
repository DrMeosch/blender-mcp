# Unofficial image of the MCP server of Blender MCP (https://projects.blender.org/lab/blender_mcp), streamable HTTP on
# port 8000. Blender itself is not in this image: it runs on another machine with the blender-mcp add-on, and the MCP
# server reaches the add-on socket there (BLENDER_HOST, BLENDER_PORT). The server has no authentication of its own: run
# it only behind a proxy that checks tokens (README).

FROM python:3.13-slim-bookworm@sha256:f0fa218d5b06f9b9235024fa061cde2cb141f726de52134471053d2d9b5324a3 AS build
SHELL ["/bin/bash", "-o", "pipefail", "-c"]
# Updated by hand: a new release needs its commit, and the add-on on the Blender machine must be the same release.
ARG BLENDER_MCP_VERSION=v1.0.3
ARG BLENDER_MCP_COMMIT=2cea8d566dde07fbac28a61d698909d69724e853
RUN apt-get update \
  && DEBIAN_FRONTEND=noninteractive apt-get install --no-install-recommends -y ca-certificates git \
  && rm -rf /var/lib/apt/lists/*
# Python dependencies (and setuptools to build the package) come only from requirements.txt, pinned with hashes. On a
# new release regenerate it from that release's mcp/pyproject.toml with pip-tools in this base image (command in its
# header), review the diff and update THIRD-PARTY.md.
COPY requirements.txt /tmp/requirements.txt
# From the tagged release; the checkout must be the pinned commit
RUN git clone --quiet --depth 1 --branch "${BLENDER_MCP_VERSION}" https://projects.blender.org/lab/blender_mcp.git /tmp/blender_mcp \
  && [[ "$(git -C /tmp/blender_mcp rev-parse HEAD)" == "${BLENDER_MCP_COMMIT}" ]] \
  && python -m venv /opt/venv \
  && /opt/venv/bin/pip install --no-cache-dir --require-hashes --no-deps -r /tmp/requirements.txt \
  && /opt/venv/bin/pip install --no-cache-dir --no-deps --no-build-isolation /tmp/blender_mcp/mcp \
  && /opt/venv/bin/pip check

FROM python:3.13-slim-bookworm@sha256:f0fa218d5b06f9b9235024fa061cde2cb141f726de52134471053d2d9b5324a3
# The release this image was built from (the ARG of the build stage is repeated here to reach the label)
ARG BLENDER_MCP_VERSION=v1.0.3
LABEL org.opencontainers.image.title="blender-mcp" \
      org.opencontainers.image.description="Unofficial container image of the Blender Lab MCP server, over streamable HTTP" \
      org.opencontainers.image.licenses="GPL-3.0-or-later" \
      org.opencontainers.image.version="${BLENDER_MCP_VERSION}"
RUN apt-get update \
  && DEBIAN_FRONTEND=noninteractive apt-get install --no-install-recommends -y tini \
  && rm -rf /var/lib/apt/lists/* \
  && useradd --uid 1000 --no-create-home --shell /usr/sbin/nologin blender
COPY --from=build /opt/venv /opt/venv
COPY entrypoint.sh /usr/local/bin/entrypoint.sh
COPY serve.py /usr/local/lib/serve.py
COPY LICENSE THIRD-PARTY.md /usr/share/doc/blender-mcp/

USER blender
# The MCP server listens on 0.0.0.0:8000 inside the container: whoever can reach that port can run Python on the Blender
# machine, so only the authenticating proxy may reach it.
# BLENDER_HOST and BLENDER_PORT locate the add-on socket on the Blender machine (BLENDER_HOST has no default, the
# container refuses to start without it). It is the plain, unauthenticated add-on socket: keep it reachable from the
# Docker host only.
ENV PATH=/opt/venv/bin:$PATH \
    BLENDER_PORT=9876 \
    XDG_DATA_HOME=/tmp/xdg-data \
    XDG_CONFIG_HOME=/tmp/xdg-config
EXPOSE 8000
# Only the server itself: it stays healthy while Blender is unreachable
HEALTHCHECK --interval=30s --timeout=10s --start-period=20s --retries=3 \
  CMD ["python", "-c", "import socket; socket.create_connection(('127.0.0.1', 8000), 5).close()"]
ENTRYPOINT ["tini", "--", "/usr/local/bin/entrypoint.sh"]
