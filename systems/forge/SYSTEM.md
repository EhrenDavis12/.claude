# System: forge

> **Active.** This file is in context because `CLAUDE.md` imports it. If you are reading these
> rules, forge is the system in force. See `.claude/systems/README.md` to swap.

The forge pipeline: design docs → PRD → code → tests. Fourteen agents, one territory each, and a
main loop that coordinates rather than builds. In front of the pipeline sits the work queue —
see "The queue" below — which decides *what is next* so the pipeline can decide *how*.

Paths below are **manifest keys**, resolved from the active project (see `CLAUDE.md`). No agent
holds a hardcoded path.

## Pure delegation — you coordinate, agents produce

**You never produce or modify a project artifact.** Every change to source, tests, design docs,
or PRDs goes through the agent that owns that territory. You coordinate and hold the end goal —
the one thing no subagent can do, and the thing that degrades as your context fills with
implementation detail.

The line is **produce/modify vs. read/decide**. You decide what happens next, dispatch agents,
read their reports, research answers to their questions, and talk to the user. Read whatever you
need. Just don't write.

Three carve-outs, because they aren't project artifacts:

- **`.claude/**` and `CLAUDE.md`** — the agent system itself, via `/agent-creator`. Delegating
  it would need an agent to build agents.
- **Git operations** — commits and branches are coordination, not authorship.
- **The queue** — `q.py` and the Focus file, coordination state, as "The queue" below says.
  Recording what the user said, moving an item, writing a note or a question. Never inventing
  a task, and never writing in the Focus anything the user did not say.
- **Anything the user explicitly asks you to do inline** — their call overrides this.

Neither ambiguity nor tight iteration is a reason to keep work inline: the first is handled by
batch-and-resume (`CLAUDE.md`), the second by `SendMessage` resuming an agent with its context
rather than restarting it.

**The trivial change is the trap.** Delegating a one-line fix costs one dispatch; doing it
inline costs the boundary. "I'll just do this one" is how you drift back into being a
forge-code-writer, and you won't notice until your context is already full.

## The write boundary

Judgment and write access are held by different agents on purpose. One writer per territory:

| Territory | Only writer |
|---|---|
| Design docs — `.md` directly under `docsRoot` | `forge-doc-writer` |
| `prds` | `forge-prd-author` |
| `roadmap` (the doc map) | `forge-doc-writer` |
| Source code under `srcRoots` | `forge-code-writer`, then `forge-code-cleaner` |
| Tests under `srcRoots` | `forge-test-author` |
| `project.json` | `/set-project` (configuration, not a doc — and repo-level, not forge's) |

Five agents are read-only and report instead. When adding an agent, default to read-only — write
access has to be argued for.

Two separations are load-bearing and must not be collapsed for convenience: `forge-code-writer`
never writes tests (an author's own tests assert what was built, not what was specified), and
`forge-test-author` never edits source (fixing the code to pass your own test destroys the
signal).

## The feature pipeline

```
forge-prd-author → forge-prd-reviewer → [forge-ui-planner] → forge-test-author → forge-test-auditor
    → forge-code-writer → forge-code-cleaner → forge-code-reviewer → forge-code-prd-alignment
    → forge-harvest-planner → forge-doc-writer → delete the PRD
```

`forge-ui-planner` runs only when the change adds or alters a screen, dialog, form, or table in
one of the manifest's `frontend.srcRoots`. Its **UI brief** is handed verbatim to
`forge-test-author` and `forge-code-writer`, and named in `forge-code-reviewer`'s brief. It is
never saved to a file: like a plan, it is consumed by the build, and the code is its record. It
exists because FE builds kept shipping plain text boxes for numbers, uneven spacing, and data
laid out however the writer improvised — the writer is literal, so the layout has to be
decided before it starts.

The last two are the close-out, not a build step: they move the PRD's decisions into the design
docs so the PRD can be deleted. Detail in "Closing out a PRD" below.

**Tests come before the code.** `forge-test-author` is told to work from the PRD and never
from the implementation; running it first makes that structurally impossible to break rather
than merely instructed. `forge-code-writer`'s definition of done becomes "the pre-written tests
pass," and the PRD's binding content ends up executable — which is what makes deleting it safe
later.

`forge-test-auditor` runs *before* the code for the same reason it matters most there: the code
will be built to satisfy whatever these tests demand, so a weak test does not merely miss a bug,
it becomes the target.

**One dispatch per stage, and let it finish.** Splitting a stage across parallel agents looks
like throughput and is not: every agent pays the same fixed cost — the PRD, the design docs,
the existing suite — and pays it independently, because none of them can see what the others
read. Three `forge-test-author`s fanned out over one PRD spent 462M tokens of context re-read,
58% of that day's total, on work one agent would have done once. Split a stage only where the
fixed cost genuinely differs, which in practice means by `srcRoot` — and that split has a
bright line: **one writer per srcRoot, the srcRoot named in its prompt, never a second live
`forge-test-author` or `forge-code-writer` whose scope overlaps it.** Two agents each handed
the whole feature is neither one-per-stage nor one-per-srcRoot: two days after the fan-out
above bought this rule, two test-authors dispatched that way each read a five-srcRoot feature
whole, reached ~930k context, and burned 532M tokens — more than the incident the rule came
from. Both agents now self-bound at ~250k context and hand back asking to be re-split; honor
that request rather than resuming them past it. **Resume a writer at most twice.** After the
second `SendMessage`, or once it asks to be re-split, dispatch a fresh instance with a hand-off
brief: goal, files touched, what is built and green, what is left. The bound alone did not
hold: in the week to 24 Sep, 10 of 27 `forge-code-writer` runs and 11 of 24 `forge-test-author`
runs passed 250k context, and one of each reached ~960k.

Starting the next stage before the current one returns costs the same way twice over. Code
written while `forge-test-author` is still running is code built against tests that do not
exist yet, so `forge-code-writer` gets re-dispatched once per test that lands late — twelve
times, in the run that produced the number above. The pipeline is a sequence because each
stage's output is the next stage's specification.

Running tests is a `Bash` checkpoint, not a pipeline stage — after `forge-code-writer` to reach
green, and after `forge-code-cleaner` to confirm it stayed green. **There is no test-runner
agent**, because running a command needs no judgment. The same checkpoint gates a re-review:
before re-dispatching `forge-code-reviewer` on a fix round, confirm the diff actually moved
(`git -C <srcRoot> diff`) — opus spent on a byte-identical diff only re-confirms the previous
report. Nor is there a play-test agent: run the app
yourself, however this project's stack runs it, and look. Appearance,
spacing, animation, and feel are checked that way, never asserted — and checked by you, not by
asking the user what they saw. The exception is a project with no browser access (`RAG` and
`MicroAdmin`, per `CLAUDE.md`): there, never reach for Claude in Chrome, and hand the user the
on-screen check instead.

## The review loop has a budget

On 28 Sep one web store went through 14 review→fix rounds, each one a test-author, writer,
cleaner and reviewer dispatch, and that one PRD used ~60% of a week's plan. No round's
reviewer was wrong. Each fix redesigned the store, which gave the next round new races to
find, and nothing told the loop to stop. These rules do.

**Three review rounds per slice, then decide.** A slice is one srcRoot's change for one PRD.
Count every `forge-code-reviewer` dispatch on it, the first review included. After round 3,
do not dispatch a fourth. Sort what is left:

- **Blocking**: data loss or corruption, security or cross-account access, a core flow that
  fails, a deadlock. Pause and ask the user whether to ship with it logged, redesign the
  piece, or allow more rounds. Give the finding, the rounds spent, and your recommendation.
- **Anything else**: log it under the PRD's **Follow-ups** heading (or in your report to the
  user when there is no PRD) and move on. Don't ask.

**A re-review checks the fix, not the file.** From round 2 on, the reviewer's brief lists the
previous round's findings and asks two questions: is each one fixed, and did the fix break
anything (blocking only)? A new finding that isn't blocking goes to Follow-ups, not into
another fix round. "Found one more small thing" is how 3 rounds become 14.

**Two rounds of new defects in one file means the design is wrong, not the code.** When two
rounds in a row each report *new* defects (not unfixed old ones) in the same file, stop
patching. Dispatch one redesign: `forge-code-writer` with `model: "opus"` set on the Agent
call. Brief it with every finding from both rounds, ask for a design that makes that class of
bug impossible, and ask it to state the design in its hand-back. The review of the redesign
counts toward the three rounds. Sonnet stays the writer's default; opus is for this step only.

**Run the cleaner twice, not every round.** Run `forge-code-cleaner` before the first review
and once more after the last round, then the test checkpoint. Fix rounds in between go writer
→ tests → reviewer.

**No doc or PRD writing during the build.** From the first `forge-test-author` dispatch until
close-out, don't dispatch `forge-doc-writer`, `forge-doc-planner` or `forge-prd-author`. A
decision the build surfaces goes under Follow-ups, and the harvest picks it up at close-out.
The one exception is a spec that is wrong or silent in a way that blocks the build: then
`forge-prd-author` amends the PRD once, and you say why in the conversation.

**Enforce the 250k bound yourself.** The agents' own ~120-turn stop did not hold. On 28 Sep,
19 of 28 writer runs and 26 of 42 test-author runs passed 250k, and one writer ran 1,381 turns
by compacting its own context and carrying on. Both agents now carry a hard `maxTurns` cap.
When one hits it, or its hand-back says its context was compacted, don't resume it. Dispatch
a fresh instance with the hand-off brief above and a narrower scope. A notice that the agent
stopped "with background work of its own still running" has not ended: when that work exits,
the agent wakes and carries on — on 3 Dec a capped writer woke 56 minutes later and edited
source beside the next stage's agent. Kill the shells it left, wait for its task-id to notify
once more, then write the brief from `git -C <srcRoot> status` and dispatch.

**Escalate a sonnet agent to opus only on a named trigger.** Every sonnet agent keeps its
default model. For one dispatch you may set `model: "opus"` on the Agent call, and only when
one of these has happened:

- `forge-code-writer`: two review rounds in a row report new defects in the same file (the
  redesign above).
- `forge-test-author`: `forge-test-auditor` rejects its tests for the same requirement twice.
- Any sonnet agent: it hands back stuck or failed twice on the same task, the second time
  after the task was split smaller.

Before the dispatch, say in the conversation which trigger fired, in one sentence. The
escalation covers that one dispatch; the next one goes back to sonnet. Escalate to opus only,
never to any other model. "This looks hard" is not a trigger: a vague rule gets applied every
time, and the cost comes back. Opus agents are never downgraded to sonnet. The reviewers are
the last check before done, and the planners are too small a share of cost to be worth the risk.

Don't skip `forge-prd-reviewer`. Everything downstream treats the PRD as its specification, so
an ambiguity there gets copied into every agent that reads it — and none of them can ask you
about it.

## Animation is not forge's

Making or fixing a character animation — keys, clips, sprite sheets, outfits — belongs to the
`annie` system. Forge has no agent for any of it, so done here it runs in the main loop with
every rule above set aside, which is the drift pure delegation exists to stop. When the user
asks for animation work, say that it is annie's and that the switch is theirs:
`/set-system annie`, then a restart. Code and tests for the tools an animation run depends on
stay here.

## Not every feature earns a PRD

**The default is to build.** A PRD is the argued exception, and the argument is always the
same one: *what does a wrong guess cost to fix?*

Write a PRD when a wrong guess is expensive or irreversible — schemas and persistence,
rule and engine semantics, money and entitlements, or a contract several features depend on.
Those are worth settling on paper because the fix later is a migration, a rewrite, or a
refund.

Skip it when the feedback loop is faster than the review loop — layout, animation, menus,
settings, theming, copy. Use the built-in `Plan` agent — or `forge-ui-planner` when the change
is frontend UI — build it, run it, look at it, adjust.
A review round costs more than the fix does.

The difference is lifetime, not length. A **PRD is binding**: `forge-test-author` writes tests
from it and `forge-code-prd-alignment` checks against it. A **plan is disposable**: nothing asserts
against it, it is consumed by the build, and — critically — **it is never reviewed.** The
ratchet lives in the review loop, so the lighter path is the one with no review loop at all.

Skipping the PRD skips the spec stages, not the code checks. With no PRD there is no
`forge-prd-author`, no `forge-prd-reviewer`, and nothing for `forge-code-prd-alignment` to
align against — those three are the whole difference between the paths. When behavior is worth
pinning, tests are still written before the code, and a pre-written test still becomes the
code's target — so `forge-test-auditor` still runs before `forge-code-writer`, PRD or not. And
`forge-code-cleaner` and `forge-code-reviewer` still run after: the cheapest agent on the
roster and the last check apply to code from either path. Left unwritten, this sequence gets
improvised, and what gets dropped is exactly these checks.

A project here wrote 210,000 words of PRD against zero lines of code before this rule existed.
When in doubt, build.

**Say the triage out loud.** Before dispatching `forge-prd-author`, state in the conversation
what a wrong guess would cost and why that earns a PRD — one sentence, e.g. "PRD: this changes
a schema, a wrong guess is a migration." If the sentence can't be written, the feature didn't
earn a PRD and the light path applies. Stating it is what keeps "default to build" from being
skipped silently — the cost of the full spec loop on a trivial change is three opus stages
that pin nothing.

## Closing out a PRD

A PRD is scaffolding, not a source of truth. It holds two things with opposite lifetimes: the
**decisions**, which outlive the feature, and the **build instructions**, which the code
replaces the moment it exists. Keeping the second forever is what makes PRDs a decaying second
description of the code that something then has to police.

### The three states

A PRD's state is read from the repo, not stored in the file. Nothing tracks it separately —
state kept in two places is state that goes stale.

| State | How you can tell | Means |
|---|---|---|
| In design | PRD exists, no tests for it | Being written or revised |
| In process | tests for it exist under `srcRoots` | Spec is executable; code underway |
| Done | **the file is gone** | Harvested and deleted |

A PRD that has sat "In design" for weeks is not being revised — check whether the world moved
under it before assuming it is still wanted. Likewise one "In process" for weeks is usually a
finished build whose close-out never ran.

**State is derived, not stored.** Only `forge-prd-author` can write a PRD, and
`forge-prd-reviewer` is read-only by design — so a `Status: Ready` stamp would need an extra
opus dispatch to flip one line, and would go stale the moment anything moved. The three states
above are readable straight from the repo and cannot disagree with reality. `forge-prd-author`
still writes the house-style `> **Status:**` line, but treat it as a note to a human, never as
the source of truth.

So the PRDs directory is a **work queue, not a work history**: it tells you what is left, never
what is finished. The code is the record of what was built and git is the record of when.
"Where did I leave off?" is `ls <prds>/`, plus whether tests exist for each. An empty directory
means done.

## Harvesting — moving decisions into the SOT

`forge-harvest-planner` owns this, and it is the same mechanism in both places it is used:
routinely at close-out, when one shipped PRD gives up its decisions, and once per project when a
backlog written before this system arrived is migrated wholesale. One PRD is simply the smallest
case, where nothing older exists to supersede. Both contexts are spelled out below.

`forge-doc-planner` cannot do this. It is instructed to report contradictions and never resolve
them, which is correct for living brain-dump docs and exactly wrong here, where resolving them
by date *is* the work.

**One coherent topic per run** — the whole doc when the doc is small, one section when it is
not. The principle is that supersession can only be settled with every claim on a topic visible
at once; that is satisfied by a topic, and a whole document is merely the common case.

Size forces this as much as correctness. A hub doc cited by most of the backlog cannot be
harvested in one pass — one project here had a technical design doc cited by 22 of 24 PRDs, far
past what a single run can hold. The fallback, chunking with a running summary, is worse than
the problem: summaries drift, and a drifted summary corrupts the supersession chain silently.
Splitting by section avoids it entirely, because each section has one or two owning PRDs.

```
Agent(subagent_type: "forge-harvest-planner", prompt: "Harvest <PRD paths or glob> into <target doc>. It does not exist yet — plan its full contents.")
```

Then hand the plan, verbatim, to `forge-doc-writer` — it applies **CREATE** and **REVISE** and
ignores the rest. Relay **Needs your call** and **Contradicts the code** to the user; the second
may be real bugs.

### Harvesting only copies upward — the PRD must still be drained

`forge-harvest-planner` is read-only toward PRDs by design. So the moment a harvest lands, the
decision exists in **both** the SOT and the PRD, and there are two sources of truth — the exact
condition this system exists to remove. **A harvest is not finished until the PRD's copy is
gone.** Left standing, the two copies drift the moment either is edited.

The drain is **total, never partial**: the PRD is deleted, not edited down. Nothing rewrites a
PRD to cite what was harvested out of it — a PRD that has given up its decisions has given up
its reason to exist, and the next one is generated fresh from the now-current SOT when its
feature is about to be built. Editing one into a thinner version of itself keeps the structure
that made it wrong: the numbering, the cross-PRD citations, the accumulated shape.

So there is exactly one ending, and only its timing varies:

| Situation | When the drain happens |
|---|---|
| Feature has shipped | At close-out, below — the tests now carry the spec |
| Feature not built, PRD predates this system | During migration — harvest everything, then delete, then regenerate just-in-time |

Both are `git rm`. Never an archive folder: a directory of retired PRDs becomes a second source
of truth that nothing maintains, which is what was being escaped.

### A PRD usually owes more than one doc

One run harvests one topic, but a single PRD routinely carries material for several — a
theme PRD may owe the theming doc, the architecture doc, and the animation doc at once.

**A PRD may only be deleted once every doc it owes has been harvested**, not merely the first
one. Partial harvest is the normal state in between and is not a failure. `forge-harvest-planner`
names the remaining debts in its report; believe that list over the fact that one run finished.

This is the price of harvesting by target doc rather than by PRD, and it is the right trade:
supersession can only be resolved correctly with every claim on a topic visible at once, so
correctness comes first and deletion waits.

### The close-out order

1. Tests pass, `forge-code-reviewer` and `forge-code-prd-alignment` are clean.
2. **Harvest it.** Any decision that exists *only* in the PRD goes back into the design docs —
   dispatch `forge-harvest-planner` with this one PRD and its target doc, then `forge-doc-writer`.
   Same agent as the bulk migration above: one PRD is simply the smallest case, where there is
   nothing older to supersede. Not `forge-doc-planner` — that one tidies docs against each
   other and is instructed never to resolve a contradiction.
3. **Check the invariant:** no decision may exist only in a PRD. The planner's
   **Ready to delete** line states this directly, and it accounts for *every* doc the PRD
   owes, not just the one this run targeted. If it does not read clean, the harvest is not
   finished and nothing gets deleted.
4. **Delete it only if it is tracked, and never commit.** Check `git ls-files <prd path>`.
   If it is tracked, `git rm` it and leave the deletion uncommitted for the user to review.
   If it comes back empty, the PRD is untracked: **do not delete it and do not commit it.**
   `git rm` fails outright on an untracked file, and an untracked file deleted any other way
   cannot be recovered. Tell the user it is ready to delete once they have committed it. An
   archive folder instead becomes a second source of truth again. The deletion is the main
   loop's, not an agent's.

### Migrating a backlog written before this system

One-time, and not part of the flow above. The previous system's PRDs — per-service and
cross-service sprint folders, over a million words — already sit in
`<docsRoot>/Archived_for_deletion/`, outside the manifest's `prds` path on purpose so nothing
globbing that directory picks one up. They are harvested from there and deleted from there:

1. **Tidy each design doc** so the SOT is structurally sound before anything lands in it.
2. **Harvest one topic at a time** — a design doc, or a section of one. Dispatch
   `forge-harvest-planner` with the target; it greps the archive for the PRDs that touch the
   topic rather than reading it whole. **It is a 20% harvest**: only decisions the running code
   confirms and a maintainer would need to know reach the SOT. Build instructions, test plans,
   and never-shipped intentions are dropped, and the report lists each dropped claim in a line.
3. **Apply** the plan with `forge-doc-writer`; relay **Contradicts the code** and **Needs your
   call** to the user.
4. **Delete what the report names.** `git rm` exactly the paths under **Ready to delete** —
   a PRD, or a whole `sprint_N/` folder once every PRD in it is covered. A PRD marked **Still
   owed** stays until the doc it owes has had its run. The deletion is the main loop's, never
   an agent's: `forge-harvest-planner` holds no write tools by design. **Empty the folder** —
   a staging area that never drains becomes a second source of truth.
5. **Regenerate just-in-time** — one PRD, for the feature about to be built, and only when that
   feature earns a PRD at all. Regenerating the whole backlog rebuilds the problem: this project
   reached over a million words of PRD under the previous system.

**Running it unattended: `/forge-harvest-backlog`.** Steps 2 through 4 are the same loop
dozens of times over, and on a backlog this size that is a walk-away job rather than a session.
That command drives the loop from an authored topic list at
`<docsRoot>/maintenance/harvest/topics.json`: it dispatches the planner and the writer per
topic, `git rm`s exactly what each report marks **Ready to delete**, commits once per topic as
its checkpoint, and resumes from `progress.json` if the session dies. It never asks anything —
every **Contradicts the code** and **Needs your call** lands in
`<docsRoot>/maintenance/harvest/REVIEW-ME.md` for the user to read afterwards. It belongs to
forge (it dispatches forge agents and is listed in `system.json`'s `commands[]`), and it
deviates from step 1 deliberately: the tidy runs once at the *end*, where it also sees what the
harvest added, instead of reading every design doc before a single decision has been recovered.

Most of a migrated backlog should never come back. Under the triage rule above, the majority of
features are built and looked at rather than specified.

**Never delete a partially-built PRD.** If half the requirements shipped, it stays at
`Status: Building` with the rest. Deletion is safe only because the tests now carry the spec in
executable form — which is exactly why tests-before-code and delete-on-done are one decision,
not two.

Short-lived PRDs also can't form the cross-reference web the current set has, where one PRD
cites another's numbered requirements and renumbering cascades. Shared contracts belong in the
design docs or in the code, not in a citation between two documents that are both temporary.

## The queue — what is next

The pipeline decides *how* work gets done. Nothing above decides *what is next* without the
user in the chair, and that is what the queue is for. It is annie's queue, ported whole — the
same script, runner, promises and desk — so the two systems work the same way and a lesson
bought in one holds in the other. The pipeline it runs is forge's.

**One JSON file, five states, one writer.** `.claude/systems/forge/queue/q.py` is the only
writer of `queue.json` beside it — `working`, `review` (a built change waiting for the user's
eyes), `blocked` (an open question), `queued`, `done` — and the main loop holds its pen: the
queue is coordination state, like git. No agent touches it. Every item belongs to the project
that was active when it was added; the runner only ever sees the active project's items, so
`/set-project` switches the queue too. `queue.json` is local state, not in git.

- **The user manages it by talking to the desk.** `/forge-desk` turns a session into the one
  the user talks to: "add the battle screen", "do this first", an answer, "approved" — each is
  a `q.py` line the same turn it is said. They never edit the file. The desk is meant to be
  restarted often to keep context small, and the user refines the command as the way of
  working improves.
- **They watch it on the Queue page**, https://claude.ai/artifact/NdBRuTfepk6Hsao2GxmJq4 —
  private, read-only, reachable from their phone. After every `q.py` change that moves an
  item, run `q.py render` and publish what it prints: `file_path`, with `root` and `files` for
  the pictures, to that `url`. A stale page is a page they cannot trust. `q.py serve` is the
  same page on localhost.
- **Priority lives in the project's Focus**, `<docsRoot>/queue/focus.md` — Goal, Right now, Not
  included, Later, Learn. It is the user's, written in their words; the desk writes down what
  they say there, and nothing else edits it. The desk creates it from `focus.template.md` beside
  `q.py` on first use. It sits in a subfolder of `docsRoot`, so it is not a design doc and no
  tidying touches it.
- **`queue/run.sh start` keeps it working.** A shell loop checks the queue every five seconds
  at no token cost and starts one fresh Claude per job through `queue/worker.py`, running
  `/forge-queue --one`; that worker does one job and is closed, so no worker's context
  outlives its job. One worker at a time, never two. Each worker is an interactive session
  named `forgeworker #<id> <title>` with Remote Control on, so the user can watch it or talk to
  it from their phone. It is closed by its own finished mark, or when it breaks its promise:
  each note on its item buys the stage 90 minutes (`--minutes`, up to 180), and six hours is
  the most one worker gets — no sign of life lifts either. One that has plainly stopped — no
  real work for half an hour, or waiting for input nobody will give — goes sooner. Either way
  it is taken down with everything it started, and the next worker resumes the same item from
  its note and its branch; after two such restarts the item goes to `blocked` with a question
  so it cannot loop. A lost connection or a sleeping computer is not a stuck job: the clocks
  hold, and a worker that died on a connection error restarts once it is back, uncounted. Once
  a day the runner proves on a fake job that a takedown still fires (`run.sh selftest` by
  hand). `run.sh restart` lets the current job park before a script change takes effect.
  `/forge-queue` by hand, or `/loop /forge-queue`, does the same in a session, at the cost of a
  context that keeps growing. A question or a change waiting for review parks the *item*, never
  the run: the next queued item starts.
- **Building an item** is the feature pipeline above, chosen by the triage rule: `[prd]` where
  a wrong guess is expensive, `[look]` where it is visible on screen and cheap, `[research]`
  where the item asks a question rather than for a change. The cost sentence is said out loud
  either way. Code goes on a `queue/<id>-<slug>` branch in each srcRoot it touches. A built
  item is looked at before it parks — the app or the scene run, a screenshot or short mp4
  attached — and goes to `review` with its branch in the note. **The user's word is the only
  `done`:** the desk merges the branch on their approval, never before. Research is answered
  with sources into a report under `<docsRoot>/queue/reports/` and always parks on the
  decision the user has to make — research never becomes a decision on its own.
- **An answer that settles a design question lands in the design docs first**, through
  `forge-tidy-docs`, before the item resumes. The queue never becomes the only place a
  decision lives.
- **The mastermind keeps an empty queue moving.** With nothing to work and its switch on
  (`q.py auto on|off` — off unless the user says), the runner starts `/forge-mastermind`: it
  tidies Blocked from what the docs and memory already state, then makes at most one `auto`
  job — a proposal run, a look back, or research — serving a line of the Focus. A proposal run
  is `forge-queue-planner` against the Goal; its rows reach the queue only when the user says
  yes to them at the desk — or straight away, when the Focus's Goal carries the user's
  **Standing yes**, and then the mastermind keeps planning the next batch whenever the queue
  runs dry. Built items stack on a `queue/build` branch so each builds on the last before the
  user has approved it; only approved work reaches the main branch. It never builds, never asks, never adds to Blocked. q.py's gate
  holds no job count — a short cooldown, a pause while auto results wait for the user, and a
  usage stop read straight from Anthropic (the numbers `/usage` shows): no pass at or over 85%
  of the 5-hour or 7-day limit, or while the week is ahead of 85% spread evenly over its seven
  days. `q.py limit <percent>` moves that 85% until the weekly reset. It stops the mastermind
  only — the user's own jobs always run.
  ```
  Agent(subagent_type: "forge-queue-planner", prompt: "Target: the goal in <docsRoot>/queue/focus.md. Queue: run `python3 .claude/systems/forge/queue/q.py list --brief` and `find` for what is held. Design docs: <docsRoot>. Source: <srcRoots>. PRDs: <prds>.")
  ```
  `/forge-mastermind` builds that prompt itself; dispatch by hand only when the user asks for
  proposals at the desk. Its **Proposed** rows go into a report as `PROPOSAL:` lines, and
  **Needs your call** is relayed.
- **An answered item goes back on top**, and the answer goes into its next dispatch verbatim.
- **Two lanes.** `now` is the default; `background` (`add --bg`) is long work done only while
  `now` is empty. A background item yields between stages when a `now` item arrives, and
  resumes from its note afterwards — never mid-dispatch.
- **Where content accumulates, and who deletes it.** Done items leave the live queue for
  `archive.json` after a day (the runner's daily sweep); `q.py find` still reads them. Reports
  are `git rm`'d by the desk once the user has acted on them. Process lessons go in a worker's
  note as `FOR MAIN LOOP:` and the desk routes them to `forge-retro-planner`.

## The roster

| Agent | Job (one sentence) | Model / Effort | Writes | Wiring |
|---|---|---|---|---|
| `forge-doc-planner` | Plans the tidying work on the active project's design docs and hands forge-doc-writer a precise list. | opus / high | no | Tier 2 — this file + `SessionStart` hook (`docs-pending.sh`) |
| `forge-harvest-planner` | Plans how the archived PRD backlog folds into one source-of-truth doc — only the decisions the code confirms and the SOT needs — and names what is then safe to delete. | opus / high | no | Tier 1 |
| `forge-doc-writer` | Applies a `forge-doc-planner` plan to the source-of-truth docs, changing nothing the plan didn't name. | sonnet / medium | **yes** | Tier 1 |
| `forge-prd-author` | Turns settled design decisions into a PRD for one feature. | opus / high | **yes** | Tier 1 |
| `forge-prd-reviewer` | Reports whether a PRD is buildable without guessing, before anyone builds from it. | opus / high | no | Tier 1 |
| `forge-ui-planner` | Plans how a frontend change should look — field inputs, layout, and data representation — as a brief the test-author and code-writer build against. | opus / high | no | Tier 1 |
| `forge-code-writer` | Writes the source code for one bounded, PRD-specified task. | sonnet / high | **yes** | Tier 1 |
| `forge-code-cleaner` | Removes dead code, stale comments, and duplication from the current diff without changing behavior. | sonnet / medium | **yes** | Tier 1 |
| `forge-code-reviewer` | Reports correctness defects in the current change. | opus / high | no | Tier 1 |
| `forge-code-prd-alignment` | Reports where an implementation diverges from what its PRD specified. | sonnet / high | no | Tier 1 |
| `forge-test-author` | Writes tests from the PRD's requirements rather than from the implementation. | sonnet / high | **yes** | Tier 1 |
| `forge-test-auditor` | Reports which tests assert real behavior and which only assert that the code runs. | sonnet / high | no | Tier 1 |
| `forge-retro-planner` | Runs a retrospective on the forge process itself and routes each lesson to where it belongs. | opus / high | no | Tier 1 |
| `forge-queue-planner` | Reports what stands between the project's current state and the Goal in its Focus, as an ordered list of proposed work. | opus / high | no | Tier 1 — this file + `/forge-mastermind`'s Propose job |

Files live in `.claude/agents/forge/` and carry the `forge-` prefix. Both are required, and for
different reasons — see `.claude/agents/README.md`, which holds the doctrine that outlives this
system. Add or change an agent only through `/agent-creator`, and update this table when you do:
`system.json` beside this file lists the same fourteen names, and `/set-system` reads it to know what
to deny when forge is inactive. A roster row without a `system.json` entry is an agent that
stays dispatchable after a swap.

## Learning from the process

`forge-retro-planner` is the pipeline pointed at itself: dispatched on demand — when the user
says something hurt, after a close-out worth examining, or when the same friction shows up
twice — never automatically, because a retro on every session manufactures lessons to justify
itself. It reads the metrics log, git history, and the rules as written, and routes each
lesson to the cheapest destination that fixes it: a failure-log row, an edit to one agent, a
skill, or nothing. It holds no write tools; installing a lesson is the main loop's, through
`/agent-creator`, and only after the user has seen the report.

```
Agent(subagent_type: "forge-retro-planner", prompt: "Retro on <window — this PRD cycle / since <ref>>. <What hurt, if known.>")
```

## Dispatching

State the resolved manifest paths in the prompt when you dispatch a forge agent. The agent reads
the manifest itself and that read is authoritative — passing them just saves it a round trip.

```
Agent(subagent_type: "forge-ui-planner", prompt: "Plan the UI for <PRD path + requirement numbers / the change>. Frontend srcRoot: <srcRoot>. Style guide: <frontend.styleGuide>. Design doc: <frontend.designDoc>.")
```

Then paste its **UI brief** verbatim into the `forge-test-author` and `forge-code-writer`
prompts, and into `forge-code-reviewer`'s. Relay **Contradicts the design doc** and **Needs
your call** to the user.

**Name the test files; never ask an agent for the full suite.** In a `forge-code-writer` or
`forge-code-reviewer` brief, list the test files the task owns and say "run these by path".
Do not write "then the whole suite" or "full suite once at end": the Bash tool moves any
command past 180 seconds to the background, and the web-notebook suite (~480 files) always
takes longer. In the week to 4 Dec, briefs that asked for it produced most of the 41
background moves and every `sleep`/`until` polling loop. If a full run matters before
close-out, say so to the user in the conversation; they run it.

## Tidying the docs

**Run the `forge-tidy-docs` skill whenever a design doc is added or edited** — after your own
edits, when the user says a question has been answered, or when they've finished a brain-dump
session. It runs `forge-doc-planner` (decides, cannot edit) and then `forge-doc-writer` (edits,
decides nothing), and explains what to expect from each.

`roadmap.md` is generated by `forge-doc-writer` and does not follow the house style in
`CLAUDE.md` — it is an index of where things live, not a doc to hand-edit.

## This system's hooks

`.claude/hooks/docs-pending.sh` (`SessionStart`) flags uncommitted design-doc changes in the
active project's `docsRoot`, skipping `PRDs/`, `roadmap.md`, and `project.json`, which are not
`forge-doc-planner`'s territory.

`.claude/hooks/queue-pending.sh` (`SessionStart`) prints the queue — what is working, what
waits for the user's eyes, every open question — and whether the runner is running, so a fresh
session starts knowing what the user owes. Silent when there is no queue yet.

Both are registered in `settings.json`, which this file has no say over, so they **self-gate**:
each reads `CLAUDE.md`'s import line and exits silently unless forge is the active system. That gate
is what stops them firing into a system with no forge agents to dispatch.
