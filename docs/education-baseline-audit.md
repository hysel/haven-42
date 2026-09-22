# Education baseline audit — first implementation batch

September 22, 2026. Source baseline: `d5476cd5885f7adf2216f23cb6ad0e570125f82e`.
This is a partial code-referenced inventory for EA-01/02/03, not a completed
privacy audit, school-policy implementation, or review of every open roadmap task.

## Confirmed distinctions that affect execution

| Finding | Evidence inspected | Execution consequence |
| --- | --- | --- |
| Alpha 2 is published, including signed Windows and signed/notarized Apple Silicon assets | GitHub release `v0.4.0-alpha.2`, published September 7, 2026; current README | Treat acquisition of those particular signing results as historical, not new work. Do not close installer, upgrade or accessibility tasks from publication alone. |
| The current UI is the loopback browser/PyInstaller surface | ROADMAP M22, `web/server.py`, portable package contract | Old Tauri/npm/Cargo work is not a prerequisite for school policy on this surface. Scope disposition still needs review; do not erase its historical findings. |
| Application update and managed-runtime update are different mechanisms | `config/core-update-lifecycle-contract.json` says simulation-only/runtimeAdmitted=false; `web/server.py` imports and calls `software_update_service.py` and `managed_runtime_update.py` | Avoid declaring all updates absent or all rollback complete. Audit component and application paths independently. |
| Persistent conversation history is not admitted by its contract | `config/conversation-history-contract.json` has simulation-only status and runtimeAdmitted=false | No need to build a student-history database for the first pilot; verify actual session cleanup instead. |
| Some data is intentionally persisted despite memory-only chat | `scripts/diagnostic_logging.py` writes events, session marker and explicit support reports; `web/static/app.js` stores tour/last-section preferences | Privacy inventory must distinguish conversation content from operational data; blanket no-writes claims would be inaccurate. |
| No school-policy control was identified in the scoped search | Search of scripts/web/config for school, education and managed-policy concepts; runtime policy inspection | Design the authority boundary before enabling managed mode; this scoped search is not proof of absence throughout every code path. |

## Initial data-flow inventory

Line locations refer to the inspected baseline and may move with later edits.

| Surface | Code anchor | Data/effect | Follow-up evidence needed |
| --- | --- | --- | --- |
| Local HTTP application | `web/server.py`, `do_GET` / `do_POST` around lines 4264/4325 | Dispatches user requests to engine state and operations | Enumerate every route, session authority, reset path and external effect; test stale tabs and direct API access. |
| Diagnostics | `scripts/diagnostic_logging.py`, `DiagnosticLogger` at line 67 and `_write_event` at line 176 | Creates owned log directory, active-session marker and bounded event files | Review every emitter's schema; inject sensitive sentinels; validate native ACLs rather than inferring Windows isolation from POSIX modes. |
| Support export | Same file, `save_support_report` at line 255; server call around line 3997 | Creates local JSON under reports with bounded inventory and unsafe-entry checks | Confirm no sensitive content and test disk-full, permissions, symlink/reparse and existing-report edge cases. No automatic upload is implied. |
| Browser preferences | `web/static/app.js` around lines 289/311 and 739/751 | Persists tour state and last section in localStorage | Verify allowed fields and origin/session behavior; do not describe all browser state as memory-only. |
| Runtime release discovery | `scripts/software_update_service.py`, `_read_official_release` line 60 | Explicit HTTP request for official release information | Trace caller approval, network metadata and denied school-mode behavior. |
| Runtime acquisition | Same file, `download_official_asset` line 172 | Creates parent directories and exclusively writes downloaded bytes | Test consent, identity/digest validation, destination ownership, partial file cleanup and capacity recovery. |
| Managed runtime activation | `scripts/managed_runtime_update.py`, `ManagedRuntimeUpdateCoordinator` line 59 | Component-specific selection/activation behavior | Inspect full lifecycle and rollback evidence separately from the simulation-only core updater. |
| Attachments | `config/document-context-policy.json` and server validators | Explicit bounded text/PNG context; no general folder access granted by this contract | Trace bytes through provider payload, clear/cancel paths and logs; inspect external provider retention separately. |
| Provider processes and OS | Separately operated inference runtime, browser, crash handling and backups | Potential retention outside Haven's own conversation state | Native observation and school IT policy required; no end-to-end deletion or memory-zeroization guarantee from app source alone. |

## CI correction associated with PR 189

PR 189 passed all nine required checks and merged. The main push failed only in
the GitHub attestation persistence step because the repository is user-owned and
private. Source: run `35447996806`, job **Attest unsigned development artifacts**.

The separate `fix/private-repository-attestation` change keeps native artifact verification on every applicable main push,
attempts GitHub attestation only when public, and records unavailable/no attestation
for private mode. It does not change repository visibility or required PR checks,
does not claim signed provenance, and does not satisfy release/updater signature
requirements. Genuine errors are not converted to success with continue-on-error.
This is availability handling, not an alternative signing implementation. The
education PR does not include this workflow change.

That branch's static policy covers visibility guards, unavailable disclosure, no
error suppression and unconditional verification with hostile mutations. Local tests
do not establish post-merge hosted success: that must be checked after an approved
merge. The old run remains failed and must not be described as repaired retroactively.

## EA-04 — requirement-to-test starting map

This map covers the ten planning requirements, not every implementation branch.
Test presence is distinct from native execution and external acceptance. Full-suite
results are recorded in the implementation backlog; this table does not inherit a
passing result for a different build, OS or assistive technology.

| Requirement | Existing/local checks to reuse | Education acceptance still missing |
| --- | --- | --- |
| R01 authorized educational use | No automated test can grant school authorization | Audience/jurisdiction, school privacy/legal review and approved data roles |
| R02 school policy | `test-education-policy.py`: closed schema, scope and no execution authority | Trusted policy loading and backend enforcement are not implemented |
| R03 separation | `test-diagnostic-logging.py`, `test-haven42-web.py`, `test-conversation-history-foundation.py` | Two real OS users, stale tabs, policy/session rotation, crashes and provider retention |
| R04 accessibility | `test-haven42-web-browser.mjs`: semantic/focus/keyboard and layout checks; accessibility limitation assertions | Exact native package/screen-reader/zoom assessment and school acceptance |
| R05 model behavior | `test-education-evaluation.py`: synthetic structural/citation checks with human review pending | Educator-approved rubric, pinned live runs and actual quality/safety assessment |
| R06 deployment | `test-windows-user-paths.py`, `test-windows-alpha-setup.py`, `test-linux-alpha-setup.py`, `test-macos-installed-ollama.py`, `test-managed-runtime-update.py` | Managed standard-user deployment, proxy/offline/quota and rollback rehearsal on school configurations |
| R07 support | `test-diagnostic-logging.py`: bounds, ownership, export, failure recovery and synthetic sensitive sentinel | School access/retention, response ownership and approved operational commitments |
| R08 outbound flow | `test-web-research-runtime.py`, `test-offline-web-research-boundary.py`, `test-software-update-service.py` | Managed-mode deny enforcement and observed whole-package/provider egress |
| R09 shared/LMS services | Deferred; no school acceptance inferred from local-web tests | Separate architecture, authentication, isolation and privacy review before implementation |
| R10 evidence claims | `test-project-status-consistency.py`, `test-roadmap-closure-ledger.py`, package/provenance checks | Full stale-claim reconciliation and exact pilot package/evidence review |

The map intentionally does not mark R01–R10 passed. R09 is deferred; other rows
have specific unimplemented, native or human-review gaps.

## Next bounded work

### EA-41 — parked localization work, inspected without merging

Inspected commit `3b494ebc7e3181c91c942959ee1db902baac4dcf` on the locally fetched
`origin/planning/milestone-29-and-ram-assisted-inference` reference. Its six-file
change adds M29 planning/status registration, RAM-assisted inference planning,
additional provider plans and Hermes qualification tasks. It adds no translation
catalog or runtime locale implementation. The branch and its unique work remain
untouched. This is an inspection of that pinned commit, not a live branch-sync claim.

The M29 proposal separates interface language from model-language evidence, requires
data-only catalogs, English fallback, logical CSS/bidirectional isolation, reviewed
translations and exact accessibility/package evidence. These are compatible starting
points for an education locale design, not approval to import the branch wholesale.
Its status verifier expands hard-coded 1–28 coverage to 1–29; education registration
must be coordinated rather than merging those older expectations into current main.
Its unrelated runtime/default proposals also require their own current evidence review.

Current inspected surfaces are still English-oriented: `web/static/index.html` has
`lang="en"`; `app.js` contains inline status/error strings and template fragments;
`styles.css` uses physical left/right spacing, borders and text alignment. Locale-
sensitive lowercasing is also used for technical identifiers and file suffixes in
`app.js`, which needs review separately from human-language formatting. No RTL or
non-English support is inferred. A complete message-key inventory, pseudo-locales,
logical-property migration and native-language assessment remain future work.

### Additional findings from session and report tracing

`POST /api/alpha/session-reset` currently resets token counters, not authentication
or all server state. The New task browser handler separately unloads the model,
clears research and resets browser task state. The application's CSRF token is
created for the server lifetime. This is a personal-use task reset, not a proven
shared-device student logout. School-mode session rotation and concurrent-tab
behavior require an explicit design; no reset behavior was changed in this audit.

`save_answer_report` intentionally stores a user-supplied tester note. The ordinary
support report contains only event metadata, but saying all exports contain no user
text would be inaccurate. Event codes accept a bounded uppercase syntax rather than
a fixed enum; current literal server emitters are tested, but this alone is not proof
that arbitrary future callers cannot encode content. These are school-policy review
items, not authorization to remove existing features.

EA-16 reproduced a failed report write leaving a partial file. The shared support/
answer-report writer now serializes and bounds before creating a file, uses exclusive
creation, and cleans up its own unchanged file on write failure or interruption.
Existing files are preserved on collision. Tests cover disk-full, interruption,
recovery, bounds and stream-open failure. This does not promise cleanup after power
loss, forced process termination, hostile concurrent directory replacement, or an
OS refusal to delete the file. No existing user reports are deleted by this change.

EA-07/08/09 have an [offline policy foundation](education-policy-foundation.md).
It is intentionally unintegrated and grants no execution permission.

Finish the route/effect inventory and the remaining open-task dispositions; review
the offline school-policy prototype before any runtime integration. Record school-specific
choices separately. No student data, new model acquisition, production machine
change or release promotion occurred during this audit.
