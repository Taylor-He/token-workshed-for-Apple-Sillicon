# Token Workshed Roadmap

**Build with models. Work with agents. Stay in control.**

Token Workshed is evolving from a native local-model workbench into a unified environment for model development, personal agents, and coordinated tasks. The focus remains on local-first operation, transparent execution, and a consistent layout across platform-native interfaces.

> Updated December 31, 2026. This is a development roadmap, not a release announcement. Planned features are subject to implementation, compatibility testing, and release acceptance. No release date is committed.

## Release direction

| Version | Focus | Status |
| --- | --- | --- |
| **0.3.0** | Local inference, editable model workflows, and Crew conversations | [Released](https://github.com/Taylor-He/token-workshed-for-Apple-Sillicon/releases/tag/v0.3.0) |
| **0.3.1** | Responsiveness, streamlined interactions, and reliability | In development and acceptance testing |
| **0.3.2** | Agent intelligence, coordinated Crew workflows, model research workbench, and inference runtime modernization | Planned; scope defined |

## 0.3.1 — Refining the experience

The priority is to finish and validate the existing release before expanding the next one.

- Streamlined app-to-backend communication, using Rust where it improves responsiveness while preserving Python's AI ecosystem.
- Improved Agent progress, automatic task routing, and native app interactions.
- Broader support for model-dependent multimodal inputs and outputs, with clear capability and error reporting.
- Better model discovery, language and theme settings, and consistent software behavior across supported features.
- Continue Linux development separately, with platform-specific compatibility and acceptance checks.
- Keep the current SGLang 0.5.22 runtime pinned throughout 0.3.1 acceptance.

## 0.3.2 — Agents and model research

### Workshed Agent: persistent, useful context
- [ ] A local, inspectable memory system that recalls relevant preferences, projects, and decisions across conversations.
- [ ] User controls for reviewing, correcting, deleting, and disabling memory; preserve existing conversation and memory data.
- [ ] Resource-aware context retrieval and token budgets to avoid unnecessary model work.

### Workshed Crew: coordinated specialists
- [ ] Separate Bot identities, instructions, memory, and permissions.
- [ ] Explicit delegation to an Agent or configured specialist, with progress and results delivered to the originating conversation.
- [ ] Persistent task queues, scheduling, cancellation, and interruption recovery for authorized server/background workloads. Ordinary Bot questions must not silently start background work.
- [ ] Per-Bot budgets, concurrency limits, and clear task status.

### Workshed: a unified model research workbench
- [ ] Introduce three modes in the existing Workshed page, accessible through a segmented control: **Workflow** (the existing editable Workflow Order), **Develop** (describe a model or research goal in natural language and review the proposed development plan), and **Learning Lab** (supervised model improvement experiments).
- [ ] In Develop, allow users to review and edit the proposed workflow before authorizing execution.
- [ ] In Learning Lab, explore whether a model can identify its own failure patterns and propose useful improvement experiments, rather than merely repeat a fixed training recipe. Allow explicitly selected Chat records and user corrections as optional local research inputs, subject to review and privacy controls.
- [ ] Provide resource controls for training budget, experiment duration, memory use, and review checkpoints; shared dataset management, version lineage, experiment history, and model comparisons.
- [ ] Keep experimental candidates isolated from the active model and use a separate, validated training backend; SGLang remains the inference runtime. Require independent evaluation, explicit user approval before promotion, and rollback to the unchanged baseline. Do not promise automatic or general capability gains.

### Shared infrastructure: dependable by design
- [ ] Keep SGLang as the inference engine and preserve the existing ADK orchestration approach.
- [ ] Upgrade the inference runtime from SGLang 0.5.22 to a validated SGLang 1.x release, initially targeting [1.0.1](https://github.com/sgl-project/sglang/releases/tag/v1.0.1) or a later suitable release at implementation time.
- [ ] Evaluate selected ideas from [Mercury Agent](https://github.com/cosmicstack-labs/mercury-agent), especially memory retrieval, task coordination, and resource budgeting; audit and adapt any reused code, retaining its required attribution and license notices.
- [ ] Use a single permission and execution boundary with explicit authorization for consequential actions; no implicit cloud or alternate-provider fallback.
- [ ] Validate model/API capability negotiation, tool-call and streaming behavior, cancellation, task recovery, and cross-Bot isolation.
- [ ] Retain the platform-native UI and the model-specific Workflow Order editor. Generating or editing a workflow does not execute it.

### Inference runtime upgrade: SGLang 1.x
- [ ] Audit [1.x migration requirements](https://github.com/sgl-project/sglang/releases/tag/v1.0.0), including launch options, dependency versions, administrator authentication, and API/streaming behavior.
- [ ] Evaluate updated model architectures, quantization paths, and platform-specific optimizations on Apple Silicon, NVIDIA and supported Linux CPU/GPU configurations. Advertise compatibility only after verification on the relevant backend.
- [ ] Validate model discovery and readiness, tool calls, multimodal input/output, cancellation, error recovery, memory use, and installation/rollback using separate environments. Preserve user models and settings; do not change the 0.3.1 baseline.

## Beyond 0.3.2 — Exploration

- Broader native Linux support using the same product layout and core APIs.
- Cross-platform computer interaction, including evaluating the feasibility of permission-scoped visual desktop control.
- A separate local-first mobile experience, and optional authenticated remote Agent access where appropriate.
- Server-side execution and NVIDIA hardware support, subject to real hardware and virtualization validation.

## Release criteria

A feature is not complete simply because an interface or prototype exists. Release candidates must pass software regression and integration tests, including model readiness/error handling, permission isolation, task cancellation, and platform-specific UI checks. Model capability, runtime performance, and hardware compatibility will be reported separately from software correctness.

The public roadmap will evolve as implementation and verification progress. The existing 0.3.0 release remains unchanged.
