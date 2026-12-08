# Token Workshed 0.3.0

Token Workshed 0.3.0 is a native Apple Silicon macOS workbench using the pinned
SGLang Runtime 0.5.22 backend.

## Validated in this release

- Native chat with a locally cached IBM Granite 4.0 1B model through SGLang.
- Live GPU, memory, token-rate, and temperature readings in the chat dashboard.
- Workshed natural-language generation of editable workflow steps, explicit
  save, preflight, and manual execution.
- A real MLX 4-bit affine quantization workflow: IBM Granite 4.0 1B was reduced
  from 3,273,293,041 bytes to 925,429,881 bytes (71.73% smaller), then loaded
  and used for a short smoke prompt. The original model remained intact.
- Crew Bot creation and role-specific text chat. Ordinary messages stay in the
  Bot conversation and do not trigger task delegation.

## Known limitations

- The installer and app are not Developer ID signed or notarized. macOS may
  block them. Do not bypass Gatekeeper; use a future signed and notarized build
  if macOS blocks installation.
- Crew Agent handoff requires an SGLang model with a supported tool-call parser.
  The Granite model used for acceptance did not provide tool-call support, so
  the handoff control was disabled and end-to-end Agent handoff is not claimed.
- Remote VM execution is unavailable. It requires an authorized RoboServer
  host with a verified VM capability.
- GPU telemetry and temperature are hardware and macOS dependent. The UI may
  show waiting for a GPU sample when the system has not produced one yet.
- Model weights are not included in the installer. Starting another model may
  require downloading its files.

## Installation

The `.pkg` installer bootstraps the pinned Python 3.12 and SGLang 0.5.22
runtime over the network. Keep the Mac connected during installation. The
installer was built and inspected without installing it on the host; clean
machine installation and upgrade behavior were not verified for this build.

Requirements: macOS 14 or later on Apple Silicon (`arm64`).
