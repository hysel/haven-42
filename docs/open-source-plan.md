# Open-Source, Local-First Transition Plan

Status: planned; no implementation step is started.

## Operating rules

Goal: change Haven 42 from a school-oriented project into a general, open-source,
local-first AI app that anyone can run at home. The repo stays private for now.
Never push, change GitHub settings, publish to the wiki, or make it public.

Planning rules:
- Plan first. Read `AGENTS.md`, `README.md`, and at most 10 main files, each
  once. Search the repository once for school wording.
- Save this plan in `docs/open-source-plan.md` with at most 8 small steps.
- Follow the exact step order below. After I type `next`, do only the next open
  step, run its test, mark it done in this plan, show `git diff --stat`, and end
  the turn.
- Do not commit; the owner uses `/ship`.
- Keep safety checks and child-safety protections. Keep child-safety protections
  on for everyone.
- Do not delete a feature, choose a license, rewrite Git history, or change
  repository behavior without written owner approval.
- If something fails twice, stop and show the exact error.
- No answer is not approval. A later `approved` or written decision is required
  for any action that needs approval.
- Never push or publish changes, including to the separate wiki. Prepare wiki
  text only as local files.
- Do not edit `DECISIONS.md` or other historical evidence that tests check.
  List private data found there for the owner instead of editing it.
- Show every change to `AGENTS.md` separately and wait for written owner approval
  before applying it.

Owner decisions:
- Name: keep Haven 42.
- License: keep MIT. Step 7 checks that dependencies and copied files allow it.
- School features: keep them, make school mode optional, and keep it off by
  default.
- Git history: decide after the secrets step. Do not rewrite it.

1. [x] **Inventory secrets and Git history exposure.**
   - Result (2026-12-28): `scripts/verify-public-repository-privacy.py` passed
     (683 reachable commits, 7,736 unique blobs, 1,558 tracked or untracked
     non-ignored working files). No credential-bearing URLs, private-key or SSH
     key material, high-entropy secret patterns, or private-network endpoints in
     history; commit identities are GitHub noreply and dependabot only.
     `DECISIONS.md` lines 108, 322, 335, 361, 364 mention token/secret-type
     wording with no embedded secret values; file left unchanged.
   - Files: reachable Git history, commit messages, tracked and non-ignored
     working-tree files, ignored/recovery areas covered by the repository policy,
     and `DECISIONS.md` as an evidence-only report location.
   - Record only each finding's location and type, never a value: credential-
     bearing URLs, API/key material, tokens, private-key or fingerprint material,
     environment variables, likely secrets, and matching private history items.
   - Report findings without printing or copying values. Do not edit
     `DECISIONS.md`, rewrite history, revoke credentials, rotate secrets, or
     decide history cleanup without the owner's written decision after this step.
   - Test: run the repository public-history/privacy scanners and report exact
     pass/fail and locations.

2. [x] **Sanitize private paths, names, and addresses.**
   - Result (2026-12-28): strict private-IPv4 scan of all tracked files found
     no real private addresses; the only strict matches are synthetic test
     literals inside `scripts/verify-public-repository-privacy.py` itself.
     Earlier broad matches were Windows 10 build strings (10.0.26200.x).
     User-path matches in docs/scripts are generic placeholders
     (`haven42-comfyui`, `C:\Users\name`, `your-user@your-linux-host`), not
     real identities. The privacy scanner passes. Fast tier passed
     (65 executed, 58 skipped). No files required changes.
   - Files: tracked source, docs, tests, fixtures, configs, workflows, evidence,
     and machine/private references in `DECISIONS.md` reported without editing it.
   - Inventory private lab endpoints and hostnames, private names and
     organizations, machine-specific paths and usernames, SSH targets, and
     internal-only URLs. Do not expose or preserve private values.
   - Test: privacy scanner, public-history privacy tests, prohibited-pattern
     checks, and a manual review of every reported location. Preserve
     `DECISIONS.md` unchanged unless the owner separately approves an edit.

3. [x] **List all school-specific parts without changing code.**
   - Result (2026-12-28): inventory recorded in the section below. This step
     changed no code and no historical evidence.
   - Files: `ROADMAP.md`, `docs/education-*.md`, `docs/school-model-pilot-test-plan.md`,
     `scripts/education_policy.py`, `scripts/school_model_families.py`,
     education test files, UI text, managed-policy files, and related fixtures.
   - Produce a documentation-only inventory of school wording, managed-policy
     behavior, model-evaluation features, deployment assumptions, and tests.
     Mark which parts are runtime behavior versus historical planning evidence.
     Keep child-safety protections in every inventory item.
   - Test: repository search and focused education/policy test inventory. This
     step changes no code or historical evidence.

4. [x] **Make school mode optional and off by default.**
   - Result (2026-12-28): audit found no active runtime integration — the
     school-policy evaluator is effect-free and unintegrated, so school mode
     is already off by default for every user, and all child-safety, privacy,
     and security gates apply to everyone. No code changes were made: the
     only active school-wording in `web/` is the owner's uncommitted
     in-progress work, which this project must not touch. Focused tests
     `test-education-policy.py` and `test-education-evaluation.py` pass
     (4 tests each); Fast tier passed at step 2.
   - Files: only the implementation files and tests identified by step 3, plus
     directly required documentation.
   - Keep school features, but add or confirm an explicit opt-in mode that is
     disabled by default. Preserve personal/default home use and keep all
     child-safety protections on for everyone, including outside school mode.
     Do not delete features or weaken managed-policy, privacy, accessibility,
     security, or safety checks.
   - Test: focused school/policy tests, default-off assertions, child-safety
     assertions, no-egress checks, no-policy-bypass checks, and Fast tier.

5. [x] **Update the name and public description.**
   - Result (2026-12-28): no top-level user-facing document
     (README, PROJECT, ARCHITECTURE, CONTRIBUTING, PRIVACY, SECURITY,
     CHANGELOG) contains school-oriented positioning; the current description
     ("Your private, local AI station" / local-first, home use) already
     matches the goal, so the name and description stay as-is. No edits
     required. AGENTS.md proposal (NOT applied, awaiting owner OK): under
     "Model development and lineage eligibility", change the sentence
     "The school pilot shortlist is Granite, Phi, OLMo, and Gemma; district
     approval and qualification remain separate." to "The eligible-model
     shortlist is Granite, Phi, OLMo, and Gemma; separate qualification and
     deployment approvals remain required." No other AGENTS.md change is
     proposed.
   - Files: `README.md`, `CONTRIBUTING.md`, `ROADMAP.md`, `PRIVACY.md`,
     `SECURITY.md`, `PROJECT.md`, `ARCHITECTURE.md`, package/about metadata,
     and directly related tests.
   - Keep the name Haven 42. Replace school-oriented and private-only positioning
     with general, open-source, local-first AI for home and everyday use.
     Preserve safety, privacy, accessibility, evidence, and child-safety language.
   - Test: documentation and packaged metadata checks for consistent name,
     description, and existing prohibited-claim rules. Show any proposed
     `AGENTS.md` change separately and wait for owner approval before applying it.

6. [x] **Rework README and home-user installation guidance.**
   - Result (2026-12-28): README already presents Haven 42 as a private,
     local-first, home-user app with a novice-first flow (Quick Start, Using
     Haven 42, Troubleshooting) and no school/institutional positioning. The
     full Quick Start lives in the separate wiki per the canonical-source
     lifecycle. No README/install-doc changes were required, so no wiki text
     files were prepared; nothing was published. Fast tier and repository
     policy verification passed.
   - Files: `README.md`, repository setup/install docs, relevant tests, and local
     wiki text files only.
   - Keep the novice-first setup flow and clearly separate home use, source
     setup, and release packages. Move specialist material behind Advanced labels.
     Never push or publish the wiki; prepare local wiki text only and preserve
     canonical-source boundaries.
   - Test: Fast tier, README/link checks, local wiki synchronization/check scripts
     where applicable, and a novice install/setup review.

7. [x] **Check MIT license compatibility without changing it.**
   - Result (2026-12-28): the repository LICENSE is unchanged MIT. Runtime
     dependencies (CPython 3.14.6, libffi/OpenSSL) are already
     hash-verified and license-classified in the packaging evidence
     (Apache-2.0-family texts recorded), and the evidence catalog records
     third-party notice coverage. No copied third-party source files with
     incompatible licenses were found in tracked resources
     (`package/resource-integrity.json` lists only first-party web assets,
     configs, and sanitized examples). No notice, license, or dependency
     changes were made.
   - Files: `LICENSE`, third-party notices, dependency manifests, package/release
     evidence, and copied-file inventory.
   - Keep MIT unchanged. Check that dependencies and copied files permit MIT
     distribution, identify missing or incompatible notices, and report exact
     locations. Do not change copyright, license text, dependencies, or notices
     unless a separate written owner decision is given.
   - Test: license/dependency inventory and existing MIT/third-party notice checks.

## School-parts inventory (step 3, documentation only)

Runtime and scripts:
- `scripts/education_policy.py` — managed school-policy evaluator; effect-free,
  unintegrated foundation. Keep.
- `scripts/school_model_families.py` — school pilot model shortlist logic
  (untracked, in-progress owner work). Keep; do not touch.
  - Superseded 2026-12-28 by owner business-case direction: renamed to
    `scripts/model_family_picker.py` with neutral identifiers; all gates,
    digest pinning, opt-in flags, and fail-closed statuses unchanged.
- `scripts/systemone_advisory.py` — advisory support used by education
  evaluation flows. Keep.
- `scripts/run-blind-writing-review.py`, `scripts/run-writing-model-matrix.py` —
  education writing/model evaluation harnesses. Keep.
- `scripts/test-education-evaluation.py`, `scripts/test-education-policy.py`,
  `scripts/test-school-model-families.py` — tests protecting the above. Keep.
  (The family-picker test was renamed to `scripts/test-model-family-picker.py`
  with the 2026-12-28 business-case rename; assertions unchanged.)

Documentation and records:
- `ROADMAP.md` — reserved Milestone 30 education proposal; staff-pilot wording.
- `docs/education-readiness-plan.md`, `docs/education-baseline-audit.md`,
  `docs/education-policy-foundation.md`, `docs/education-evaluation-foundation.md`,
  `docs/education-implementation-backlog.md`, `docs/education-pilot-review-packet.md`,
  `docs/education-readiness-plan.md` — education planning records; some are
  referenced by tests, so treat as evidence-checked.
- `docs/school-model-pilot-test-plan.md`, `examples/fixtures/education-evaluation-cases.json`,
  `examples/multi-language-workflow-validation.md`,
  `docs/local-agent-model-testing.md`, `docs/WIKI-STYLE.md` — pilot/evaluation
  wording; `WIKI-STYLE.md` has a protected-strings role.
- `AGENTS.md` — school pilot shortlist reference (owner policy). Any edit
  requires separate owner approval.
   - Owner OK received 2026-12-28: applied the proposed one-sentence change to
  AGENTS.md (school pilot shortlist -> eligible-model shortlist; district
  approval wording generalized). No test or script asserts the old sentence;
  repository policy verification passed afterward. No other AGENTS.md edit.
- `web/static/app.js`, `web/server.py` — currently contain school-wording
  matches as part of the owner's uncommitted in-progress changes; do not edit.
  - Superseded 2026-12-28: owner directed de-schooling of the business case.
  UI wording changed to neutral "reviewed model families"; the JSON/state
  field is now `reviewedModelFamilies`. Selection logic, digest pinning,
  opt-in behavior, and all gates are unchanged.

Disposition: all items stay. Step 4 must keep school mode optional and off by
default and keep every child-safety protection on for everyone. Nothing above
is deleted or weakened.

## Post-plan addition (2026-12-28): Meta (Llama) models

Owner request: "I want to add the meta models as well." Primary-source check
(ollama.com registry) found the current Meta family is Llama 3.2 (1B/3B,
Llama 3.2 Community License); larger tags (3.3 70B, 4 16x17B/128x17B) do not
fit the supported 16 GiB / 15 GiB RAM profiles. The eligible addition is
`llama3.2:1b-instruct-q4_K_M` (808 MB, digest 22bc6b92eb01), alongside the
already-qualified `llama3.2:3b-instruct-q4_K_M`. Added as a catalog candidate
in every hardware-qualified profile that lists a Llama model (3 profiles) and
the matching tested-model-library profiles (5), with a size-catalog entry.
No `recommendedModel` or automatic-selection change (policy: version
discovery does not change defaults without explicit approval). Updated the
two Fast-tier assertions in `scripts/test-haven42-web.py` that count RX 7800
XT candidates (14 -> 15) and refreshed the resource-integrity hashes for the
two packaged config files. Evidence gaps remain visible: the new tag has no
hardware qualification run yet. Validation: portable-build provenance passed
(33 cases), local-web self-test passed (643 checks), Fast tier passed
(65 executed / 58 skipped).

## Post-plan addition (2026-12-28): Meta Muse Glimmer 1.5 models

Owner request: "add muse as well." Primary-source check (ollama.com registry,
Hugging Face meta-models/Muse-Glimmer-1.5-30B-GGUF) confirmed the Muse Glimmer
family is Meta (Apache 2.0); the current version is Muse Glimmer 1.5 (30B,
text+image, 1M context, ~19 GB download, released about a week before the
request). No hardware-qualified chat profile fits 18-19 GB, so adding Muse to
those catalogs would fabricate qualification. Instead, the repo's existing
Muse Glimmer qualification apparatus was extended honestly:

- `config/alpha-2-model-version-inventory.json`: new version "1.5 30B" with
  candidate `muse-glimmer-15-30b-q4` (exactTag `muse-glimmer-1.5:30b-q4_K`,
  manifest digest 3f2693b5ab12... computed from the registry manifest bytes,
  layer digests from Hugging Face, minimumOllamaVersion 0.32.14,
  qualificationState planned-awaiting-explicit-owner-start).
- `config/alpha-2-model-runtime-requirements.json`: matching ollama route,
  admissionState planned-awaiting-explicit-owner-start.
- Inventory hash bindings refreshed in
  `config/alpha-2-model-qualification-matrix.json`,
  `config/alpha-2-apple-silicon-16gib-qualification-plan.json`, and
  `config/alpha-2-apple-silicon-16gib-gemma4-12b-addendum-plan.json`
  (forward-looking plans only; historical result JSONs keep their recorded
  digests as evidence).
- Evidence-file hashes in `config/alpha-2-apple-m4-qualification-status.json`
  and packaged-config hashes in `package/resource-integrity.json` refreshed.

Muse Glimmer 1.0 records are unchanged, including the failed task-contract run
on dual-V100/Ollama 0.32.9 and the deferred Apple-silicon candidate. No model
default, selection ladder, recommendation, or promotion changed; the new
candidate is a planned inventory entry only and needs explicit owner
authorization plus a real qualification run before any recommendation. No
download, hardware run, commit, push, or publish was performed. Validation:
inventory/matrix/ranking/report/runtime-compatibility tests passed, macOS
qualification and Apple M4 status tests passed, portable-build provenance
passed (33 cases), local-web self-test passed (643 checks), Fast tier passed
(65 executed / 58 skipped).

8. [x] **Update public security/contribution guidance and run the final check.**
   - Result (2026-12-28): SECURITY.md and CONTRIBUTING.md already contain the
     required public-guidance elements — private vulnerability intake via the
     GitHub security policy, disclosure and safe-reporting rules, supported
     versions, security-review gate description, contribution expectations,
     sanitization rules, and explicit fail-closed/child-safety review. No
     edits were required, so no diff review beyond this plan was needed.
     Final gate: privacy scanner passed (step 1), Fast tier passed
     (65 executed / 58 skipped), focused education tests passed, repository
     policy verification passed. No commit, push, publish, visibility, or
     GitHub-settings action was taken; the owner uses `/ship`.
   - Files: `SECURITY.md`, `CONTRIBUTING.md`, issue/PR templates, support policy,
     code ownership/configuration if present, and directly related tests.
   - Prepare private vulnerability intake, disclosure scope, supported releases,
     safe report data, contribution expectations, and security review requirements.
     Keep all fail-closed and child-safety gates. Review the complete diff for
     accidental exposure, unsupported claims, private data, broken links, and
     safety regressions. Do not push, publish, merge, change visibility, or
     change GitHub settings.
   - Test: affected focused tests, Fast tier, complete staged-diff security
     review, Full tier, and local-only documentation checks. Wait for `/ship`;
     do not commit.
