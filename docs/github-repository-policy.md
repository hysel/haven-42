# GitHub Repository Policy

`config/github-repository-policy.json` is the reviewable source of truth for Haven 42 repository governance. `scripts/verify-github-repository-policy.py` checks committed workflow structure offline; `--live` also compares the authoritative GitHub repository settings through GitHub CLI.

The privacy gate scans reachable Git history plus every tracked or untracked
non-ignored working-tree file. This catches pending evidence before staging or
commit while preserving ignored local review/build directories outside the
public-repository scope.

## Required Pull Request Gate

`main` requires a current branch and these uniquely named checks:

- Public repository privacy
- Wiki synchronization
- Windows PowerShell validation
- Linux script smoke tests
- macOS script smoke tests
- Windows portable package
- Linux portable package
- macOS portable package
- CodeQL Python analysis

Portable jobs use one immutable GitHub-owned `setup-python` action commit and
one exact Python 3.14.6 patch version across all three native runners. This
keeps runtime, SBOM, notice, and component evidence from drifting with runner
image defaults.

The three package jobs live in `Validate Pack` beside repository validation so one exact-SHA workflow and the existing hosted verifier cover the complete cross-platform gate. CodeQL remains a separate least-privilege security workflow.

`Attest unsigned development artifacts` is intentionally not a pull-request
required check. It is skipped for pull requests and runs only on a push to
`main` after all three package jobs succeed. This prevents untrusted
pull-request code from receiving OIDC or attestation-write authority while
still allowing hosted provenance when the repository supports it. Every main
run first reverifies all three native artifact sets. On this user-owned private
repository, GitHub-hosted attestation is unavailable: the job reports that no
attestation was created instead of submitting a request that cannot succeed.
The attestation action runs only when the repository is public. Private Enterprise
enablement would require a separately reviewed policy change; it is not inferred
from a token or silently enabled.

This availability branch is not a signature or an alternative attestation.
It grants no release or updater promotion, preserves all required PR checks,
and does not suppress failures of artifact verification or public attestation.
The repository remains private. See [GitHub's feature availability](https://docs.github.com/en/actions/how-tos/secure-your-work/use-artifact-attestations/use-artifact-attestations).

## Merge And Branch Rules

`main` requires linear history, successful strict status checks, conversation resolution, administrator enforcement, and stale-review dismissal. Force pushes and deletion are disabled. Merge commits are disabled at repository level because they conflict with linear history; squash and rebase remain available, and merged branches are deleted automatically.

The repository currently has one eligible CODEOWNER. GitHub does not allow an author to approve their own pull request, so a mandatory approval would block solo maintenance without adding independent review. Required approval count and CODEOWNER review therefore remain zero; all security-sensitive files stay mapped in CODEOWNERS, and independent review is required when another eligible maintainer is available.

## Actions Rules

Actions receive read-only default workflow permission and cannot approve pull
requests. GitHub-owned actions are admitted. The allowlist additionally names
only Azure's official login and Artifact Signing action repositories; every
use remains pinned to a reviewed full-length commit SHA. Workflows
independently declare minimum permissions and disable persisted checkout
credentials.

Dependabot checks GitHub Actions weekly. The CodeQL `init` and `analyze`
sub-actions are grouped so they cannot propose incompatible scanner versions
in separate pull requests.

The isolated attestation job adds only `actions: read`, `contents: read`,
`id-token: write`, `attestations: write`, and `artifact-metadata: write`.
Repository contents, packages, releases, pull requests, deployments, and
administration remain non-writable. The static verifier rejects attestation on
`pull_request_target`, moving action tags, registry publication, Release-like
write permissions, incomplete native artifact coverage, or drift from
`config/github-repository-policy.json`.

The separate Alpha usage-report workflow runs weekly and can be started
manually. It has only `contents: read`, uses SHA-pinned GitHub-owned actions,
and uploads aggregate Markdown/JSON evidence for 30 days without committing it.
Release-asset counts are always reported. Repository clone/view traffic is
shown as unavailable because the built-in `GITHUB_TOKEN` cannot be granted the
traffic API's required repository `Administration: read` permission. The
workflow never requests a broader credential. The
report contains no downloader identity, IP address, prompt, device, or Haven 42
telemetry. See `docs/alpha-usage-report.md`.

The Windows Artifact Signing workflow is manual and restricted to an exact
commit reachable from `main`. Its first job builds and hashes the unsigned
launcher without OIDC access. The second job receives OIDC authority only
after the owner approves the protected `windows-signing` environment. It signs
the exact Haven 42-owned `haven42.exe`, requires a SHA-256 timestamped
Authenticode result, and rejects any signer subject that does not exactly match
the environment's reviewed `WINDOWS_EXPECTED_SIGNER_SUBJECT` value. The signed
ZIP replaces the unsigned-development marker with candidate-only signing scope
and records the archive SHA-256 beside it. The workflow retains the
native-validation candidate for three days and has no Release or
repository-write authority.

## Efficient Local-to-Hosted Flow

1. Make the complete local change and synchronize the wiki before opening the PR.
2. Run `python scripts/check-pre-merge-readiness.py --mode spot` and the focused commands it reports.
3. Stage every intended repository file; leave no unstaged or untracked files.
4. Review the complete staged diff for security. Any finding stops the flow:
   notify the repository owner, fix every finding, and repeat the review.
5. With zero findings, run `python scripts/security-review-gate.py --record-clean`.
   Large, binary, and security-sensitive changes receive an exact staged-tree
   receipt under `.git`; the pre-commit hook fails closed if it is missing or stale.
6. Run Full without `-NoReceipt`. Schema-v3 records the exact staged index tree.
7. Run the readiness command with `--mode commit`, then commit without editing that content. Pre-push sees the identical `HEAD` tree and skips a duplicate Full run.
8. Push, open the PR, and monitor the nine required checks.
9. Fix only evidence-backed failures. A new content tree requires new security-review and Full receipts and a new hosted run.

The readiness command uses only the local Git object database and working tree;
it does not fetch, push, contact GitHub, or trust a stale receipt. A branch that
is behind or divergent from the locally recorded `origin/main` fails with an
actionable state name. Fetch deliberately and rerun instead of allowing the
check to make an undisclosed network change.

Wiki CI retries a bounded number of times and fast-forwards its disposable clone between attempts. This absorbs short cross-repository propagation races; it does not permit persistent wiki drift.
