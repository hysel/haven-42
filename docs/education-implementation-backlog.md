# Education-aligned implementation backlog

Baseline: September 22, 2026; main `d5476cd5885f7adf2216f23cb6ad0e570125f82e`
plus the local education planning draft. This is the work breakdown for
[EDU-001 through EDU-012](education-readiness-plan.md#execution-backlog), not a
second roadmap or a claim that its tasks are already implemented.

The owner requested implementation and a list of independently executable work.
Local analysis, offline fixtures and shared-foundation development may proceed
within the established design. New managed-mode behavior still needs the design
decisions below. No public release, self-merge, signing, school deployment, new
hardware campaign or student-data collection is authorized by this document.

## Classes and decisions

- A: autonomous local work after dependencies; audit existing behavior first and
  extend rather than duplicate it. Discovery of a genuine blocker still stops it.
- D: implementation can proceed after an owner decision; design and effect-free
  fixtures can be prepared first.
- X: external evidence or human judgment required; I can prepare and assist but
  cannot independently declare the task complete.

One-time decisions: D1 selects ages/jurisdiction/subjects/languages; D2 selects
pilot devices and local versus server deployment; D3 approves coordinated M29
reservation/M30 registration; D4 approves managed-policy authority, role delegation,
storage permissions and classroom behavior; D5 sets commit/push/PR/merge cadence.
No standing self-merge approval is inferred for this new workstream. Model/hardware
runs, signing, paid services and student deployment retain separate authorization.

All 48 tasks below started open. Each row gives the completion evidence, not merely
an activity. Keep source implementation, local validation, native/package validation,
and external acceptance as separate statuses.

## Current local progress

EA-01, EA-02 and EA-03 are in progress: the
[first baseline audit](education-baseline-audit.md) records inspected code paths,
release distinctions and remaining evidence. None is complete; the full 45-task
disposition and route-by-route data-flow review remain open.

| Tasks | Local progress | Remaining boundary |
| --- | --- | --- |
| EA-07/08 | Closed in-memory policy prototype and adversarial unit tests implemented | Unintegrated; no school authority or execution permission |
| EA-09 | Threat/recovery review drafted in `education-policy-foundation.md` | Role, storage and session design need approval |
| EA-15/16 | Report sentinel tests and reproduced partial-write cleanup fix | Broader emitter, crash, native permissions and two-session audit remain open |
| EA-25–28 | Eight synthetic evaluation fixtures and structural checker implemented | Educator thresholds, broader challenge coverage and live pinned-model evidence absent |
| EA-41 | Parked localization commit inspected; initial English/RTL risks recorded without merging | Complete message inventory and locale implementation await separate work/design |
| EA-43–46 | `education-pilot-review-packet.md` contains review, incident, accessibility and staff-pilot drafts | School/owner review and actual assessment still required |

No roadmap milestone is closed by these foundations. The owner approved separate
commits and PRs for the education batch and PR 189 CI correction on September 22;
merging is not authorized. No student pilot or managed runtime integration has
started. Tests are recorded per batch below rather than inherited from an earlier
tree. The CI correction is maintained separately on `fix/private-repository-attestation`.

### Local batch validation log

- Prior CI/planning tree: Full 123 passed, zero skipped; wiki 413 mappings/17 links.
- Foundation batch: focused policy and education-evaluation tests pass (four test
  methods each, including subcases); diagnostics passes existing checks plus failed-
  export cleanup and sensitive-sentinel cases. A Fast run rejected a literal fake
  credential URL in the policy fixture; the fixture now constructs that synthetic
  input at runtime without changing privacy policy. Full revalidation passed:
  123 executed, zero skipped, zero failures (340.31 seconds), including privacy
  and the headless setup flow. Wiki synchronization passed 413 mappings/17 links.
  This is local validation, not hosted CI, a staged-tree receipt or package promotion.

## Wave 1 — Reconcile status and establish the implementation baseline

Parent EDU-001/002; M22/M26/M27/M28/M30. Start now; no school deployment needed.

| ID | Class | Task and completion evidence |
| --- | --- | --- |
| EA-01 | A | Reconcile all 45 existing open parent tasks with source, releases and evidence; produce a claim-to-evidence map with open/superseded/partial/uncertain dispositions. |
| EA-02 | A | Separate PyInstaller lifecycle work from old Tauri/npm/Cargo assumptions; identify scope conflicts without reinstating an abandoned stack. |
| EA-03 | A | Trace data reads, writes, retention and egress through app, browser, provider and support export; record code locations and unverified external behavior. |
| EA-04 | A | Map education requirements to named tests and exact evidence; every missing check stays absent/not-run rather than presumed covered. |
| EA-05 | A | Design milestone registration that represents reserved/proposed IDs explicitly; hostile fixtures reject missing, duplicate, unknown and falsely completed entries. |
| EA-06 | D | After D3, update roadmap, TODO, architecture summary, status config/verifier/tests and closure ledger together; preserve strict coverage and do not import the parked branch wholesale. |

## Wave 2 — Managed policy foundation

Parent EDU-003/004; M22/M30. Contract work follows EA-03; integration needs D1,
D2 and D4. Personal-use behavior and existing visual design stay unchanged.

| ID | Class | Task and completion evidence |
| --- | --- | --- |
| EA-07 | A | Specify a closed versioned school-policy schema; unknown fields, invalid combinations and version mismatch have deterministic outcomes. |
| EA-08 | A | Implement an effect-free evaluator and fixtures for models, endpoints, downloads, attachments and research; evaluator grants no machine effects. |
| EA-09 | A | Threat-model administrator/teacher delegation, policy storage and recovery; document the standard-OS-user boundary and limits against local administrators. |
| EA-10 | D | After D4, enforce policy at backend operations; direct API calls, browser edits, stale approvals and environment overrides cannot bypass it. |
| EA-11 | D | After D4, enforce approved model identities/endpoints and installation rights; hardware recommendations and personal-mode defaults do not silently change. |
| EA-12 | D | After D4, show accessible managed-policy state and administrator recovery; invalid policy must not silently become unrestricted mode or a dead welcome screen. |

## Wave 3 — Shared-device privacy and reliable lifecycle

Parent EDU-005; M22/M27. Fixtures begin with EA-03; storage integration needs EA-09/D4.

| ID | Class | Task and completion evidence |
| --- | --- | --- |
| EA-13 | A | Create two-session synthetic sentinel tests for reset, reload, cancel, provider switch and shutdown; no cross-session content appears. |
| EA-14 | A | Audit browser storage and stale-tab authority; expired sessions cannot replay effect approvals or resurrect cleared content. |
| EA-15 | A | Add sensitive-sentinel diagnostics/support-export tests; prompts, attachments, credentials and identifying paths never enter allowed output fields. |
| EA-16 | A | Add crash, interrupted-write and disk-full fixtures; recovery preserves user files, gives actionable errors and never reports false success. |
| EA-17 | D | After D4, implement managed configuration/per-user state separation and timeout behavior; preserve portable personal mode and accessible warning/recovery. |
| EA-18 | X | Validate real standard-user permissions, two OS users and provider-side retention on authorized native hosts; mocks alone do not close the requirement. |

## Wave 4 — Accessible core user journeys

Parent EDU-007; M22. Start against existing behavior; policy-specific cases follow
EA-12. Fix reproduced design regressions, not unsolicited visual redesigns.

| ID | Class | Task and completion evidence |
| --- | --- | --- |
| EA-19 | A | Expand welcome/setup tests for fresh, existing, newer-runtime, offline and interrupted installations; no dead-end approval or contradictory detection. |
| EA-20 | A | Cover model download/select/chat transitions, cancellation and retry; progress is model-specific and navigation follows the approved flow. |
| EA-21 | A | Extend semantic, keyboard, modal and focus-return tests; all core controls remain named and reachable without a pointer. |
| EA-22 | A | Extend narrow-screen, zoom, long-label, forced-color and reduced-motion regressions; core actions never become obscured or unreachable. |
| EA-23 | A | Test bounded progress announcements and create version-specific manual assistive-technology scripts; unrun configurations remain not-run. |
| EA-24 | X | Run manual screen-reader/keyboard reviews on the claimed native package matrix and report limitations honestly; automation does not replace these results. |

## Wave 5 — Education model evaluation, not more generic GPU testing

Parent EDU-006; M21/M26/M30. Harness work is local; D1 and educators set intended
use. Live inference/downloads still need explicit hardware authorization.

| ID | Class | Task and completion evidence |
| --- | --- | --- |
| EA-25 | A | Build synthetic reading, explanation, summarization, numeracy and introductory-coding fixtures; no student records or personal identifiers. |
| EA-26 | A | Define education result schema separating hardware fit, task quality, age/use scope and school approval; pin model/runtime/digest. |
| EA-27 | A | Build deterministic output/citation checks plus human review queue; do not substitute format checks for educational correctness. |
| EA-28 | A | Add hallucination, prompt-injection, harmful-content and bias challenge cases; record residual risks and render failed/missing evidence visibly. |
| EA-29 | D | After D1/D4, implement optional teacher-selected hints-first behavior; it is learning guidance, not the security boundary or a personal-mode default. |
| EA-30 | X | Obtain educator-reviewed thresholds before running approved pinned-model evaluations; report failures and do not automatically change model recommendations. |

## Wave 6 — Managed deployment and release recovery

Parent EDU-008; M19 baseline/M22. Audit existing implementations before extending
them. Provisioning depends on D2/D4; update activation needs separate trust-design review.

| ID | Class | Task and completion evidence |
| --- | --- | --- |
| EA-31 | A | Audit package contents, dependency licenses and provenance; reject source-tree leakage, private files and undeclared host-derived binaries. |
| EA-32 | A | Create proxy/offline/read-only-folder/low-disk installation fixtures; errors recover without unsafe path or transport fallbacks. |
| EA-33 | A | Specify an offline model-distribution manifest with digest, size, license and ownership; validate fixtures without model acquisition. |
| EA-34 | A | Expand update/rollback simulation for failed health, interrupted staging and stale manifests; no updater activated by passing simulations. |
| EA-35 | D | After provisioning/trust-design approval, implement managed installation and actual verification/recovery incrementally; checksums alone must not masquerade as authenticated provenance. |
| EA-36 | X | Run authorized exact native lifecycle/signing tests and school-IT deployment rehearsal; no platform support inferred from another platform. |

## Wave 7 — Existing capability boundaries and later foundations

Parent EDU-005/012; M27/M28/proposed M29. Complex parsing, research and new locales
remain outside the initial student-pilot scope unless separately approved.

| ID | Class | Task and completion evidence |
| --- | --- | --- |
| EA-37 | A | Audit attachment type/size/content checks across browser/backend/package and extend inert retrieval/source-accounting fixtures; enable no new parser or persistent index. |
| EA-38 | A | Inventory missing PDF/Office isolation and hostile-corpus evidence per OS; define executable acceptance fixtures without acquiring unreviewed files. |
| EA-39 | X | Validate native parser isolation and approved non-synthetic hostile inputs; source-only or synthetic evidence cannot close package admission. |
| EA-40 | A | Test that school-disabled research/catalog features generate no egress using controlled endpoints; preserve approved research behavior in personal mode. |
| EA-41 | A | Review parked localization work and inventory messages/RTL risks without merging it; preserve unique work and document any conflicts. |
| EA-42 | D | After D3 and locale-design approval, implement data-only catalogs, safe English fallback and RTL foundations; supported translations still require native-language review. |

## Wave 8 — School acceptance and operational readiness

Parent EDU-009/010/011; M30. Templates start now. Commitments and pilots depend on
school participation and the preceding applicable technical gates.

| ID | Class | Task and completion evidence |
| --- | --- | --- |
| EA-43 | A | Draft a data-inventory/retention/procurement packet linking every claim to evidence or a named gap; do not invent legal approval. |
| EA-44 | A | Draft incident response, vulnerability handling and school IT runbooks; name roles without promising unapproved service levels. |
| EA-45 | A | Prepare an accessibility conformance-report evidence structure; no supports claim without matching assessment results. |
| EA-46 | A | Define staff-pilot measures and rollback criteria for setup, quality, privacy, accessibility and reliability before collecting results. |
| EA-47 | X | Obtain school privacy/legal review and deployment authorization for the selected jurisdiction, ages, data roles and agreements. |
| EA-48 | X | Run staff-only synthetic pilot first, then separately authorized student pilot; documented school acceptance precedes expansion. |

## Sequence and milestone closure

There are 33 autonomous, 8 decision-dependent and 7 external-evidence tasks.
Dependencies still apply; these counts are not a concurrency or completion promise.

Start EA-01 through EA-05, then policy contracts EA-07 through EA-09. In independent
batches advance privacy fixtures EA-13 through EA-16, current UI checks EA-19 through
EA-23, and package/recovery fixtures EA-31 through EA-34. Build model evaluation
fixtures EA-25 through EA-28 while awaiting educator/hardware decisions. Integrate
managed behavior only after its design review; follow with native tests and pilots.

M22 is the highest-value engineering target, but its entire updater/installer and
composition scope cannot be closed by this education subset. M27 gains bounded
privacy/attachment improvements without pretending PDF/Office/history are complete.
M28 can progress through parity and policy-disable tests without enabling web use
for students. M26 reuses exact hardware evidence and adds separate education quality
results. M29 remains parked until approved; M30 requires external acceptance.

Do not reopen completed M1–10 or M12–21 merely to increase activity. M11 coding/editor
expansion, M23–25 media, RAM-assisted inference, broad GPU retesting, saved student
history, shared servers and LMS/rosters are lower priority/deferred for this pilot.
Deferred is not complete. Preserve existing roadmap scope and explicitly resolve
obsolete tasks instead of deleting inconvenient acceptance criteria.

## Batch process and reporting

Use small cohesive implementation batches, typically 3–5 related tasks. Run focused
and Fast checks while developing, named protected-string tests for documentation,
and appropriate browser checks for UI changes. Full validates the exact staged tree
before commit; normal security/privacy hooks and current-head CI remain required.
The last observed Full baseline was 123 passing/0 skipped; adding tests is allowed,
but explain the count change and never absorb a failure into a new baseline.

Record task ID, status, files/commit, tests/results, evidence link, unresolved decision
and parent milestone effect. Distinguish implementation, validation and deployment
acceptance. Stop the affected track on genuine test regression, privacy uncertainty,
ambiguous product meaning or a safety-gate conflict; continue independent safe work.
Do not repeatedly build release artifacts for unchanged prose, weaken CI, or repeat
all GPU qualification. Publish wiki first only when generated content changes.

## Investigated CI blocker — separate from education implementation

PR #189 merged on September 19 with all nine required PR checks passing. Post-merge
Validate Pack run `35447996806` failed in **Attest unsigned archive build provenance**:

> Failed to persist attestation: Feature not available for user-owned private repositories.

`.github/workflows/validate-pack.yml` runs that job only on pushes to main, not PRs.
It verifies three native artifact sets before trying GitHub attestation storage.
This explains the green PR followed by a failed main workflow. The error is not an
artifact-storage quota error or evidence of a test regression. No retry was made.
Deciding an alternative provenance publication route or changing feature eligibility
is a separate infrastructure decision; do not make the repository public, add a
fake passing attestation, or silently weaken release verification to hide the error.
