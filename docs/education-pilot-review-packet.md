# Education pilot review packet — unapproved draft

September 22, 2026. EA-43–46 preparation. This packet is not a procurement promise,
accessibility conformance report, legal opinion, service-level commitment or pilot
authorization. Complete it with school IT, privacy and accessibility reviewers.
Use synthetic staff activity first; collect no student data through this draft.

## Scope and accountable decisions

| Decision | Current state | Required decision owner |
| --- | --- | --- |
| Jurisdiction, ages, subjects and languages | Unconfirmed | Product owner and school |
| Device/OS, local versus server inference | Unconfirmed; existing app remains personal-use | School IT and product owner |
| Administrator/teacher rights and policy recovery | Offline prototype only | Product owner and security reviewer |
| Data roles, permitted inputs, retention and agreements | Unconfirmed | School privacy/legal reviewers |
| Accessibility configurations and acceptance | Automated evidence exists; manual coverage incomplete | Accessibility reviewer and school |
| Pilot start, rollback and expansion authority | No deployment authorized | School and product owner |

## Data inventory and retention worksheet

For each row record exact build, owner, location, purpose, access, retention, deletion
method, crash/backup exposure and validation evidence. "Not audited" is not "none."

| Data | Known starting point | Unresolved evidence |
| --- | --- | --- |
| Prompts/responses | Runtime/browser session path; history contract is not activated | Concurrent tabs, reset, crash dumps, OS swap and provider logging |
| Attachments | Bounded text/PNG request processing | End-to-end clear/cancel, provider behavior and native package parity |
| Operational events | Portable `Haven42-Logs`; bounded event files | Native per-user access and retention policy; future emitter review |
| Support reports | Explicit local export of event metadata | School export access, retention and transfer process |
| Answer-report note | Explicit free text in separate report API | Whether to disable in managed mode; do not call this content-free |
| Browser preferences | Tour state and last section in localStorage | Browser-profile sharing, origin changes and stale tabs |
| Model/runtime files | Local acquisition and caches | Managed ownership, quota, license, updates and removal |
| External requests | Provider, catalog, download, release and research paths | Exact allowlist, request metadata, credentials and observed egress |
| OS/provider/backups | Outside app-only retention claims | School IT configuration and observed native behavior |

## Evidence index for procurement review

Link the [baseline audit](education-baseline-audit.md),
[offline policy prototype](education-policy-foundation.md), and
[evaluation foundation](education-evaluation-foundation.md). Attach exact package
digests, software inventory/license report, signing/provenance results, native
deployment/recovery results, accessibility assessments, model results, known limits
and approval records. Missing evidence stays missing; do not substitute a source
test or unsigned checksum for signed package provenance.

## Incident and vulnerability runbook draft

1. School IT stops the affected pilot operation and preserves only the minimum
   necessary evidence in school-approved storage. Do not paste student content,
   keys or private infrastructure into public issues or this repository.
2. The maintainer receives a sanitized report through the repository's current
   security-reporting process. The school names its privacy contact and decides
   whether any school-specific notification duties apply; no deadlines are invented
   here.
3. Record affected exact versions/configurations, reproduction, observed data flow,
   containment and uncertainty. Distinguish confirmed impact from hypotheses.
4. Reproduce with synthetic data where possible. Repair and validate the affected
   source and package paths; do not silently disable a safety check to resume use.
5. School IT and the designated owner approve restoration or rollback. Verify that
   rollback does not restore unsafe policy or silently erase unrelated user data.
6. Record lessons, tests added and outstanding actions. Response-time promises,
   monitoring ownership and after-hours coverage remain unapproved.

## Accessibility evidence record template

For each evaluated criterion, record the exact requirement/criterion ID and version,
page/control/task, build digest, OS/browser/assistive-technology versions, automated
test, manual method, outcome, limitation, reviewer/date and retest trigger. Use
`not assessed` when evidence is missing. A passing automated check is not a blanket
"supports" statement. This worksheet is not an official VPAT or a conformance claim.

Core manual tasks: open app, navigate welcome/setup, review approval, recover an
error, download/select a model, send/cancel a message, attach/clear content, review
status, start a new task, export diagnostics and close/reopen. Include keyboard,
screen reader, zoom/narrow layout, forced colors and reduced motion. Test actual
packages, not only a development browser.

## Staff-only synthetic pilot measures and rollback criteria

Capture numerator/denominator, configuration and failure details for setup success,
model transition success, response completion/cancellation, recovery, accessible task
completion and grounded-answer quality. Measure data/egress observations and stale
session isolation separately. Do not hide failed configurations in a global average.

Proposed pause triggers: unexpected external data flow; content from another test
session; bypassed school policy; inaccessible core task; unverifiable package; data
loss; or unrecoverable startup/setup. These are proposals until school and owner
approve the pilot protocol. Numerical quality/performance targets need educators
and a defined audience; no arbitrary pass threshold is supplied here.

Before starting, name stop/resume owners and a tested rollback package/configuration.
Record rollback rehearsal results and known limitations. Pilot completion requires
documented school acceptance, not merely a fixed number of successful chats.
