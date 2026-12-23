# Third-party software and content in the image

The files of this repository are under the [GNU General Public License, version 3 or later](LICENSE). The published
images also contain the third-party software and documentation below, each under its own licence. This file and the GPL
text are in every image under `/usr/share/doc/blender-mcp/`.

## Blender MCP server

- Source: [lab/blender_mcp](https://projects.blender.org/lab/blender_mcp), release `v1.0.3`, commit
  [`2cea8d566dde07fbac28a61d698909d69724e853`](https://projects.blender.org/lab/blender_mcp/src/commit/2cea8d566dde07fbac28a61d698909d69724e853),
  directory `mcp/`, installed with pip into `/opt/venv`. It is Python, so the image contains its source.
- Licence: GPL-3.0-or-later, Copyright (c) 2026 Blender Authors (the SPDX headers of its files).
- Change made by this image: the installed files are unmodified, but [`serve.py`](serve.py) starts the server with one
  difference: it does not register the tools whose function name ends in `_for_cli`, which need a Blender in the same
  container.

## Documentation bundled with the server

The upstream package contains these, unchanged, in `blmcp/data/`, for its documentation search tools.

- **Blender Manual** (`data/manual/`), by the
  [Blender Documentation Team](https://projects.blender.org/blender/documentation), from the
  [Blender Manual](https://docs.blender.org/manual/en/dev/), licensed under
  [CC BY-SA 4.0](https://creativecommons.org/licenses/by-sa/4.0/) or any later version. Logos, trademarks, icons, source
  code and Python scripts used in the manual are excluded from that licence (`data/manual/copyright.rst`).
- **Blender Python API reference** and its examples (`data/api/`), generated from
  [Blender](https://www.blender.org/about/license/) by the Blender Authors. Blender is released under the GPL; upstream
  ships these files without a separate licence notice.

## Python packages

Installed from PyPI as pinned in [requirements.txt](requirements.txt). The full licence texts are in each package's
`*.dist-info` directory in `/opt/venv/lib/python3.13/site-packages/`.

| Package | Version | Licence |
|---|---|---|
| annotated-doc | 0.0.6 | MIT |
| annotated-types | 0.8.0 | MIT |
| anyio | 4.16.0 | MIT |
| attrs | 26.1.0 | MIT |
| certifi | 2026.10.23 | MPL-2.0 |
| cffi | 2.1.1 | MIT-0 |
| click | 8.5.1 | BSD-3-Clause |
| cryptography | 50.0.2 | Apache-2.0 OR BSD-3-Clause |
| docutils | 0.23 | public domain, with parts under BSD-2-Clause and GPL-3.0 |
| h11 | 0.16.0 | MIT |
| httpcore | 1.0.9 | BSD-3-Clause |
| httpx | 0.28.1 | BSD-3-Clause |
| httpx-sse | 0.4.3 | MIT |
| idna | 3.20 | BSD-3-Clause |
| jsonschema | 4.26.0 | MIT |
| jsonschema-specifications | 2025.9.1 | MIT |
| markdown-it-py | 4.3.0 | MIT |
| mcp | 1.30.0 | MIT |
| mdurl | 0.1.2 | MIT |
| pycparser | 3.12 | BSD-3-Clause |
| pydantic | 2.14.3 | MIT |
| pydantic-core | 2.50.4 | MIT |
| pydantic-settings | 2.16.3 | MIT |
| pygments | 2.21.0 | BSD-2-Clause |
| pyjwt | 2.15.1 | MIT |
| python-dotenv | 1.2.4 | BSD-3-Clause |
| python-multipart | 0.0.33 | Apache-2.0 |
| pyyaml | 6.0.3 | MIT |
| referencing | 0.37.0 | MIT |
| rich | 15.0.0 | MIT |
| rpds-py | 2026.9.1 | MIT |
| shellingham | 1.5.4 | ISC |
| sse-starlette | 3.7.0 | BSD-3-Clause |
| starlette | 1.10.0 | BSD-3-Clause |
| typer | 0.29.1 | MIT |
| typing-extensions | 4.16.0 | PSF-2.0 |
| typing-inspection | 0.4.5 | MIT |
| uvicorn | 0.54.0 | BSD-3-Clause |
| setuptools | 84.2.1 | MIT |

The virtual environment also holds `pip` 26.2.2 (MIT; it vendors other packages under their own licences).

## Base image

- [`python:3.13-slim-bookworm`](https://hub.docker.com/_/python), pinned by digest in the [Dockerfile](Dockerfile):
  CPython (PSF License, `/usr/local/lib/python3.13/LICENSE.txt`) on Debian 12.
- The image adds the Debian package `tini` (MIT).
- The licence of every Debian package is in `/usr/share/doc/<package>/copyright` inside the image; Debian publishes the
  source of every package.

Blender is a trademark of the Blender Foundation. This project is not affiliated with or endorsed by the Blender
Foundation.
