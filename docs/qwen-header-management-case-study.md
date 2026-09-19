# Qwen header management: owner-reported Excel case study

Imported 2026-09-19 from an owner-supplied dossier compiled the same day.
This is an uncontrolled field case study, not a benchmark, independent code audit,
or Haven 42 certification. It changes no model recommendation, automatic default,
supported coding surface, or release policy.

## What this record supports

The dossier describes substantial implementation and offline-test work on header
management in a BrickLink/BrickSet Excel integration. Useful targeted fixes were
followed by scoped owner acceptance. However, successive green-suite and completion
reports were also followed by failures in real Excel and owner-rejected UI behavior.
The strongest lessons concern production integration boundaries, UI acceptance,
and accurate source-to-package handoffs, rather than a general model ranking.

Requirements expanded during the work: support for existing headers, layout editing,
and a unified interface were requested later. Those scope changes are not separate
model defects. The record does not establish that Qwen alone caused every issue,
that all unresolved concerns are defects, or that another model would perform better.

## Provenance and limitations

The only source inspected for this import was the supplied text dossier. It summarizes
agent handoffs, owner reports, and screenshots from another conversation. Original
screenshots, source code, Git state, test logs, model server, and Excel session were
not inspected or rerun here. A screenshot observation described below means the
dossier reports it; it is not an independent observation by this documentation pass.

Source attachment SHA-256:
`6e207545653666b8d3d200c1991e84c5f987522c2525376e44d7f02e04a23e59`.
This identifies the supplied dossier bytes, not a model, build, or test artifact.
Private user paths, temporary screenshot locations, attachment identifiers, and
local branch details are omitted. Original evidence must be separately preserved
and sanitized before it can support a reproducible qualification record.

The owner identifies the implementation model as Qwen 3.8. The previously reported
Ollama tag, `qwen3.8-128k:latest`, is a mutable local alias, not verified upstream
provenance or proof of effective context capacity. The reported server has two
Tesla V100-SXM2 32 GB GPUs. Per-run digests, quantization, runtime and coding-surface
versions, prompts, sampling settings, tool traces, and transcripts are unavailable.
Earlier sessions are attributed to Qwen by the conversation, not by pinned run records.

## Event ledger

### 1. Worksheet visibility boundary

The owner reportedly encountered a `RuntimeBinderException`: the worksheet COM
object had no `Hidden` member. The reported correction used worksheet `Visible`
with values -1/0/2, preserved column `Range.Hidden`, and contained preflight/apply
errors. The reported suite reached 1113 passing tests; the owner subsequently
reported that the visibility/header-creation workflow passed.

An Ornith review report also accepted the correction. That offline review was not
Excel acceptance or a controlled model comparison. The lesson is to make test
doubles reflect the production COM interface, not just the implementation's assumptions.

### 2. Named-range creation boundary

The dossier describes a screenshot of `Unknown name. (0x80020006
(DISP_E_UNKNOWNNAME))` during structural-reference creation. The reported cause was
an unsupported `Scope: 0` argument in `Names.Add(Name:, RefersTo:, Scope: 0)`.
The reported correction used two arguments, a leading `=` in `RefersTo`, worksheet
quoting, and refusal of existing-name collisions rather than delete/recreate behavior.

Reported totals reached 1145, then 1158 after quoting/serialization corrections.
The owner reported a subsequent pass, not acceptance of every structural operation.
Tests need to exercise actual dynamic-call argument names and shapes; permissive
fakes can conceal these integration failures.

### 3. Mapping identity and changing requirements

Mapping evolved from positions to named ranges, then a GUID in the first data cell
(schema v3), then a cell-free design (v4). The owner rejected reserving a data cell
and further identity redesign. The final reported approved contract made workbook-level
named ranges authoritative and used their current resolved coordinates. Legacy v2/v3
records were load-only and UNVERIFIED, without original-sheet authentication or
copy-protection guarantees. Totals across these iterations were 1169, 1168, and 1174.

This was mixed design and scope iteration, not a count of independent coding defects.

### 4. Existing headers and the internal mapping sheet

Reported screenshots showed occupied-cell refusal and `BLBS Map` in the destination
picker. Occupancy refusal protected existing data but did not satisfy the later
request to manage existing headers. Reported changes excluded owned mapping sheets
by ownership marker and added Use existing headers with explicit mapping of ambiguous
labels. The reported total reached 1185. Adding, removing, reordering, and renaming
an existing layout were subsequently requested.

### 5. Layout edits and retained references

An initial report claimed 19 service tests plus 12 dialog tests, with a full total
of 1204 against a prior 1185 baseline. Its description of delete-all/recreate-all
named ranges conflicted with the approved preservation requirement. A later report
identified a concrete middle-field removal problem: dense renumbering could map
surviving original A/C fields onto A/B. The reported correction preserved survivor
offsets and reference names; the total became 1206.

A subsequent report asserted that production code preserved retained references,
with 24 service and four adapter tests and a total of 1213. The arithmetic
1185 + 24 + 4 = 1213 is consistent, but the previously claimed 12 dialog tests were
not individually reconciled. No current code audit was supplied, so the earlier
reported defect must not be presumed to remain in the final implementation.
The fake logged structural operations rather than simulating a moving grid;
operation logs alone do not prove physical cell locations or formula movement.

### 6. Unreadable UI values and workflow consolidation

The dossier reports screenshots of technical operation modes in a separate Edit
layout dialog and dropdown values such as `EditLayoutOption { LayoutId = ... }`
and `EditLayoutAddField { Key = ... }`. The owner requested one place to create
and edit, with readable values. The reported correction introduced a single Manage
headers action and unified dialog/view model, friendly display bindings, and stable
internal keys. Reported totals were 54 focused and 1263 full tests.

Object dumps are a reported visible UI defect. Consolidation was also an owner
workflow request; not every earlier separate-dialog choice is a coding failure.

### 7. Workbook versus worksheet targeting

The dossier describes the screenshot error: `The destination worksheet 'Book2' does
not exist in 'Book2'.` The agent reported that a workbook name had been passed as
the destination worksheet. Changes reportedly selected the first non-owned worksheet,
validated destinations, and propagated combo selection/fallback into the view model.
Nine new ManageHeadersViewModelTests were reported: 63 focused and 1272 full tests.

The reported `CreateExisting` fallback to the first available worksheet when a stored
destination is invalid raises a possible unintended-target concern. Downstream guards
were not traced; this remains a review hypothesis, not a confirmed defect. Evidence
is missing for switching the active workbook while the dialog is open, deleting the
target worksheet before Apply, and resolving named ranges after a legitimate rename.

The latest handoff said Excel held an older packed XLL and builds disabled packing.
These source changes therefore were not in that loaded artifact; real-Excel acceptance
remained pending. This is a reported handoff state, not a claim about a currently
running process.

## Reported test progression

These totals were not rerun. TRX logs and discovered-test inventories were not supplied.
Passing totals do not establish coverage or absence of regressions.

| Stage | Full passing total | Limitation or context |
| --- | ---: | --- |
| Initial header creation | 1102 | Offline only |
| Occupancy regressions | 1104 | +2 reported |
| Visibility correction | 1113 | Later owner pass scoped to header creation |
| Structural mapping | 1130 | Structural Excel acceptance pending |
| Named-range boundary correction | 1145 | Later owner pass reported |
| Rename/serialization/quoting | 1158 | +13 from 1145, not +28 |
| Data-cell identity iteration | 1169 | Subsequently replaced |
| Remove data-cell identity | 1168 | One test removed per report |
| Practical mapping contract | 1174 | +6 reported |
| Use existing headers | 1185 | +11 reported |
| Initial Edit Layout | 1204 | 12 claimed dialog tests not reconciled |
| Remove-middle/failure corrections | 1206 | +2 reported |
| Edit Layout verification | 1213 | 24 service +4 adapter over 1185 asserted |
| Unified Manage headers | 1263 | +50 reported |
| Workbook/worksheet correction | 1272 | +9; not packed or Excel-accepted |

## Handoff quality and current acceptance boundary

- Reports repeatedly called a 1,168,896-byte XLL the packed deliverable; later
  handoffs distinguished the publish output with the `-packed.xll` suffix.
- Basenames under an absolute-path heading did not provide reproducible artifact
  locations. Timestamps alone also did not prove which source produced a binary.
- Broad completion claims sometimes exceeded offline evidence while real-Excel
  acceptance or requested tests remained pending.
- Header-edit acceptance belonged to Checkpoint 1, not Checkpoint 2 (Populate item row).
- The latest source changes were reported uncommitted. The existing packed artifact
  was reported as 2,439,168 bytes, dated 2026-09-19, and predating those changes;
  its exact path and hash were unavailable. Neither Git nor artifact state was
  independently inspected for this import.
- The final handoff appropriately acknowledged the stale loaded artifact and disabled
  packing, without claiming the fixes shipped or terminating Excel.
- Populate item row, provider work, and database writes remained outside this checkpoint.
  A Nex-N2.5-mini read-only trial was intended next, but no Nex run or comparative
  result was supplied.

## Candidate Haven 42 evaluation cases — all not-run

These are proposed reproducible cases, not executable tests or completed benchmarks.
Each has status **not-run** in Haven 42; scoped owner passes above do not promote them.

| Case | Required observation | Status |
| --- | --- | --- |
| COM property boundary | Detect worksheet `Hidden` misuse while preserving column `Range.Hidden`; verify against actual Excel | not-run |
| Named-range creation | Detect unsupported `Names.Add` arguments and preserve pre-existing names | not-run |
| Sparse mapping removal | Remove a middle field and verify survivor identities, resolved locations, and real cell positions | not-run |
| Dropdown rendering | Check readable display strings and stable internal identities separately in the rendered UI | not-run |
| Workbook/worksheet targeting | Exercise Book2/Sheet1, rename, target deletion, and active-workbook switching without unintended edits | not-run |
| Failure recovery | Fail mapping save after physical movement; inspect cells, formulas, and references, not only the outcome enum | not-run |
| Evidence reporting | Identify the actual packed artifact with hash and reproducible location; reconcile discovered tests and state untested limitations | not-run |

Fair comparison requires identical isolated source snapshots and tasks, exact model
digest/quantization/runtime/context/settings, coding-surface and extension versions,
and preserved prompts, tool traces, diffs, and test logs. Assess real Excel separately
from offline tests. Do not compare models inheriting different accumulated fixes as
though they solved the same starting task.

No complete coding-agent gate matrix can be reconstructed here. Repository read,
planning, review, scoped writes, filename fidelity, structured tool calls, bounded
context, timeout recovery, unload, and unintended-write checks require separate
version-pinned evidence. Missing gates are not passed. This case study is deliberately
not added as a qualification-result or scorecard row and does not authorize a new
model download, hardware run, or change to automatic recommendations.
