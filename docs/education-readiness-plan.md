# Education readiness and execution plan

Planning baseline: September 22, 2026, main commit `d5476cd5885f7adf2216f23cb6ad0e570125f82e`.
Status: architecture proposal; the owner has requested implementation planning and
bounded development. The [implementation backlog](education-implementation-backlog.md)
separates autonomous work from design decisions and external evidence. Managed-mode
activation and school deployment are not authorized by this plan. Milestone 30 is
reserved, not registered.

## Outcome and boundaries

Make Haven 42 suitable for a defined, supervised school deployment while keeping
the existing personal-use application and shared Windows/Linux/macOS interface.
There is no single education certificate. Privacy obligations, accessibility,
security, educational suitability, and school procurement need separate evidence.

Working assumption, not an owner decision: US schools, school-managed computers,
teacher-supervised text assistance, initially staff-only with synthetic data.
Jurisdiction, ages, subjects, school partner, and supported deployment configurations
must be confirmed before implementation requirements are frozen. School counsel
or the school's privacy lead determines applicable legal and contractual duties.

First pilot exclusions: real student records, saved conversations, public web
research, unrestricted model downloads, images/audio/video, automated grading,
disciplinary recommendations, student profiling, LMS/roster integration, and a
shared inference server. Student participation is a later separately authorized step.
No implementation, model-default change, hardware run, or compliance claim follows
automatically from approval of this planning document.

## Baseline and evidence gaps

The published [Alpha 2 release](https://github.com/hysel/haven-42/releases/tag/v0.4.0-alpha.2)
has Windows signed, Linux unsigned, and Apple Silicon signed/notarized archives.
Its September 7 publication is not proof of production or education readiness.
The README identifies experimental status and deferred manual accessibility work.

The runtime policy describes a loopback-only UI, bounded attachments, explicit
network approvals, and memory-only conversation handling. These are useful design
inputs, not an independent end-to-end privacy audit. Provider logs, diagnostic
exports, crash dumps, browser state, models, backups, and OS-user separation need
explicit review. Some privacy and roadmap prose describes older behavior; verify
against code and exact packages before promising a property to a school.

The roadmap contains historical claims that Alpha 2 is unpromoted, signing is
inactive, and some Mac work is unavailable. The top-level release status is corrected
in this planning change. Do not mass-close the older technical tasks: separate
publication facts from missing acceptance evidence in EDU-001. The accessibility
statement describes incomplete manual assistive-technology coverage; no conformance
claim is inferred from automated tests or anecdotal successful use.

## Roadmap ownership

| Owner milestone | Education dependency | Scope rule |
| --- | --- | --- |
| M19 packaging baseline | Inventory, checksums, provenance, dependency notices | Reuse historical completed work; new lifecycle work belongs to M22. |
| M20/M26 hardware and models | Hardware fit and pinned model/runtime evidence | Add a separate education-quality axis; do not repeat all GPU soaks by default. |
| M21 assistant capabilities | Learning activities, hints, feedback, uncertainty | No high-stakes student decisions or claims of guaranteed safe answers. |
| M22 UI/lifecycle | Managed policy, accessibility, deployment, diagnostics, rollback | One shared UI; unchanged personal-use defaults. |
| M27 local data | Attachments, isolation, cleanup, optional retention | No persistent history prerequisite for the pilot. |
| M28 web research | School permission and destination controls | Disabled in the first pilot, not silently enabled by ordinary user consent. |
| Proposed M29 localization | Reviewed translations and RTL | Parked branch stays untouched; needed only for languages claimed by a pilot. |
| Proposed M30 education | Requirements, review evidence, procurement and pilot acceptance | Coordinates dependencies without duplicating their implementations. |

Alpha 3 is the proposed integration stage for staff-only foundations. A student
pilot is a separate decision after applicable Beta-level deployment and education
gates pass, not an automatic consequence of a version number. Home releases need
not wait for optional education work. Home Stable does not imply school readiness.

## Architecture to specify before implementation

### Initial requirements matrix

All applicability below is provisional for the proposed US managed-device pilot.
Evidence paths identify starting points, not proof that the full requirement passes.

| Requirement | Data / current evidence | Gap and acceptance evidence | Owner / task | Disposition |
| --- | --- | --- | --- | --- |
| EDU-R01: authorized educational use | Potential prompts, screenshots and education records; `PRIVACY.md` | Confirm ages, jurisdiction, data roles and legal basis with school; review all provider destinations | School privacy lead / EDU-001, EDU-009 | Required; blocked on scope review |
| EDU-R02: school policy enforcement | Configuration, endpoints, model identity; `config/local-web-runtime-policy.json` describes current personal controls | No school-policy enforcement claim; adversarial API/configuration bypass tests required | Security reviewer / EDU-003, EDU-004 | Required |
| EDU-R03: user/session separation | Conversation, attachments, credentials, exports; memory-only policy and M27 boundaries | Trace real writes/provider logs and test two OS users, stale browser sessions and abnormal exit | Maintainer / EDU-005 | Required |
| EDU-R04: accessible core journey | UI content and status; `web/static/accessibility.html` discloses incomplete manual coverage | Record keyboard, screen-reader, zoom and recovery results for exact supported packages | Accessibility reviewer / EDU-007 | Required |
| EDU-R05: appropriate model behavior | Synthetic prompts/results; M26 exact-profile evidence is hardware evidence only | Educator-approved rubric and thresholds, then pinned-model evaluations; no student data during qualification | Educator / EDU-006 | Required |
| EDU-R06: predictable school deployment | Packages, policy, models and logs; published Alpha 2 assets and M22 lifecycle work | Standard-user deployment, offline/proxy, disk quota, interruption, rollback and removal evidence | School IT / EDU-008 | Required |
| EDU-R07: support and incident handling | Sanitized diagnostics and administrative events; `SECURITY.md`, `PRIVACY.md` | Agree retention/access, incident contacts, reviewable support export and school response expectations | Owner + school IT / EDU-009 | Required |
| EDU-R08: no unapproved external data flow | Web queries and provider payloads; M28 and endpoint policy | Test disabled research/catalog paths and allowed local inference with observed network traffic | Security reviewer / EDU-004, EDU-005 | Required |
| EDU-R09: LMS, rosters and server sharing | Identity, enrollment, possible grades and shared requests | Separate architecture and privacy review; no collection for the first pilot | Architect / EDU-012 | Deferred |
| EDU-R10: release claims match evidence | Support matrix, model versions and package digests; release records versus stale roadmap prose | Reconcile each affected claim and record unresolved gaps before pilot acceptance | Maintainer / EDU-001 | Required |

### Proposed design

Use one engine-enforced school policy, provisioned by an authorized administrator.
Define allowed models/endpoints, network features, installation rights, sessions,
retention, update channels, and the subset teachers may change. Browser controls
reflect policy but are not the enforcement boundary. Define precedence, schema
migration, integrity checks, rollback, and an administrator recovery path for
invalid configuration. Do not silently fall back to unrestricted personal mode.

State the threat boundary: a school-managed standard OS account is assumed.
An application cannot prevent a device administrator from installing other tools.
Test direct API requests, browser-state modification, configuration replacement,
environment overrides, and alternative endpoints within the supported threat model.

Keep local inference first. A later school server needs an authenticated encrypted
gateway, tenant/session isolation, quotas, and independent capacity tests. Do not
turn the current loopback UI into a LAN service or expose unauthenticated Ollama.

Separate immutable application files, school-managed configuration, shared read-only
model weights, and per-user writable state. Keep personal portable behavior intact.
Define school-mode folder visibility and permissions explicitly; a common writable
folder is not an acceptable private store for multiple students. Reconcile any
departure from the owner's portable-folder design before implementing it.

Default to no content history, no advertising, no profiling, and no training on
student content. Operational audit events should record policy/admin changes and
stable failure codes, not transcripts. Establish access, retention, deletion,
support-export review, incident response, and provider-side obligations. A child's
click on an approval dialog is not a substitute for required legal authorization.

Model labels must distinguish hardware compatibility, educational task quality,
and school approval for an age band/use. Existing certification remains advisory
for personal use; school restrictions are an explicit managed policy. Evaluate
accuracy, uncertainty, fabricated citations, bias, harmful content, prompt injection,
and useful tutoring with educators. System prompts and content filters are not
security boundaries or guarantees. Define thresholds before collecting results.

## Execution backlog

Sizes are relative engineering effort, not dates: S = bounded documentation or
contract task; M = several components/tests; L = cross-platform integration or
external review. Roles are required owners, not people already assigned.

| ID / batch | Status / classification | Deliverable and milestone | Accountable role | Dependencies | Acceptance / size |
| --- | --- | --- | --- | --- | --- |
| EDU-000 / 0 | Draft prepared; review pending | Release-status correction, roadmap links, this plan | Maintainer | None | Review diff and documentation checks; S |
| EDU-001 / 0 | Open; owner/external input | Requirements matrix, actual data-flow inventory, release/evidence reconciliation | Owner + architect + school privacy lead | EDU-000 | Every claim mapped to code/package evidence or named gap; ages/jurisdiction/use confirmed; M |
| EDU-002 / 0 | Open; prerequisite registration | Coordinate proposed M29 reservation and M30 inventory in ROADMAP, TODO, architecture summary, status config/verifier/tests, closure ledger | Maintainer | EDU-001 and owner approval of milestone registration | Inventory and hostile tests pass without weakening checks; no parked content imported without review; M |
| EDU-003 / 1 | Open; design approval | Versioned managed-policy contract and threat model, M22 | Architect + security reviewer | EDU-001 | Permissions, precedence, tampering, rollback and recovery reviewed; M |
| EDU-004 / 1 | Open; prerequisite design | Backend enforcement and minimal UI reflection, M22 | Implementation maintainer | EDU-003 + implementation approval | No supported policy bypass; personal-mode regressions clean; L |
| EDU-005 / 2 | Open; prerequisite design | Shared-device isolation and provider/log retention boundaries, M27/M22 | Security + implementation maintainer | EDU-003; integration with EDU-004 | A/B user, crash, logout, disk-full and restart tests pass; L |
| EDU-006 / 3 | Open; educator/external input | Age/use-specific rubric, synthetic corpus and pinned-model evaluation, M21/M26 | Educator + evaluation maintainer | EDU-001; separate approval for model/hardware runs | Predeclared thresholds, failures and limitations recorded; M/L |
| EDU-007 / 4 | Open; platform/external evidence | Manual accessibility matrix and accurate conformance report, M22 | Accessibility reviewer | Starts with EDU-001; repeats on EDU-004/005 changes | Core tasks independently usable on every claimed assistive-tech/platform cell; L |
| EDU-008 / 4 | Open; prerequisite implementation | Managed deployment, offline/proxy behavior, update/rollback/removal, M22 | Maintainer + school IT | EDU-004/005 | Exact packages deploy and recover on intended school configurations; L |
| EDU-009 / 4 | Open; school/legal review | Privacy terms, data-processing responsibilities, support/incident procedures, procurement pack | Owner + school privacy/legal/IT leads | EDU-001/005/007/008 | Claims match actual behavior; school reviews applicable obligations; M |
| EDU-010 / 5 | Open; pilot authorization | Staff-only synthetic-data pilot | School IT + educator | EDU-004 through EDU-009 for claimed scope | Predefined usability, quality, reliability, privacy and accessibility criteria met; M |
| EDU-011 / 5 | Open; student authorization | Small supervised student pilot and acceptance report | School owner + privacy lead | EDU-010 plus required authorization | No unresolved release-blocking defect; documented school acceptance before expansion; L |
| EDU-012 / later | Deferred; optional capability | LMS/SSO/rosters, shared server, history, web and additional languages | Owner + architect | Separate demand and design approval | Independent privacy/security/interoperability gates; L |

These are proposal tasks, not new parent checkboxes in the current 45-item closure
ledger. EDU-002 must register them with the corresponding status checks before
claiming registered milestone progress or closure; the existing ledger does not
cover this proposal. Owner-approved offline foundations are tracked separately in
the implementation backlog and do not authorize managed-mode integration. Do not
alter the fixed 1–28 or 45-item assertions just to make an incomplete registration
pass. No task is complete merely because its specification exists.

For EDU-001, produce a matrix with: requirement ID, applicability, data involved,
current evidence, gap, owner, milestone, test/evidence ID, acceptance criterion,
disposition (required/optional/deferred/blocked), and reviewer decision. Unresolved
applicability is blocked for the affected student deployment, not guessed.

## Validation and promotion

Per engineering change: focused unit/contract tests, Fast tier, protected-string
checks for changed documentation, and relevant browser tests. Before a batch is
committed: Full on the exact staged tree, privacy review, documentation consistency,
and wiki synchronization where mapped. Required CI must pass on the current PR
head. Apply the standing Merge/CI process; no bypass or new failure baseline.

Add hostile tests for cross-user leakage, policy bypass, disallowed egress, stale
sessions, prompt-injected requests, invalid policies, unauthorized model installs,
interrupted operations, failed rollback and unsafe support exports. Include exact
packaged accessibility and lifecycle tests, not source-only success. Begin with
synthetic data. Record model/runtime/digest and deployment identity without private
infrastructure details. Hardware smoke tests follow existing risk-based selection;
backend/driver/model changes trigger affected qualification, not universal reruns.

Stop the affected track on a genuine test regression, unresolved privacy exposure,
policy contradiction, or repository safety-gate conflict. Continue unrelated planning
only if safe. Legal ambiguity blocks the affected deployment, and an unreviewed
language/platform is excluded from support rather than counted as passed.

## Reference framework and decisions still needed

- [FERPA provider guidance](https://studentprivacy.ed.gov/resources/responsibilities-third-party-service-providers-under-ferpa): assess school/vendor responsibilities and applicable agreements; do not call local-only operation an exemption.
- [FTC COPPA guidance](https://www.ftc.gov/business-guidance/resources/complying-coppa-frequently-asked-questions): review applicability and the revised rule with the school's privacy/legal reviewer, including external services and children under 13.
- [W3C WCAG 2.2](https://www.w3.org/TR/WCAG22/): proposed engineering target AA; map applicable legal/procurement obligations separately, including [ADA Title II web guidance](https://www.ada.gov/resources/2024-03-08-web-rule/).
- [ITI VPAT](https://www.itic.org/policy/accessibility/vpat): an accurate Accessibility Conformance Report is disclosure, not certification.
- [1EdTech standards](https://www.1edtech.org/specifications): optional LTI/OneRoster work follows school demand and separately reviewed data flows.

Before requirements freeze, the owner must select audience/age bands, jurisdiction,
pilot partner, subjects, languages, and managed device scope. School reviewers must
decide applicable state/privacy/filtering/procurement duties and acceptable data use.
Before runtime integration, approve the managed-policy and storage designs. Before any
student pilot, approve the exact deployment and authorization process. No calendar
or school-ready date is promised before these dependencies and staffing are known.
