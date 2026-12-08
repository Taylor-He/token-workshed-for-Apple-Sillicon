# Token Workshed 0.3.0 × JetBrains AI Assistant

The JetBrains connection provides model inference and completion through the
local Token Workshed 0.3.0 service. Workshed-Agent and its computer, browser,
terminal, file, and web tools are available only in the main chat UI.

## Native Provider

Create an OpenAI-compatible Provider in JetBrains AI Assistant using the
values shown by Token Workshed 0.3.0:

- Base URL: the App's `http://127.0.0.1:<port>/v1` URL
- Model: the currently active local model
- API key: the restricted Provider key shown by the App

The Provider exposes model listing, Chat Completions, and text Completions.
It forwards inference requests to SGLang but does not execute Workshed-Agent
tools. Tool definitions supplied by an IDE client do not grant access to
Workshed-Agent's local computer, browser, terminal, or file tools. FIM completion
uses the cached model tokenizer when its full FIM token set is available;
otherwise Token Workshed reports the bounded generic insertion fallback as
experimental.

## MCP and ACP

The Token Workshed MCP bridge intentionally advertises an empty tool list and
rejects `tools/call`. ACP/IDE Agent session routes return HTTP 403. Remove old
Token Workshed ACP or MCP Agent entries from JetBrains configuration; they do
not provide access to Workshed-Agent. Use the main Token Workshed chat UI
for tasks that need web, desktop, terminal, or file tools.

## IDE Companion

The desktop can open the Rust/libcosmic IDE Companion for model chat and
completion. It remains an inference-only surface; Agent tools are not
forwarded to it or to the external IDE client.
