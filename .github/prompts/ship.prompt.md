---
description: Test, review and commit the current task
agent: agent
---
Finish and commit the task I name. Follow these steps in order.

1. Run git status -s and git stash list. List the files that belong to this task and the unrelated ones. If you are not sure about a file, ask me and end your turn.
2. If there are unrelated changes, show me and end your turn. Do not stage, stash, delete or revert them without my OK.
3. Stage only this task's files by name. Never use git add -A or git add .
4. Read the complete git diff --cached and do the security review from AGENTS.md and SECURITY.md. Look for weakened or skipped checks, secrets, private paths, new downloads and unexpected dependencies.
5. If you find anything, tell me and end your turn. Do not record a receipt.
6. If there are no findings, show me a 5-line summary, then END YOUR TURN. Do not use a question tool and do not run any more commands. Only continue after I type "approved" in the chat. No answer, "user not available" or my first /ship message is NOT approval.
7. After I type "approved", run: python scripts/security-review-gate.py --record-clean
8. Run: .\scripts\test-pack.ps1 -Tier Full
9. If all tests pass, commit with a short message. If not, show the exact error and end your turn.
10. Show git log -1 --stat, git status -s and git stash list. If anything is still stashed, tell me clearly. Do not push.

Never use --no-verify, edit a receipt by hand, delete this prompt file, or change a test or the gate to get past an error. If the same step fails twice, stop.
