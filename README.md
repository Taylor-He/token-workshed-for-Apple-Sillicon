# Token Workshed 0.3.0

<div align="center">
  <img src="assets/brand/token-workshed-logo-gray-black.png" alt="Token Workshed logo" width="250">
  <p><strong>A native local AI workbench with Workshed-Agent for Apple Silicon.</strong></p>
  <p>SGLang Runtime · optional remote RoboServer · macOS 14+</p>
</div>

<p align="center">
  <a href="https://github.com/Taylor-He/token-workshed-for-Apple-Sillicon/releases/latest">Latest release</a>
  · <a href="docs/0.3.0/README.md">Documentation</a>
  · <a href="https://github.com/Taylor-He/token-workshed-for-Apple-Sillicon/issues">Report an issue</a>
</p>

Token Workshed 0.3.0 is a native Apple Silicon workbench built around SGLang
Runtime. Workshed-Agent tools are available only when the selected model and
SGLang parser support tool calls; ordinary chat remains available without them.

## Download

- [Token Workshed 0.3.0 macOS installer](https://github.com/Taylor-He/token-workshed-for-Apple-Sillicon/releases/download/v0.3.0/token-workshed-0.3.0.pkg) — Apple Silicon, macOS 14+.
- [Token Workshed 0.2.1 installer](https://github.com/Taylor-He/token-workshed-for-Apple-Sillicon/releases/download/NextCore/token-workshed-nextcore.pkg) — the previous release line.
- [RoboServer 0.1.0 for a remote Mac](https://github.com/Taylor-He/token-workshed-for-Apple-Sillicon/releases/download/NextCore/token-workshed-roboserver-0.1.0-macos-arm64.zip) — install on the Apple Silicon Mac you want to connect to.
- [Release notes](RELEASE_NOTES_NEXTCORE.md) · [All releases](https://github.com/Taylor-He/token-workshed-for-Apple-Sillicon/releases)

**Requirements:** macOS 14 or later on Apple Silicon (`arm64`). The installer
sets up the pinned SGLang runtime over the network. Model weights are
downloaded separately. This package is not Developer ID signed or notarized;
macOS may block it. Do not bypass Gatekeeper; wait for a signed and notarized
build if macOS blocks installation.

## What is included

- **SGLang runtime:** SGLang Runtime `v0.5.22`, pinned to commit
  `baa9befa381511cd4d56f83980951e5a45fffc6d`, with Python 3.12.
- **Chat and API:** native chat, streaming, completions, and the existing
  OpenAI-compatible inference routes.
- **Workshed-Agent:** app-owned tool execution for supported models. In-app
  chat stays text-only when the active SGLang model has no supported tool
  parser. External API, ACP, MCP, and IDE clients remain inference-only.
- **Workshed Crew:** private Bot profiles with role-specific text chats. Agent
  handoff is disabled unless the configured model supports SGLang tool calls;
  remote VM execution is unavailable in this release. See the
  [Workshed Crew guide](docs/0.3.0/workshed-crew.md).
- **RoboServer:** remote text inference is a separate optional connection.
  Remote VM execution is unavailable in this release.
- **Workshed:** teacher generation, benchmarks, and evaluation use SGLang.
  Loss scoring uses the temporary Torch/MPS SGLang backend.

See the [0.3.0 release notes](docs/0.3.0/RELEASE_NOTES.md) for validated
behavior and known limitations.

## Runtime and safety

- Text generation uses SGLang's MLX backend. The app does not run models with
  MLX-LM or vLLM-MLX.
- OpenAI-compatible API, ACP, MCP, and IDE connections are inference-only;
  they cannot invoke Workshed-Agent computer, browser, terminal, or file tools.
- macOS privacy permissions remain in force. Token Workshed does not bypass system
  protections or elevate commands.
- Image, video, speech recognition, and speech generation remain unavailable
  until validated for each model and macOS runtime. SGLang-Omni is separate
  and experimental, not a fallback.
- Saved work orders from the separate Token Workshed 0.2.1 version remain
  readable, but unsupported training and conversion steps
  that this version no longer supports are rejected before execution.

## Build from source

```bash
python3.12 -m venv .venv
source .venv/bin/activate
python -m pip install --upgrade pip setuptools wheel
python -m pip install -e '.[ide]'
scripts/install_sglang_runtime.sh
token-workshed-desktop
```

The default local inference and app API ports are `8010` and `7872`. See the
[installation guide](docs/0.3.0/installation.md), [RoboServer guide](docs/0.3.0/roboserver.md),
and [Workshed guide](docs/0.3.0/workshed.md).

## Project history and attribution

This 0.3.0 source line carries forward the SGLang implementation introduced in the prior NextCore release. Earlier Token Workshed history
is preserved on [`legacy/pre-nextcore-history`](https://github.com/Taylor-He/token-workshed-for-Apple-Sillicon/tree/legacy/pre-nextcore-history).
Third-party notices and licenses remain with the source; see [NOTICE](NOTICE)
and [LICENSE](LICENSE).

Current maintainer: [Taylor-He](https://github.com/Taylor-He).
