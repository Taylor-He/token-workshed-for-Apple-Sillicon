# Workshed Crew

Workshed Crew lets you save private Bot profiles and run separate task conversations with a selected coordinator and member roster.

## Bot profiles

Each profile has a name, description, instructions, conversation starters, explicitly selected knowledge files, saved tool scopes, member requirements, and a coordinator. Changes create a new revision. Profiles and task history are stored in the 0.3.0 private app data directory on this Mac.

Bot configuration stores an execution location separately from a versioned environment profile. New Bots default to the current inference behavior, which keeps their text chats on the configured model route without requiring a VM profile. Existing Bot values remain readable and are not automatically changed or deleted.

The editor does not offer local Mirage VM execution. Public APIs reject new Bots or edits that switch to `local_mirage`; local VM create, retry, and fixed-task requests are rejected before an executor can run. They do not fall back to host execution. The planned VM location is a connected RoboServer, but server MVM remains unavailable until an authorized host reports and passes capability checks. RoboServer's current `crew.v1` endpoint remains text inference only.

The available locations and profiles are reported by the current execution-capability catalog. Unavailable choices cannot execute. A successful fixture or earlier local microVM smoke test does not make a VM feature available in this release. For exact boundaries, see [Crew execution status](crew-execution-backend.md).

The Builder uses Workshed-Agent to draft profile fields. Review its draft before saving it. It does not run tools or Mac actions.

Member IDs used by the text-inference task workflow are:

- `local:workshed-agent` — the local SGLang model must be active.
- `remote:roboserver` — the fingerprint-verified RoboServer currently connected in Runtime & Agent must have an active SGLang model.

Prefix a member ID with `?` in the editor to make it optional. If an optional member is offline, Crew skips it and reports that in the result. An offline required member or coordinator blocks the task. The remote member currently uses the RoboServer selected in Runtime & Agent; independent Crew peer connections are not available yet.

## Tasks

New Task creates a clean private conversation. Continue selected task resumes only that task's saved messages. The coordinator may split a task into up to eight subtasks. Independent subtasks run concurrently; steps with dependencies wait for their prerequisites. The coordinator combines the results. If its plan is not valid JSON, the coordinator handles the task itself.

Only Bot instructions, messages in the selected task, explicitly attached Bot knowledge, and materials entered for that task are eligible for inference. Crew does not attach Workshed-Agent memories, other chat conversations, credentials, or local tool settings. Knowledge files are limited to 1 MiB each and 2 MiB combined. The app rejects material that appears to contain credentials.

Cancel selected task cancels a queued task immediately. For a running task, it requests cancellation; the active SGLang request may finish before the task stops. Progress and member states appear in Recent tasks.

## Remote text inference and current limits

Remote work uses the existing RoboServer connection after SSH host fingerprint verification. The remote endpoint is versioned (`crew.v1`), authenticated with the RoboServer app-session token, and accepts text inference requests only. Task records remain on this Mac; the remote worker does not save the Bot profile or task transcript.

The multi-member Crew task workflow and the RoboServer `crew.v1` endpoint remain text-only; saved tool scopes are not executed in those flows. Bot chats answer under the selected Bot's role and use only that Bot's room context. Ordinary questions do not trigger task execution. Agent handoff is available only when the selected model has a supported SGLang tool-call parser; otherwise the handoff control is disabled with a reason. Per-action approval and VM authorization for new execution targets are not implemented. Routines are unavailable; this build does not deploy a Bot or schedule to RoboServer.
