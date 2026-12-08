# Workshed Crew execution status

## Current release boundary

Token Workshed 0.3.0 keeps each Bot's execution location separate from its
environment profile. New Bots default to the current inference behavior and
do not need a separate profile for text chat. Existing Bot records keep their
saved values and remain readable.

This release does not offer creating or starting a local Mirage VM. The New Bot
and Edit Bot flows do not list it. Public local APIs reject creating a Bot or
changing an existing Bot to `local_mirage`; local instance create/retry and
fixed-task requests are rejected before an executor can run. Legacy Bot data
is not migrated or deleted, and a VM request never falls back to host execution.

The planned VM location is an authorized RoboServer. Its `server-mvm` profile
is not enabled until a connected server reports and passes capability checks.
The existing RoboServer `crew.v1` endpoint is a text-inference path; it is not
a command or VM execution channel.

## Bot conversation behavior

Bot chats use the Bot's name, role, instructions, and its own room history.
Ordinary messages receive a text reply in that room and do not start Crew tasks
or call Agent tools. A user-approved Agent handoff requires an active model and
SGLang tool-call parser that the app supports; the Agent name, configured
permissions, and model status are shown before an available handoff can run.
When those requirements are missing, the handoff control remains disabled and
the app explains why.

Multi-member Crew tasks and the existing RoboServer text-inference path do not
execute Bot tool scopes. Routines and VM task execution are unavailable in this
release. Fixture tests for the retired local Mirage adapter do not establish
product support or remote VM readiness.
