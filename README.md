<p align="center">
  <img src=".github/readme/banner.png" alt="parallel-work: right-sized subagents for Claude Code, with progress you can check" width="100%">
</p>

<p align="center">
  A <a href="https://claude.com/claude-code">Claude Code</a> skill for working through a GitHub backlog with parallel subagents.<br>
  Each ticket gets the model and effort it needs, and every agent keeps a log you can check.
</p>

<p align="center">
  <a href="#install"><b>Install</b></a> &nbsp;·&nbsp;
  <a href="#routing">Routing</a> &nbsp;·&nbsp;
  <a href="#status">Status</a> &nbsp;·&nbsp;
  <a href="#review">Review</a> &nbsp;·&nbsp;
  <a href="#guardrails">Guardrails</a> &nbsp;·&nbsp;
  <a href="#how-it-works">How it works</a> &nbsp;·&nbsp;
  <a href="#customize">Customize</a>
</p>

<p align="center">
  <img src="https://img.shields.io/badge/Claude_Code-skill-5fd7d7?style=flat-square" alt="Claude Code skill">
  <a href="LICENSE"><img src="https://img.shields.io/github/license/DannyKuk/parallel-work?style=flat-square&color=b7a6f5" alt="MIT license"></a>
</p>


https://github.com/user-attachments/assets/ef9dd559-5834-407e-8f2e-23fefdb2dfa9


<br>

|  | Without it | With parallel-work |
|---|---|---|
| **A docs ticket** | Runs on your session's model and effort, e.g. Opus · high | `haiku · low` |
| **A deadlock with no known cause** | The same as the docs ticket | `opus · high` |
| **"How far are the agents?"** | Nobody knows until they finish | A table from the agents' own logs |
| **An agent that went quiet** | Goes unnoticed | Flagged `STALE?` after 15 minutes |
| **Code review** | The agent checks its own work, if anyone does | A fresh `opus · high` reviewer on every code change |
| **Escalating to `xhigh`** | Up to the session | Only with your yes |

## Routing

<img src=".github/readme/routing.png" alt="Four tickets routed: docs to haiku low, pagination to sonnet medium, deadlock to opus high, a dependent ticket to the same agent as #42" width="100%">

Before dispatching anything, the main session picks a model and effort level for each ticket and shows you the plan:

| Ticket looks like | Model · effort |
|---|---|
| Lookup, triage, docs, typo, rename | `haiku · low` |
| Clear acceptance criteria, follows an existing pattern | `sonnet · medium` |
| Clear spec, but tricky logic or many files | `sonnet · high` |
| Ambiguous spec, architecture, security, concurrency, unknown root cause | `opus · high` |
| A rule nobody has defined yet (a heuristic, a policy, a UI with no agreed design) | `opus · high` drafts the rule and a case table, you confirm, then a build agent codes it |
| Failed once at a lower tier | one tier up, at most `opus · high` |
| **Reviewing any finished code change** | `opus · high` |

When it's unsure between two rows, it takes the higher one, because a failed cheap run costs more than one right-sized run. Reviews always run on `opus · high`: the cheap model does the long work, and the strong one checks it. Tickets that touch the same code, or build on each other, go to one agent in order, on one branch with one PR.

## Status

<img src=".github/readme/status.png" alt="status? answered with a table of agents, their model and effort, state, minutes quiet and last log line" width="100%">

Every subagent appends a line to `.parallel-work/agents/<ticket>.log` at each milestone. Ask **status?** and the main session runs [`scripts/status.sh`](scripts/status.sh) and reports what the logs say.

An agent with no log line for 15 minutes shows as `STALE?`. The main session then checks that agent's working copy for recent changes, so you hear whether it's still busy or actually stuck. Agents log a `waiting` line before anything that queues (a test lock, a long suite), so **are we stuck?** gets a real answer, and an agent that keeps running after its report is stopped. A ticket you put on hold shows as `PARKED`.

## Review

<img src=".github/readme/review.png" alt="parallel-reviewer on opus high returns CHANGES: limit over 100 is clamped but the ticket says 400; a fresh agent fixes it and the reviewer re-checks" width="100%">

Implementers run on the cheapest model that fits. Every code change is then checked by a fresh `parallel-reviewer` on **`opus · high`**, so tokens are saved on the long work but not on correctness. Docs and typo tickets (`haiku` tier) skip review.

- **The reviewer judges the code, not the story.** It gets the ticket's acceptance criteria and the diff, never the implementer's explanation. A "friendlier" take on a criterion counts as a finding.
- **It can't edit anything.** It has no edit tools and only replies `PASS`, `PASS WITH NOTES` or `CHANGES` with `file:line` findings. Notes are real but don't block the ticket; they go into the PR description.
- **Findings go to a fresh implementer** for one fix round, together with the original implementer's list of deliberate decisions. A fresh agent starts with a clean context, unlike the original, whose context is already full from the first run. If a finding contradicts a decision or the ticket, the fixer marks it disputed and you settle it. Then the same reviewer checks again.
- **Small findings are fixed on the spot.** A wrong number in the docs or a missing assertion is fixed by the main session instead of a whole fix round, and the reviewer still checks the fix.
- **It stops when a fix doesn't work.** A finding that comes back, or one that needs a decision on the spec, goes to you with the open findings and the unpushed branch. A new small bug that the fix itself introduced gets one more round first.

## Guardrails

<img src=".github/readme/gate.png" alt="A question: Re-run #43 at xhigh? with options yes, or clarify the ticket first" width="100%">

- **`xhigh` and `max` need your yes, every time.** When an `opus · high` run fails, Claude says what it learned and asks whether to spend several times the tokens, or whether you'd rather clarify the ticket. It keeps the other tickets moving while it waits.
- **At most 5 subagents at once**, unless you say otherwise ("use 8 subagents", "as many as possible"). The rest are queued and start as slots free up.
- **Each agent gets its own git worktree**, so parallel edits never collide.
- **Nothing is pushed before the review passes.** Implementers only commit. The main session pushes, and opens a PR only if you've asked for PRs (in the session or in `CLAUDE.md`).
- **Conflicts between the batch's own PRs get fixed, not skipped.** Before each push, and whenever one of the batch's PRs merges, the main session checks that the others still merge into main. It uses [`scripts/merge-check.sh`](scripts/merge-check.sh). On a conflict, a fresh implementer merges main into the branch and runs the tests, and the reviewer checks just the resolution. Mechanical conflicts (both sides added lines to a changelog, one side is empty) the main session resolves itself and checks with `--remerge-diff`. Implementers never skip a pre-commit hook with `--no-verify`; they install what the hook needs.
- **One batch, then a handoff.** When every ticket is shipped or waiting on you, you get the status table once and per ticket the PR or branch and what's still open, including which PRs will conflict with each other and which to merge first. It offers to merge them in that order, with one yes for the whole batch. Then it stops. It doesn't pull new tickets on its own, also not on a plain "continue". For the next batch it suggests a `/clear`, because the logs, branches and PRs carry the state.

## Agent types

The skill ships two subagent types, so you can see in the UI who's doing what:

| Agent | Does | Defaults | Tools |
|---|---|---|---|
| [`parallel-implementer`](agents/parallel-implementer.md) | One ticket, in its own git worktree. Commits, never pushes. | `sonnet · medium`, overridden per ticket | All |
| [`parallel-reviewer`](agents/parallel-reviewer.md) | Checks a finished diff against the ticket. Replies PASS, PASS WITH NOTES or CHANGES. | `opus · high` | Read, Grep, Glob, Bash (no editing) |

## How it works

<img src=".github/readme/flow.png" alt="How it works: you ask, pick tickets, route each to a model and effort, run up to 5 agents, review. Agents log while running; review findings go to a fresh agent and the reviewer re-checks; failures go one tier up, then ask you about xhigh" width="100%">

## Install

Ask Claude Code:

> Install the skill from https://github.com/DannyKuk/parallel-work, including its agents

Or clone it into your skills folder and link the two agent types:

```sh
git clone https://github.com/DannyKuk/parallel-work ~/.claude/skills/parallel-work
mkdir -p ~/.claude/agents && ln -sf ~/.claude/skills/parallel-work/agents/*.md ~/.claude/agents/
```

Restart Claude Code if `~/.claude/agents/` didn't exist before. Without the agents, the skill still works using `general-purpose` subagents.

Update with `git -C ~/.claude/skills/parallel-work pull`. New sessions pick up changes; running ones keep the version they started with.

Requires `git` 2.38 or newer and the [GitHub CLI](https://cli.github.com) (`gh`), logged in to the repo you're working on.

**Windows:** works through Git Bash, which Claude Code on Windows already requires. Git Bash's `ln -s` copies files instead of linking them, so copy the agents with `cp` and copy them again after each update.

## Usage

The skill activates only when you ask for parallel work or run `/parallel-work`. A plain "let's continue" leaves it out.

```text
> Let's continue with our tickets, work in parallel when possible
> Do #12, #13 and #14 at the same time with subagents
> status?
```

Or run it directly as a slash command:

```text
> /parallel-work                  pick tickets from the open issues
> /parallel-work 12 13 14         exactly these issues
> /parallel-work status           the status table
```

## Customize

| What | Where |
|---|---|
| Routing rules | [`SKILL.md`](SKILL.md), section 2. For example, send anything touching auth to `opus`. |
| Concurrency cap | [`SKILL.md`](SKILL.md), section 1, "At most 5 subagents" |
| Stale threshold | `STALE_MIN=20 bash scripts/status.sh` (default 15 minutes) |

Logs live in `.parallel-work/` at the repo root. The skill adds that folder to `.git/info/exclude`, so it never gets committed.

## FAQ

<details>
<summary><b>Why not run everything on Opus?</b></summary>
<br>
You can, by editing the routing table. Smaller models finish easy tickets faster and use much less of your usage limits, so the budget goes to the tickets that need it.
</details>

<details>
<summary><b>My session runs on Sonnet. Does routing still work?</b></summary>
<br>
Yes. Every subagent gets its model and effort set explicitly, so a hard ticket can still go to Opus while your main session stays on Sonnet.
</details>

<details>
<summary><b>Can I pick up a batch after <code>/clear</code> or in a new session?</b></summary>
<br>
Yes. Ask for status or to continue the parallel work. The main session rebuilds the state from the logs, the worktrees and your open PRs, leaves running agents alone, and re-dispatches what's unfinished. Review findings are saved next to the logs, so a fix round can carry on with a new agent.
</details>

<details>
<summary><b>Can two Claude sessions work the same repo at once?</b></summary>
<br>
Yes. Each session keeps its logs in its own folder (`.parallel-work/agents-b`, ...), tells the other which tickets and files it takes before dispatching, and announces each merge so the other re-runs its merge check. A message from the other session never counts as your approval.
</details>

<details>
<summary><b>What if an agent can't write its log?</b></summary>
<br>
Some sandbox setups block writes outside the agent's worktree. The agent then keeps working and lists its milestones in its final report, and the main session falls back to checking the worktree for changes.
</details>

## License

[MIT](LICENSE). Contributions and issues are welcome; see [CONTRIBUTING.md](CONTRIBUTING.md).
