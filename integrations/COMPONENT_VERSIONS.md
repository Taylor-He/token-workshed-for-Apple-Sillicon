# Token Workshed 0.3.0 Component Versions

Token Workshed 0.3.0 runs the following application-owned inference and
computer-control components:

| Component | Pin | Purpose |
| --- | --- | --- |
| SGLang Runtime | `v0.5.22` (`baa9bef`) | Local model serving and tool-call parsing |
| Python | `3.12` | Application and Agent runtime |
| CUA Driver | `v0.28.1` | macOS desktop and browser control, downloaded on first use |

Token Workshed 0.3.0 does not start OpenClaw or the Hermes CLI. Workshed-Agent's
loop, tool execution, permissions, cancellation, and audit are owned by the
application. The computer-use adapter in `token_workshed_nextcore/agent/` is
adapted from Hermes Agent under MIT; see its retained license and source notice
in `token_workshed_nextcore/agent/third_party/`.
