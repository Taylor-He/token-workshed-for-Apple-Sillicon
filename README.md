# Token Workshed

**A native AI workbench for Apple Silicon.** Find and run text models on your Mac, chat with them through SGLang, and build editable model workflows in the same app.

Token Workshed is for people who want to see what their models are doing. Try a model in Chat, check its speed and memory use, then use Workshed to prepare a smaller copy or run a benchmark. The interface is built in SwiftUI; local inference uses SGLang's MLX backend.

<div align="center">
  <img src="assets/brand/token-workshed-logo-gray-black.png" alt="Token Workshed logo" width="200">
</div>

## Latest release: Token Workshed 0.3.0

Released December 8, 2026. [Release notes and downloads](https://github.com/Taylor-He/token-workshed-for-Apple-Sillicon/releases/tag/v0.3.0)

- **Native Chat:** Stream replies and view generation rate, memory, GPU and temperature readings when the system provides them.
- **One sentence to Workflow Order:** Describe a supported model task and get editable steps in the order itself. Generating or saving an order does not execute it.
- **MLX 4-bit quantization:** In the release test, IBM Granite 4.0 1B went from **3.27 GB to 0.93 GB (71.73% smaller)**. The smaller copy loaded and completed a short inference check; the original was preserved. This measures file size, not a general speed or accuracy gain.
- **Crew Bot conversations:** Save private Bot profiles with their own roles and conversations. Ordinary questions stay in the Bot chat without starting a delegated task.

## Project roadmap

**0.3.1** is focused on responsiveness, streamlined interactions, and reliability. **0.3.2** is planned to expand Workshed Agent and Crew with persistent memory, coordinated specialists, scheduling, and resource-aware task management, alongside an upgrade to a validated SGLang 1.x runtime. The Workshed page is also planned to become a unified model research workbench with Workflow, natural-language Develop, and supervised Learning Lab modes.

[Explore the development roadmap →](ROADMAP.md)

## Download and get started

| Download | Use it when |
| --- | --- |
| [Full macOS installer](https://github.com/Taylor-He/token-workshed-for-Apple-Sillicon/releases/download/v0.3.0/token-workshed-0.3.0.pkg) | You are installing 0.3.0 for the first time. It downloads the pinned Python and SGLang runtime. |
| [App-only update](https://github.com/Taylor-He/token-workshed-for-Apple-Sillicon/releases/download/v0.3.0/token-workshed-0.3.0-update.pkg) | You already have **0.3.0** installed. It does not install or update the inference runtime. |
| [SHA-256 checksums](https://github.com/Taylor-He/token-workshed-for-Apple-Sillicon/releases/download/v0.3.0/SHA256SUMS.txt) | You want to verify the downloaded package. |

Requires an **Apple Silicon Mac and macOS 14 or later**. Keep the Mac online during the full installation. Model weights are not bundled and are downloaded separately.

The packages are unsigned and the app is not notarized. Clean-Mac install, upgrade and rollback have not been verified for this release. If macOS blocks installation or launch, wait for a signed and notarized build rather than bypassing Gatekeeper. There is also a [source build guide](https://github.com/Taylor-He/token-workshed-for-Apple-Sillicon/blob/v0.3.0/docs/0.3.0/installation.md).

Once the app is available, open **Models** to choose an installed model, or use the **Hugging Face** page to find one. Start with a small text model and send a prompt in **Chat**. If you want a reproducible operation to try next, follow the quantization walkthrough below.

## Explore the app

### Chat and Workshed-Agent

Chat lets you switch models, stream replies, and revisit conversations. Workshed-Agent is the tool-capable mode inside the native app. It requires a model with a supported SGLang tool-call parser; with other text models, ordinary chat still works. Web search requires a separately running local **Sift & Go** service. macOS permissions still apply, and external API and IDE clients cannot run the app's local Agent tools. [Agent and runtime documentation](https://github.com/Taylor-He/token-workshed-for-Apple-Sillicon/blob/v0.3.0/docs/0.3.0/README.md)

### Workshed and Workflow Order

In **Workshed**, open a model Workflow Order and enter a description such as **“Quantize this model to a smaller size.”** Click **Generate**. The editable steps appear in that Workflow Order, not as a chat response. Review the source model and output location, adjust any settings, then save the order for later or explicitly choose **Run**. In the 0.3.0 acceptance test, the flow produced a new 4-bit copy and verified that it could load and generate text.

Workshed also includes blocks for teacher generation, generation benchmarks, language-model evaluation, loss/perplexity scoring, and local dataset or report operations. This release does **not** run full fine-tuning, LoRA/QLoRA, DPO, or distillation. Saved orders with unsupported steps are blocked before execution. [Workshed operations](https://github.com/Taylor-He/token-workshed-for-Apple-Sillicon/blob/v0.3.0/docs/0.3.0/workshed.md)

### Workshed Crew

Use Crew to create a Bot with its own instructions, selected knowledge, and conversation history. A Bot can answer in its role without using your regular Chat context. Crew's explicit Agent handoff requires a compatible model and was not verified end to end for this release. Local and remote Mirage VM execution are unavailable in 0.3.0. [Crew guide](https://github.com/Taylor-He/token-workshed-for-Apple-Sillicon/blob/v0.3.0/docs/0.3.0/workshed-crew.md)

### Local API and optional RoboServer

The local OpenAI-compatible text API defaults to `http://127.0.0.1:8010/v1` and exposes model listing, chat completions, and text completions. It serves inference only. An optional **RoboServer** connection can use a separate Apple Silicon Mac for text inference through an SSH tunnel. This is separate from Mirage VM execution; the release checks were local. [RoboServer setup and verification limits](https://github.com/Taylor-He/token-workshed-for-Apple-Sillicon/blob/v0.3.0/docs/0.3.0/roboserver.md)

## Source, support, and project history

- [0.3.0 source](https://github.com/Taylor-He/token-workshed-for-Apple-Sillicon/tree/v0.3.0) · [Build instructions](https://github.com/Taylor-He/token-workshed-for-Apple-Sillicon/blob/v0.3.0/docs/0.3.0/installation.md) · [Known limits](https://github.com/Taylor-He/token-workshed-for-Apple-Sillicon/blob/v0.3.0/docs/0.3.0/RELEASE_NOTES.md) · [Report an issue](https://github.com/Taylor-He/token-workshed-for-Apple-Sillicon/issues)
- To build the code that matches the installer, use the **`v0.3.0` tag**. The release pins **SGLang 0.5.22** and **Python 3.12**. Image, video, speech recognition, and speech synthesis are not validated features of this release.
- [NextCore](https://github.com/Taylor-He/token-workshed-for-Apple-Sillicon/releases/tag/NextCore) was the previous SGLang release. Older source is kept in [`legacy/pre-nextcore-history`](https://github.com/Taylor-He/token-workshed-for-Apple-Sillicon/tree/legacy/pre-nextcore-history). See [LICENSE](LICENSE) and [NOTICE](NOTICE) for attribution.

Maintained by [Taylor-He](https://github.com/Taylor-He).
