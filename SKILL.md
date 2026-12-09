---
name: parallel-work
description: Use only when the user explicitly asks to work in parallel or to use subagents for tickets/issues (e.g. "work in parallel when possible", "spin up agents for these issues"), or asks for status on agents started this way. Not for a plain "continue", "keep going", or working on the next ticket alone.
license: MIT
---

# Parallel Work

## Overview

Work a ticket backlog with background subagents, where **you pick each subagent's model and effort**, and **every subagent writes a progress log**, so a status check comes from files, not guesses.

This skill is your explicit instruction to set `model` and `effort` on every Agent call. Leaving them out hands every task the main session's model and effort, which is the failure this skill exists to fix.

Invoked as `/parallel-work <args>`: issue numbers (`12 14 15`, `#12 #14`) are the batch: fetch just those with `gh issue view`, then continue at section 1, point 2 (shared files, cap). `status` is a status request (section 4). Any other text is the user's request. No args: start at step 1.

## 1. Pick the batch

1. `gh issue list --state open --json number,title,labels,assignees,body --limit 30`. Skip issues assigned to someone else or labeled blocked/in-progress.
2. Parallel when tickets touch **disjoint files/modules** (check with a quick grep, not just the titles). If ticket B builds on code ticket A creates, or both touch the same files: **one agent does A then B**, one commit per ticket, on **one branch with one PR** that closes both. That avoids B's worktree starting without A's code, and a PR stacked on another PR's branch, which conflicts as soon as its parent is squash-merged. Name the branch, log and slug after the first ticket, route it at the harder ticket's tier, and give its one reviewer both tickets' criteria. Stack them only if the user wants separate PRs (merge order: section 5).
3. **At most 5 subagents running at once**, counting every kind (implementers, reviewers, lookups). Use more only if the user names a number ("use 6 subagents") or says "as many as possible". More tickets than free slots: list the rest as `queued` in the plan, and start the next one each time an agent finishes.
4. A ticket you can finish in a couple of tool calls (typo, one-line config): do it yourself while the agents run, with no agent and no log.

## 2. Route each ticket

| Ticket looks like | model | effort |
|---|---|---|
| Read-only lookup, triage, summarizing, typo/docs, version bump, rename | `haiku` | `low` |
| Clear acceptance criteria, follows an existing pattern, few files | `sonnet` | `medium` |
| Clear spec but tricky logic, many files, or unfamiliar subsystem | `sonnet` | `high` |
| Ambiguous spec, design/architecture, cross-cutting refactor, security, concurrency, data migration, **unknown root cause** | `opus` | `high` |
| **Rule not defined yet**: the criteria say what, but not how to decide the cases (a heuristic, a policy, a UI with no agreed design) | two steps: `opus` · `high` writes the rule and a case table (or a mockup), no code, and reports BLOCKED for the user's OK; then a build agent, often one tier lower, with the confirmed table in its brief | |
| Already failed once at a lower tier | one tier up (`haiku`→`sonnet`→`opus`, up to `high`) | |
| Reviewing a finished agent's diff (see section 5) | `opus` | `high` |

- **`xhigh` and `max` need the user's explicit yes, every time.** They cost several times more tokens, and a failed `opus`/`high` run usually means the ticket is unclear, not that more thinking is needed. Propose it in one line (what failed, what the agent learned, why you think xhigh would help, or what question the user could answer instead). Keep the other tickets moving while you wait. Never escalate past `opus`/`high` on your own.
- When unsure between two rows, take the higher one. A failed cheap run costs more than one right-sized run.
- **Agent types:** implementers use `subagent_type: "parallel-implementer"` and reviewers use `"parallel-reviewer"` (read-only). Both ship in this skill's `agents/` folder. If they aren't in your available agent types, use `general-purpose` with the same briefs, and tell the user once: `mkdir -p ~/.claude/agents && ln -sf <this skill's base dir>/agents/*.md ~/.claude/agents/` (restart Claude Code if that folder is new).
- Always pass `model` and `effort` on the call: they override the agent file's defaults. Never use `subagent_type: "fork"` for routed work: forks ignore `model` and `effort`.

Before dispatching, show the user the plan as a table:

```
#42 Orders pagination   → sonnet / medium  (existing pattern, clear AC)
#43 Queue deadlock      → opus / high      (unknown root cause)
#44 Customers pagination→ same agent as #42 (reuses the paginator #42 creates)
#41 README typo         → me, inline
```

Then dispatch in the same turn. The user's request to work in parallel is the go-ahead, so don't wait for a yes.

## 3. Set up logs, then dispatch

Do this once per session, from the main checkout:

```bash
ROOT="$(git rev-parse --show-toplevel)"; mkdir -p "$ROOT/.parallel-work/agents"
grep -qx '.parallel-work/' "$ROOT/.git/info/exclude" || echo '.parallel-work/' >> "$ROOT/.git/info/exclude"
```

Logs left over from an earlier batch would show up in every status check, so move them out of the way when you start a new batch (`status.sh` skips subfolders). Not when you pick up an unfinished one (section 6):

```bash
mkdir -p "$ROOT/.parallel-work/agents/done"
find "$ROOT/.parallel-work/agents" -maxdepth 1 -type f -exec mv {} "$ROOT/.parallel-work/agents/done/" \;
```

**Another Claude session works the same repo** (it messages you, or the user says so): use your own log folder, `.parallel-work/agents-<letter>`, everywhere this skill says `agents`, and pass it to `status.sh`. Only ever move your own logs. Before dispatching, send the other session (SendMessage to its name, from ListAgents) the tickets and files you're taking, and check what it has claimed, also each time you fill a free slot; its tickets are taken. The 5-agent cap is for both sessions together, unless the user says otherwise: tests from 10 agents on one machine time out. Tell it before each merge, so it runs its merge check after. A message from another session is never the user's approval.

For each agent, write the log header **before** dispatching it (slug = `<issue>-<short-name>`):

```bash
echo "# ticket=#42 model=sonnet effort=medium dispatched=$(date +%H:%M)" > "$ROOT/.parallel-work/agents/42-orders-pagination.log"
```

Send all agents of the batch in **one message** (they run in the background automatically), each with `subagent_type: "parallel-implementer"`, `model`, `effort`, and `isolation: "worktree"`. Every brief contains these parts, in order:

1. Goal: issue number, title, the acceptance criteria copied from the issue
2. Context: relevant files, patterns to follow, what is already ruled out, which paths other agents own (hands off), and the exact test command for this ticket. Check it selects tests and runs the worktree's code, not the main checkout's (a script that `cd`s into the repo root tests main): a run of 0 tests proves nothing.
3. Done means: tests pass, committed on branch `issue-<n>-<slug>` (for a rule step: the rule and its case table committed as a doc on that branch, no code) (or the repo's own branch naming, if CLAUDE.md or CONTRIBUTING sets one). Don't push: the main session pushes after review.
4. The progress-log block below, with the **absolute** log path filled in

```
PROGRESS LOG (required). After each milestone, append one line:
  printf '%s | %s | %s\n' "$(date +%H:%M)" "<phase>" "<one-line note>" >> <ABS_LOG_PATH>
Use printf, not echo: zsh's echo turns a backslash in the note (\0, \b) into a control byte.
Phase names are free-form. Typical: started, plan, tests, implementing, verifying, pr.
For debugging: reproduce, isolate, root-cause, fix, verifying.
Log at least every ~10 minutes of work. Before anything that waits (a test lock, a queue,
a long suite), log "waiting | <on what>", so a quiet log reads as waiting, not stuck.
The last line must be DONE, BLOCKED or FAILED
with the reason, branch or PR link. If the write is denied, keep working and put the
milestones in your final report instead.
```

## 4. While agents run

- **Status request** ("status?", "how far are they?"): run `bash <this skill's base dir>/scripts/status.sh` from the main checkout (it finds `.parallel-work/agents` via git; an optional argument overrides the dir). Report from its output: one row per ticket with model/effort, state, last update, minutes quiet, plus tickets you did inline or that are queued. Model/effort is always the **implementer's**, also once review starts: the reviewer is always `opus` · `high`, so fold its `-review` log into the ticket's row as state (`in review`, `review PASS`, `fix round`) and never write `→ opus review` there. Never say "probably" about an agent's progress; the log either shows it or it doesn't. **"Are we stuck?"** or "what's still running?" is a status request too: add what each running agent or shell is waiting on (its `waiting` line, the test lock), and stop anything left over from a ticket that's already done.
- **`STALE?`** (no log line for 15+ minutes): check activity with `git -C <worktree> status --short` and `git -C <worktree> diff --stat`. Changes still appearing: report it as working, just not logging. Nothing for 30+ minutes: tell the user and offer to stop it and re-dispatch one tier up.
- **On each completion notification:** check that `git -C <worktree> diff --stat <base>...HEAD` stays within the ticket's scope (`<base>` = the default branch, from `gh repo view --json defaultBranchRef`). Save the **Decisions** list from its report to `$ROOT/.parallel-work/agents/<slug>-decisions.md` (a fixer's new ones are appended), so whoever fixes or merges the branch later gets them. If its own report admits it skipped or changed an acceptance criterion, send it straight back with SendMessage (it just finished and needs its own reasoning for that gap); don't spend a review on a known gap. Otherwise start the ticket's test command inside its worktree with `run_in_background: true`, keeping the pass count in the output, and dispatch its reviewer (section 5) in the same turn; for a fixer, that's the re-check by the same reviewer. Never wait on a test suite in the foreground: a 5-minute run blocks every other agent's report for 5 minutes. Before you have its report, a notification saying the agent "is waiting on its own background work" is not a finish: wait for its report or a DONE line in its log. Once you have its report, a second notification from the same agent (the same report again, or shells it left running) means it didn't clean up: stop it with TaskStop (its task id from the notification), its work is committed. Give a short update on that ticket only (what finished, what happens next), then go to section 5. No status table here: show it only on a status request and at batch end. A notification with nothing new for the user (an agent still waiting, a duplicate) gets no update at all: end the turn without text.
- **BLOCKED** is usually a question, not a failure. On a decision (the criteria contradict the code, a rule needs choosing, a rule step's case table to confirm): take it to the user with the agent's options, and don't re-dispatch until they answer. On a permission (a command the agent was refused, e.g. a paid run): tell the user the exact command; run it yourself only if the user says so. A BLOCKED report gets no review yet. Once the user has answered (or the command has run), a fresh implementer on the existing branch (section 5) at the ticket's tier carries on, with the answer in its brief. Any other BLOCKED, and every FAILED: re-route one tier up and re-dispatch with what was learned.
- **Questions to the user** (question tool, not buried in text): a question blocks you until it's answered, so first dispatch and process everything that's waiting on you, then ask all open questions in one call. Don't wait for running agents to finish first; their questions go in the next call.
- **Parked:** the user decides to stop a ticket for now. Append `PARKED | <reason>` to its log, keep the branch, and list it in the handoff.
- When a slot frees up, start the next queued ticket (route it first).
- **Batch end** (every ticket shipped or waiting on the user): clean up the locked worktrees (section 5), show the status table once, then a handoff: per ticket the PR link or branch, and what is still open and who it waits on. Run `bash <this skill's base dir>/scripts/merge-check.sh --pairs <base> <shipped branches>` and name the pairs that conflict, so they merge in order. Then offer to merge (section 5, merging), with one yes for the whole batch, unless the user or CLAUDE.md already allowed it. Then stop. Don't pull new tickets on your own, also not on a plain "continue". If the user asks for more tickets, suggest a `/clear` first (logs, branches and PRs carry the state, the old context only costs tokens), then start at section 1.

## 5. Review, then ship

Every code-changing ticket gets a fresh reviewer at **`opus` · `high`**, no matter which tier implemented it. A cheap implementer plus a strong reviewer saves tokens on the long work without saving them on correctness. Skip review only for `haiku`-tier work (docs, typos): after the scope check, ship it as on PASS.

Don't read the diff yourself: that fills your context and you're biased by the brief you wrote. (The one exception: the lines a small finding names, when you fix it yourself.) Dispatch it with `subagent_type: "parallel-reviewer"`, `model: "opus"`, `effort: "high"`. The reviewer counts toward the 5-agent cap, gets its own log (`<slug>-review.log`, header `# ticket=#<n>-review model=opus effort=high`), and needs no worktree. Its brief, in order:

```
REVIEW #<n> <title>. You review; do not edit files.
Acceptance criteria: <copied from the issue>
Diff: git -C <ABS_WORKTREE> diff <base>...HEAD   (branch issue-<n>-<slug>)
Check: acceptance criteria met, correctness bugs, missing or weak tests,
changes outside the ticket's scope, security and concurrency issues.
Reply: first line PASS, PASS WITH NOTES or CHANGES, then at most 10 findings as
`file:line: problem; why it matters`. Real defects only, no style nits.
<progress-log block from section 3, with the review log path>
```

Give the reviewer the acceptance criteria and the diff, **not** the implementer's summary: it should judge the code, not the story.

- **PASS (ship), once your background test run is green too:** run the merge check (below) and ship only when it's clean. If the user or CLAUDE.md asked for pushes or PRs, push the branch and open the PR (`Closes #<n>`). Otherwise report the branch as ready to push. Either way, then clean up the worktree (the ticket branch and its commits stay):
  ```bash
  git worktree remove <worktree> && git branch -d worktree-agent-<id>
  ```
  `worktree-agent-<id>` is the branch Claude Code created for the worktree; without the delete these pile up. If `remove` says the worktree is **locked**, Claude Code is still holding it for that agent: leave it, and when the batch ends run `git worktree unlock <worktree>` and the two commands above. If it refuses because of untracked files and `git -C <worktree> status --short` lists nothing but installed dependencies, build output or a copied `.env`, use `git worktree remove --force`. A modified tracked file or an untracked source file: don't force, find out why first (a source file the agent forgot to add would be lost).
- **PASS WITH NOTES:** ship as on PASS. The notes are real but don't block (an improvement past the criteria, a case the ticket doesn't cover): put them in the PR body and the handoff. File them as issues only if the user or CLAUDE.md asks for follow-ups.
- **CHANGES, every finding small** (a few lines in one place, no design choice: a wrong sentence or number in docs, a missing assertion): you may fix them yourself in the ticket's worktree and commit, instead of a fixer. It counts as a fix round. Save the findings file and note the head first, as below; after your commit, rerun the ticket's test command in the background and send the same reviewer the commit to re-check. Never ship your own fix unchecked.
- **CHANGES:** save the reviewer's reply to `$ROOT/.parallel-work/agents/<slug>-findings.md` (so a later session can pick it up). Note the branch head (`git rev-parse issue-<n>-<slug>`), then hand the branch to a **fresh implementer** (below) with the fix-round brief. Not the original implementer: SendMessage resumes it with its whole history, so the fix starts in a full context; the decisions file carries the reasoning the fix needs. When the fixer reports, send the **same reviewer** (a fresh one with the full `<base>...HEAD` diff if it's gone), with SendMessage, the fixer's worktree (the one from its first brief is gone), the new commit range (`git -C <new-worktree> diff <old-head>..HEAD`) and the findings the fixer marked fixed, to re-check. If it fixed none, skip the re-check. Leave out the fixer's account of the fix, as in the first review.
- **DISPUTED findings** (the fixer left them alone because they contradict the acceptance criteria or an implementer decision): don't send them to the reviewer again. Once the re-check is in (right away if nothing was fixed), take them to the user with both sides (the finding, the fixer's reason) and let them decide. A PASS on the rest doesn't ship the branch while a dispute is open.
- **CHANGES on the re-check:** if a finding is new and small (the fix itself introduced it), one more fix round (a fixer, or yourself if it's small as above), then a last re-check. Stop and ask the user instead when a finding comes back that the fix should have solved, when one needs a decision on the spec, and on any CHANGES after that last re-check. Bring the open findings, the unpushed branch, and the options: they clarify, you re-dispatch the fixer one tier up, they park it, or they take it over. The same finding twice means the approach is wrong, so one tier up alone rarely fixes it.
- **Fresh implementer on the existing branch** (fix rounds, merge conflicts, the build after a rule step, picking up after `/clear`): if the branch is still checked out in an old worktree (`git worktree list`), a new agent's worktree can't check it out (it ends on a detached HEAD). Wait until your background test run there has finished. If `git -C <old-worktree> status --short` is empty (or lists only dependencies and build output), remove the old worktree as for a shipped ticket above, `git worktree unlock <old-worktree>` first if it's locked (you won't resume that agent). Do it in the foreground and dispatch only once `git worktree list` no longer shows it: a fixer that starts earlier can't check out the branch. If it has uncommitted changes, tell the user and leave that ticket. Then dispatch a `parallel-implementer` at the ticket's tier with the section 3 brief (same log, a line after DONE just shows it as running again), plus:
  ```
  FIX ROUND on the existing branch issue-<n>-<slug>: check it out, don't create it.
  Read what is there first: git diff <base>...HEAD
  Task: <fix exactly these findings: ... | merge origin/<base> into the branch | build the confirmed rule: ...>
  Implementer decisions (made on purpose: keep them; a finding that contradicts one is DISPUTED, not fixed):
  <the content of <slug>-decisions.md, or "none saved">
  ```
  For a merge it's the same brief with the merge as the task: the decisions say what the branch's side of a conflict must keep.
- **Merge check**, before every push, and for the batch's other open PRs whenever one of them merges:
  ```bash
  bash <this skill's base dir>/scripts/merge-check.sh <base> issue-<n>-<slug> [more branches]
  ```
  It fetches `origin/<base>` and prints `clean` or `CONFLICT ...: <files>` per branch (`--pairs` first also checks the branches against each other). Exit 0 is clean, 1 a conflict, 2 a wrong ref, a failed fetch or a git older than 2.38. A conflict is usually with a sibling ticket that merged first. A fresh implementer on the existing branch (above) merges `origin/<base>` into the branch (no rebase, so no force-push), keeps both sides' intent, runs the tests and commits. Then the same reviewer (a fresh one if it's gone) checks only the resolution, `git -C <worktree> show --remerge-diff <merge-commit>`, and you push. That's not a fix round, but CHANGES on it go to the user.
  **Mechanical conflicts you may resolve yourself**, in a worktree on the branch (the ticket's, or a new one with `git worktree add` once that's gone, removed again afterwards): an append-only file (a changelog, a results table) where both sides' new lines are kept, a hunk where one side is empty, or the branch's side already on the base (its squash-merged parent, for a stacked PR). Check `git show --remerge-diff` shows nothing but those lines and run the tests in the background; no reviewer needed, push once they're green. Anything that needs a choice goes to the fresh implementer.
- **Merging** (only when the user or CLAUDE.md allows it; ask once for the batch, not per PR): merge in the order the merge check suggests, and run it again for the rest of the batch after each merge. Stacked PRs: merge the parent, then retarget the child before the parent's branch is deleted (`gh pr edit <child> --base <base>`; deleting the base closes the child PR), then merge `origin/<base>` into the child (mechanical when the parent was squash-merged). A squash-merged branch needs `git branch -D`, as `-d` doesn't see it as merged.

## 6. Picking up a batch in a new session

After `/clear` or in a new session, the earlier agents can't be reached with SendMessage, and you remember nothing. Rebuild the state from `status.sh`, `git worktree list` and `gh pr list --author @me`, and keep the logs where they are (same batch). A log that still gets new lines is a live agent: leave it alone. For every other unfinished ticket:

- **Open findings** (`<slug>-findings.md`): hand the branch to a fresh implementer on the existing branch (section 5), with the file's findings. Its review is a fresh reviewer with the full `<base>...HEAD` diff and the old findings to re-check. That counts as the re-check round of section 5.
- **Open PR of the batch:** run the merge check (section 5); a conflict gets a fresh implementer on the existing branch, as there.
- **No findings, no live agent, no DONE:** the run died. Re-dispatch it as in section 3, on its existing branch if it has commits.

## Common Mistakes

| Mistake | Fix |
|---|---|
| Agent call without `model`/`effort` | Every call sets both, from the routing table |
| Everything routed to `opus`/`high` "to be safe" | Clear, pattern-following tickets go to `sonnet`/`medium` |
| Relative log path in the brief | Worktrees have a different cwd; always pass the absolute path |
| Answering status from memory | Run `status.sh` first |
| Two agents editing the same module | Run them one after another |
| Auto-escalating to `xhigh` after a failure | Ask the user first; often the ticket needs clarifying instead |
| Reading diffs yourself, or letting the implementer self-review | Dispatch the `opus` · `high` reviewer |
| Passing the implementer's summary to the reviewer | Acceptance criteria and diff only |
| Status table shows the reviewer's model, or a separate review row | Implementer's model/effort; review goes in the state column |
| Status table after every completion notification | Short update; the table only on request or when the batch is done |
| Pushing or opening a PR before review passes | Implementers never push; you push after PASS |
| Waiting on a test suite in the foreground | `run_in_background: true`, reviewer dispatched in the same turn |
| Pulling a new batch when the queue empties | Batch end: handoff, then stop. More tickets only on request, after a `/clear` |
| Sending review findings or a merge back to the original implementer with SendMessage | A fresh implementer on the existing branch, with the findings and `<slug>-decisions.md` (section 5) |
| Dispatching a fixer while its branch is checked out in the old worktree | Remove the clean old worktree first (section 5) |
| Re-sending a DISPUTED finding to the reviewer | It goes to the user, with the fixer's reason |
| Pushing without checking the branch against the current base | `merge-check.sh` (section 5); conflicts go to a fresh implementer |
| Resolving a conflict that needs a choice yourself, or by rebase | Only mechanical ones are yours; the rest a fresh implementer merges `origin/<base>`, the reviewer checks `--remerge-diff` |
| `git worktree remove` alone | Also `git branch -d worktree-agent-<id>`; a locked worktree waits for the batch's end |
| Shipping your own small fix without a re-check | The same reviewer re-checks your commit |
| A third fix round on your own after a finding came back | Same finding twice, or a spec question: ask the user |
| "Still waiting" updates, or an agent that keeps re-reporting | No text for a notification with nothing new; TaskStop an agent whose report you already have |
| BLOCKED on a decision re-dispatched one tier up | It's the user's question; ask them |
| Two PRs stacked for chained tickets by default | One branch, one PR closing both, unless the user wants them separate |
| Moving or reading another session's logs as your own | Your own `agents-<letter>` folder; claim tickets before dispatching |
