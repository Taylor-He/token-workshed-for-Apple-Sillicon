# Token Workshed

**A native AI workbench for Apple Silicon.** Download and run models on your Mac, chat with them through SGLang, and build editable model workflows for tasks like quantization and evaluation.

<div align="center">
  <img src="assets/brand/token-workshed-logo-gray-black.png" alt="Token Workshed logo" width="200">
</div>

## Latest release: Token Workshed 0.3.0

Released December 8, 2026. [Release notes and downloads](https://github.com/Taylor-He/token-workshed-for-Apple-Sillicon/releases/tag/v0.3.0)

- **Chat and Workshed Agent:** Stream responses and see token rate, GPU and memory readings in the native app. In-app Agent tools require a supported SGLang model and tool-call parser.
- **Workshed and Workflow Order:** Describe a model task in plain language and get an editable sequence of steps. Review or save it first; execution starts only when you choose **Run**.
- **Model quantization:** The release test reduced IBM Granite 4.0 1B from 3.27 GB to 0.93 GB with MLX 4-bit quantization. The smaller copy loaded and completed a short inference test; the original stayed intact.
- **Crew:** Create Bots with distinct roles and conversations. Ordinary Bot replies do not automatically delegate work. Agent handoff was not verified end to end for this release, and Mirage VM execution is unavailable.

## Download 0.3.0

- [Full macOS installer](https://github.com/Taylor-He/token-workshed-for-Apple-Sillicon/releases/download/v0.3.0/token-workshed-0.3.0.pkg) for a first installation. Internet access is required to install the pinned SGLang 0.5.22 runtime.
- [App-only update](https://github.com/Taylor-He/token-workshed-for-Apple-Sillicon/releases/download/v0.3.0/token-workshed-0.3.0-update.pkg) for an **existing 0.3.0 installation only**. It does not update the inference runtime.
- [SHA-256 checksums](https://github.com/Taylor-He/token-workshed-for-Apple-Sillicon/releases/download/v0.3.0/SHA256SUMS.txt)

Requires macOS 14 or later and an Apple Silicon Mac. Model weights are downloaded separately. The packages are unsigned and the app is not notarized. If macOS blocks installation, wait for a signed and notarized build rather than bypassing Gatekeeper.

## Documentation and source

- [0.3.0 documentation](https://github.com/Taylor-He/token-workshed-for-Apple-Sillicon/tree/v0.3.0/docs/0.3.0) · [Build from source](https://github.com/Taylor-He/token-workshed-for-Apple-Sillicon/blob/v0.3.0/docs/0.3.0/installation.md) · [Report an issue](https://github.com/Taylor-He/token-workshed-for-Apple-Sillicon/issues)
- For the source corresponding to the downloadable release, use the [`v0.3.0` tag](https://github.com/Taylor-He/token-workshed-for-Apple-Sillicon/tree/v0.3.0). The external OpenAI-compatible API is inference-only; it does not run the app's local Agent tools.

## Project history

NextCore was the earlier SGLang release. It remains available in [release history](https://github.com/Taylor-He/token-workshed-for-Apple-Sillicon/releases/tag/NextCore); older source is preserved on [`legacy/pre-nextcore-history`](https://github.com/Taylor-He/token-workshed-for-Apple-Sillicon/tree/legacy/pre-nextcore-history). See [LICENSE](LICENSE) and [NOTICE](NOTICE) for attribution.

Maintained by [Taylor-He](https://github.com/Taylor-He).
