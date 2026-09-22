# School-policy foundation — offline prototype

September 22, 2026. EA-07/08/09 implementation draft. Not loaded by the application,
not a supported deployment format, and not permission to activate school mode.
Personal-use behavior is unchanged. No claim of legal or educational certification.

## Closed schema

`scripts/education_policy.py` validates an in-memory object. No file loader, CLI,
network client, environment override or execution adapter is provided.

| Field | Required form |
| --- | --- |
| `schemaVersion` | Integer 1, not a boolean; other versions rejected |
| `kind` | `haven42-school-policy-prototype` |
| `allowedActions` | Unique list drawn from `inference`, `model.download`, `attachment.text`, `attachment.image`, `web.research` |
| `models` | Unique exact `{id, sha256}` pairs; lowercase 64-digit SHA-256, no mutable tag-only approval |
| `endpoints` | Unique canonical ASCII HTTP(S) URLs with explicit port, lowercase host, no credentials, path, query or fragment |

All fields are required and extra fields are rejected. Lists are bounded at 64.
All non-research actions need a nonempty model and endpoint scope. Research needs
an endpoint scope. Explicit empty action/model/endpoint lists form a deny-all policy.
There is no permissive fallback for a missing, invalid or future-version policy.
Multiple digests for one model name are explicit separate identities, not inheritance.
IPv6 and broader URL forms are not supported by this prototype; this does not change
existing personal-mode endpoint support.

Requests contain exactly `action`, `model`, and `endpoint`. Research requires a null
model; other requests need the exact model pair. Matching returns
`eligible-for-separate-review`, never execution authority. Every result contains
`executionAuthorized: false` and `runtimeIntegrated: false`. Rejections return fixed
reason codes, not rejected input, endpoint credentials, prompts or identifying data.

This is only a policy constraint check. It does not verify model bytes, resolve DNS,
check redirects or network destinations, validate attachment bytes, determine hardware
fit, obtain user approval or decide educational suitability. Existing checks remain
necessary even after future trusted integration. The prototype is not a substitute
for signed provenance or a download verifier.

## Trust and recovery decisions before integration

| Boundary | Proposed requirement | Evidence/decision still needed |
| --- | --- | --- |
| Policy authority | A learner-controlled request must never supply the authoritative policy | Owner decides administrator/teacher roles and policy installation mechanism |
| OS account | An ordinary learner account must not replace protected policy or its loader | Native ACL/ownership tests on each supported OS; portable-folder permissions alone are insufficient |
| Local administrator | A local administrator can replace the program or inspect process memory | Explicit deployment limitation; no claim of protection against machine administrators |
| Browser and direct API | Enforce constraints at every backend effect, not merely disabled buttons | Full route inventory, direct requests and tampered-client tests |
| Policy changes | Bind approval to policy revision and invalidate stale approvals when authority changes | Revision mechanism, concurrency design and tests not implemented |
| Identity and downloads | Compare exact model identity, then verify actual artifact; a matching name is insufficient | Runtime-specific digest binding and acquisition verification |
| Endpoint scope | Exact URL matching is only the first constraint | Existing transport checks, DNS/redirect testing and approved network design |
| Invalid policy | Explain the error without silently entering unrestricted mode | Accessible administrator recovery flow needs owner approval; no new dead-end welcome screen |
| Shared devices | A new learning session needs deliberate content and approval isolation | Define reset, inactivity and OS-user behavior; current New task is not a school logout |
| Exports | Ordinary support export must omit content; optional free-text reports need separate treatment | The existing answer-report API accepts a tester note; do not promise that all reports are content-free |

No device-wide service, policy signing key, teacher escalation mechanism, remote
administration or student identity store is introduced here. These choices affect
deployment and require design approval before runtime integration.

## Validation and limits

`scripts/test-education-policy.py` checks all five actions; malformed policy/request
shapes; missing/unknown fields; duplicate/bounded lists; boolean version confusion;
wrong model names/digests; endpoint mismatch; credential-bearing URLs; no input
mutation; fixed non-sensitive errors; and denial without policy scope. It forbids
ordinary file/socket access during positive evaluations. This is an offline unit
check, not a sandbox proof, package test or school acceptance result.

Both test-pack runners invoke this test. The top-level Full test count is unchanged
because it is added inside an existing grouped check. Native permission, browser
policy enforcement and educator acceptance remain not-run/not-implemented.
