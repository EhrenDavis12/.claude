---
name: agent-builder
description: The design record for this repo's agent system — how the flow is meant to work, what each agent is for, and the hard-won rules behind the current shape. Use before proposing any change to how agents work together: a new stage, a changed pipeline, a rethought document type, or "should this be an agent at all?" Read it to check a new idea against the design intent before building; it explains why the system looks like this, which the individual agent files deliberately do not. Not the installer — /agent-creator gates and wires an individual agent once the idea survives this file.
---

# Agent builder — how this system is designed to work

This is the **design memory**. Individual agent files say what each agent does; none of them
say why the set is shaped this way, so that reasoning used to live only in conversation and
had to be rebuilt every time. Read this before changing how agents work *together*.

**Two skills, different jobs — keep them that way:**

| | `agent-builder` (this file) | `/agent-creator` |
|---|---|---|
| Answers | "Does this idea fit how we work?" | "Is this agent built and wired correctly?" |
| Scope | The flow, the layers, the principles | One agent: gates, tools, tier, install |
| When | Before proposing a change | Once the idea survives |

Ideas come here first. Construction goes there. If you find yourself restating gates from
`/agent-creator` here, or design rationale from here in there, they are drifting — stop.

## The three layers

Everything in this repo is one of three things, and most mistakes are content sitting in the
wrong one:

```
SOT (design docs)   "what are we building, and why does it work this way"   permanent
      │
      ▼
PRD                 "what am I building now, and when am I done"            temporary
      │
      ▼
Code + tests        "how, exactly"                                          permanent
```

**The three-way test.** For any line of content:

- True even if this feature were never built → **SOT**
- Only true while this chunk is being built → **PRD**
- The code states it more precisely than prose can → **code**

A PRD is a **translation layer**, not a second source of truth. It slices one chunk out of the
SOT, sequences it, translates it into buildable work, and says what "done" means. It **cites**
decisions and architecture; it never **makes** them.

A PRD written before its SOT was trustworthy will hold decisions anyway. Getting back to the
shape above is two steps, and the second is the one that gets forgotten:

```
harvest   forge-harvest-planner → forge-doc-writer    decisions land in the SOT
drain     git rm                                      the PRD's copy stops existing
```

**Harvest without drain is duplication, not migration.** The drain is total — the PRD is
deleted, never edited into a thinner version of itself. A PRD that has given up its decisions has
given up its reason to exist, and editing one down preserves the structure that made it wrong:
the numbering, the cross-PRD citations, the accumulated shape. The replacement is generated
fresh from the current SOT when its feature is about to be built — if that feature earns a PRD
at all.

**Architecture is global, so it lives in the SOT — never in a PRD.** This is the line that
matters most. Per-feature architecture is how 24 PRDs came to cite each other's numbered
requirements, so renumbering one cascaded into three and a single revision took days. Shared
contracts belong in `Tech Design.md` or in the code.

## What each agent is for

| | Agent | Its one job |
|---|---|---|
| **Docs** | `forge-doc-planner` | Decides what the docs should say |
| | `forge-harvest-planner` | Decides what a PRD's decisions add to the docs, and what they replace |
| | `forge-doc-writer` | Writes it. Decides nothing. |
| **Spec** | `forge-prd-author` | Turns settled decisions into one PRD |
| | `forge-prd-reviewer` | "Is anything still unclear *and expensive*?" |
| **Code** | `forge-ui-planner` | Decides how a frontend change looks before it is built |
| | `forge-code-writer` | Builds one PRD task |
| | `forge-code-cleaner` | Deletes the leftovers |
| | `forge-code-reviewer` | Hunts bugs |
| | `forge-code-prd-alignment` | "Did we build what we said?" |
| **Tests** | `forge-test-author` | Writes tests from the spec, not the code |
| | `forge-test-auditor` | "Do these tests actually test anything?" |
| **Queue** | `forge-queue-planner` | "What stands between here and the goal?" — proposes; never builds |

The pattern repeats per territory: **one agent thinks, one agent writes, one agent checks.**
The thinker never holds a pen, so a bad idea cannot reach a file directly. Agent names carry
their phase (`forge-code-prd-alignment`, not `forge-prd-alignment`) because the phase is the
first thing you need when reading a pipeline.

## The order: tests before code

```
prd-author → prd-reviewer → [ui-planner] → test-author → test-auditor → code-writer
    → cleaner → code-reviewer → code-prd-alignment → harvest → delete PRD
```

Tests are written from the PRD **before the implementation exists**. That is not a style
preference — it converts the pipeline's load-bearing separation from an instruction into a
physical fact. `forge-test-author` is told never to work from the implementation; if there is
no implementation, it cannot. The PRD's binding content becomes executable, which is what makes
deleting the PRD safe afterward: the spec does not vanish, it changes form into something that
cannot silently drift from the code.

Consequences worth remembering:

- `forge-test-auditor` moves **before** the code. The code gets built to satisfy these tests, so
  a weak test is not a missed bug — it is a target, and the flaw gets implemented on purpose.
- `forge-code-writer`'s definition of done becomes "the pre-written tests pass", and its new
  failure mode is *satisfying the assertion without implementing the behavior*.
- `forge-code-prd-alignment` narrows to the two things a green suite structurally cannot catch:
  requirements with **no test at all**, and code built **beyond what was asked**.
- It gives you a measured one-shot rate — did the code pass first run? — which is the honest
  version of the confidence score that was considered and rejected.

**What is deliberately not an agent here:** running tests (whatever the stack's test command
is, it is a `Bash` checkpoint — no judgment involved) and play-testing (the `/run` skill, and
better done by a human looking at the screen).

## Which tests are worth writing

Match the test to what a wrong answer costs — the same reversibility axis that decides whether
a feature earned a PRD at all. One principle, two applications.

These are properties of tests, not framework names. **Agents stay stack-agnostic**: they
resolve these into the actual tooling via the manifest's `stack`, the project's testing policy
if it declares one, and the conventions of the tests already in the repo.

| Kind | Verdict |
|---|---|
| Static analysis / linting | Always. Effectively free. |
| **Fast isolated tests over pure logic** | The default and most of the value |
| **Property/invariant tests** | Highest value per line for rules and state machines — covers a space you cannot enumerate |
| Rendered-component tests | Only where a wrong guess is expensive. Never for appearance |
| **Pixel-snapshot tests** | Only where the visual design is settled. Otherwise every unrelated change invalidates them |
| End-to-end on a real device | One smoke test, late, on request |
| Play test | Free, irreplaceable, and the user's — not an agent's |

## The question loop

Agents cannot ask questions mid-run. This is the loop that resolves that, and every box is
load-bearing:

```
  Agent hits a question reading cannot settle
              │
              ▼
  Finishes everything else, returns ONE batch of questions
              │
              ▼
  Main loop answers what research can settle — most of them
              │
              ▼
  Asks the user only the intent questions            ◄── user is asked once
              │
              ▼
  forge-doc-planner: turns the answer into a REVISE finding —
    the new text, AND every old passage it supersedes
              │
              ▼
  forge-doc-writer: applies it exactly. Old wording deleted.
              │
              ▼
  SendMessage resumes the SAME agent, memory intact
              │
              ▼
  Agent cites the doc and carries on
```

Two things people get wrong here:

- **The planner is not skippable.** The writer only applies a list and may invent nothing. The
  planner is what sweeps every doc for wording the new answer contradicts — the step that
  keeps docs from arguing with themselves.
- **Resume, never re-dispatch.** `SendMessage` keeps the agent's partial work. A fresh `Agent`
  call re-reads everything and discards what it figured out: full price twice, for less.

## The queue in front of the pipeline

The three layers say what is being built and how. None of them says **what is next** — that
came from the user, every session. The work queue (`.claude/systems/forge/queue/q.py`, its
runner, and the `/forge-desk`, `/forge-queue` and `/forge-mastermind` commands, described in
forge's `SYSTEM.md`) is the intake layer in front of the pipeline. It is annie's queue ported
whole, so both systems are run the same way; it was checked against "Using this file" again
when it was ported:

- **Which layer?** None of the three. It is coordination state, the same class as git, and
  the main loop holds its pen through one script. That is the one carve-out it needs.
- **Does it add a loop?** Two. The runner's — claim the top item, build, park, repeat — exits
  when nothing for the active project is queued; a parked item parks the item, never the run.
  A worker's own life is bounded by its notes' promises and a six-hour ceiling, and an item
  taken down twice is blocked so it cannot loop. Both guards are proved to fire by the daily
  self-test, not assumed.
- **Does it add a place where content accumulates?** Three, each with a named deleter. Done
  items leave for the archive after a day. Reports are `git rm`'d by the desk once the user
  has acted on them. Process lessons in `FOR MAIN LOOP:` notes are stripped by the desk as it
  routes them. Nothing is checked off; finished things leave.
- **Does it overlap the roster?** `forge-queue-planner` proposes work against a goal — the
  built-in `Plan` plans one task, `forge-doc-planner` tidies docs. The mastermind dispatches it;
  triage and bookkeeping are main-loop research and stay there.
- **Is it a system?** No. Systems are exclusive, and the queue's whole job is to dispatch
  forge agents — a peer system would be denied every one of them. It is a phase word, not a
  prefix: `forge-queue-*`, `forge-desk`, `forge-mastermind`.

Three decisions worth remembering the reason for. **Proposals are never built from on their
own** — the mastermind's proposal run lands in a report, and its rows reach the queue only on
the user's yes at the desk, because the most expensive dispatch on the roster should be judged
before what it says is acted on. **An answer to a blocked question goes to the design docs
before the item resumes** — otherwise the queue becomes the only place a decision lives,
which is principle 7 broken by a file that was meant to be scaffolding. And **the user's word
is the only `done`** — a built item parks in review with a picture and its branch, and the
desk merges only on approval, because a green suite says nothing about whether it looks or
feels right.

## The second system: annie, and why it is forge reversed

`annie` is the animation studio (`.claude/systems/annie/SYSTEM.md`). It exists because
animation work under forge had to ignore every forge rule and used none of its agents, so all
of it ran in the main loop. It was checked against "Using this file" before it was built:

- **Which layer?** None of the three. An animation has no SOT → PRD → code chain; it has a
  recipe (a skill, permanent), a **shot brief** (temporary, the PRD's cousin) and the artifact.
  The brief is never kept and nothing cites it, for the reason PRDs are deleted.
- **Why reviewers where forge has planners?** Forge can make the spec executable before the
  code exists. Nothing can assert that an animation looks right, so correctness is only visible
  in the output — the reviewer case in the doctrine. One planner sits in front (the brief),
  because the costliest mistake is a wrong direction; three reviewers sit behind, one per
  artifact: key, clip, sheet.
- **Does it add a loop?** Three, each with a budget written in `SYSTEM.md` — edits per key,
  takes per clip, review rounds per sheet — and a named thing that happens when it is spent.
  The fourth loop, passes in front of the user, exits on their word alone.
- **Does it add a place where content accumulates?** No new one. Lessons go to the recipe
  through `skill-improver`, which rewrites in place; the scorecard is the recipe's own.
- **Why roles, not recipes, as agents?** An agent per recipe (idle, action, armor) would be an
  agent per project detail — principle 8. Key, clip and sheet appear in every recipe; the
  recipe is handed over by path.
- **What is deliberately not an agent:** a check runner (one command), a chart keeper
  (coordination state), an installer, a retro agent (`skill-improver` covers it), and an outfit
  artist until its recipe's method has been proved on one action.

The limit to remember: **an agent cannot watch a video.** Every animation the user rejected had
passed a check on stills. The sheet reviewer is therefore built around neighbouring-frame
comparison and reports what it could not check; the user's eyes stay the last gate.

## Principles

1. **One job, one sentence.** If it needs "and also", it is two agents or one is unneeded.
2. **Judgment and write access live in different agents.** Enforced by `tools:`, not by
   politeness. Default new agents to read-only; write access is argued for.
3. **Planner before a destructive write. Reviewer after work whose correctness is only visible
   in the output.** Wanting both usually means the worker's territory is too big.
4. **Every loop needs an exit condition** — see the failure log below.
5. **The default is to build.** Specification is the argued exception, and the argument is
   always *what does a wrong guess cost to fix?* Expensive or irreversible → spec it.
   Cheap and visible at runtime → build it and look.
6. **Revise in place; git is the audit trail.** Never keep a decision log in prose.
7. **Nothing may exist in only one place downstream.** A decision living only in a PRD is
   misfiled, because PRDs are deleted and the SOT is not.
8. **Agents are stack-agnostic; projects are not.** An agent names the *property* it wants —
   fast, isolated, asserts behavior — never a framework, command, or file extension. Anything
   true only of the current project's tooling belongs in that project's manifest, which is how
   the same roster serves the next project without an edit. The tell: if swapping the project
   would make a sentence in an agent false, that sentence is in the wrong file.

## The failure log

Every rule above was bought. Keep this list — it is the part that stops a "clean idea" from
reintroducing a solved problem.

| What happened | The rule it bought |
|---|---|
| PRDs reached **210,000 words against zero lines of code** — 10× the design docs they came from | A PRD should be shorter than the code it specifies |
| `forge-prd-reviewer` asked *"could the writer finish without guessing?"* — a bar with no floor, since unspecified states are combinatorial. Every review found more; every revision grew the PRD | Price the guess. Block only on expensive or irreversible. **Empty blocking list = ready, stop** |
| `Tech Design.md` reached **89% `## Decisions`** — the ledger ate the document, and the prose above contradicted the entries below | No decision log. Rewrite the prose, delete what it supersedes |
| Decisions the user settled lived **only inside PRDs**; two PRDs even carried a section admitting content was owed to the design docs, and it was never routed back | The question loop above, and: harvest a PRD before deleting it |
| PRDs cited each other's numbered requirements, so one revision cascaded through three documents | Architecture goes in the SOT. A PRD never cites another PRD |
| `forge-prd-author` had `Write` but no `Edit`, so every revision rewrote a 12,000-word file whole — and overran `maxTurns: 80` at 81 turns | Writers that revise large files need `Edit`. Check tools against what the body actually instructs |
| The inactive `direct` system still taught the old house style, so a swap would have silently restored it | A convention change must be applied to **every** system, not just the active one |
| An "85% confidence of one-shot completion" grade was proposed as a PRD gate, with looping until it passed | Rejected. An uncalibrated number the reviewer both assigns *and* uses to decide whether to loop again is the ratchet with a lab coat on. **Measure the one-shot rate after building; never predict it before** |
| A `Status: Ready` stamp was specified before noticing `forge-prd-reviewer` is read-only and could not write it | **Derive state from the repo, never store it.** Before adding a status field, name the agent whose tools can actually set it |
| Test-runner and play-test agents were proposed | Refused. Running a command needs no judgment, and `/run` already covers play-testing. **If a proposed agent's job is one deterministic command, it is a `Bash` line** |
| Writing the test-strategy rules put Flutter and Dart names — widget tests, golden files, `flutter test` — straight into agents meant to serve any project | Agents name test *properties*, never frameworks. Stack specifics come from the manifest. Written the same day the rule was violated, which is how easily it happens |
| The first harvest copied decisions into the SOT and **removed nothing from the PRDs** — four files came out byte-identical, so every harvested decision then existed in two places | A migration is copy **plus drain**. When designing any move between artifacts, name what removes from the source; the agent writing the destination cannot, and read-only-toward-the-source is usually why |
| The fix for that was a "slim the PRD" step, built into `forge-prd-author` before anyone asked what it was for. It had no use case: shipped PRDs delete, migrated ones are regenerated, and new ones never accumulate decisions to drain | Before building a repair path, check every column of the table it serves. A step that is off the steady-state flow is migration tooling at best — and permanent doctrine is the wrong place for it. Deleted the day after it was written |
| The close-out order assumed one PRD owes one doc. The first real PRD owed three | Harvesting by target doc is what makes supersession correct, so deletion waits until *every* owed doc is harvested. Partial harvest is the normal in-between state, not a failure |
| Dissolving one doc's `## Decisions` orphaned **nine references to it from three other docs** — the plan changed a heading without looking for who pointed at it | A plan that moves, renames, or dissolves a heading must grep for its callers and repoint them **in the same plan**. A follow-up run leaves the docs knowingly broken in between, and that state gets committed. Generally: **when a change alters a name others use, the plan owns the callers too** |
| Every agent shipped with `maxTurns: 80` copied from the first file; 60 of 381 logged runs blew past their caps — 73% of code-writer runs, one at 3.8× — and none was stopped. The caps also sat *below* the observed medians, so had they ever fired they would have killed the majority of real work | A guard nobody has seen fire is not a guard. Verify an enforcement mechanism fires once before relying on it, and derive its threshold from the metrics log, never by copying the last agent's |
| "One dispatch per stage" was written Monday evening, after three fanned test-authors burned 462M tokens; by Wednesday two test-authors fanned on a five-srcRoot feature had burned **532M** — the rule's own escape hatch ("split by srcRoot") read as license, since neither dispatch was one-per-stage *or* one-per-srcRoot | An exception inside a rule needs its own bright line, or it is the hole the pressure finds. The split now means: one writer per srcRoot, named in the prompt, never two live in one |
| Two fixes for that same Monday incident shipped 60 seconds apart: removing `Bash` from `forge-test-author`'s tools held 23/23 runs; the prose rule aimed at the main loop was violated within 48 hours at larger scale | When a fix can be structural — a tool removed, a hook, a permission — prose addressed to the main loop under cascade pressure is not a substitute. Prefer the mechanism that has been seen to fire |
| The metrics README carried a "drowning in context" diagnostic with 17 triggering runs in the log, and a cap-sizing procedure never once applied — rules with no one assigned to run them | A report nobody runs is a rule that cannot fire. Every diagnostic names its consumer; `forge-retro-planner` is the roster's |
| Five PRDs were built over four weeks and **none was ever deleted** — `git log --diff-filter=D` over all history returned nothing. Two invisible causes: `git rm` **fails outright on an untracked PRD** and commits are batched, so PRDs were untracked exactly when close-out arrived; and others never reached close-out because the session ended inside the code-reviewer fix loop at 23:30 on a 1044M-token day | A terminal step must be written against the repo state it actually meets, not the tidy one — check the command runs before making it doctrine. And: **the last step of a pipeline needs a trigger that fires at session start, not at work's end.** "Done" becomes true at the end of the most expensive day, which is when it is least likely to be noticed |
| `forge-prd-author` was told "never cite another PRD — a citation to one rots", but the agents writing code and tests never got that rule. 160 source files, 20 of them test *names*, ended up citing PRD paths, so deleting a PRD would dangle every one | When a rule exists because an artifact is **temporary**, it binds every agent that can write a reference to it, not just the one that writes the artifact |

The pattern under most of these: **append-only accumulation instead of revision.** Nothing was
ever rewritten, only added to — in PRDs, in Decisions sections, in review findings. When a new
idea means "we'll also record X", check whether X ever gets deleted, and by whom.

## Using this file

When an idea for the flow comes up:

1. **Which layer does it touch?** SOT, PRD, or code. Ideas that blur two layers are usually the
   problem.
2. **Does it add a loop?** If so, name its exit condition before anything else.
3. **Does it add a place where content accumulates?** Name who deletes from it.
4. **Does it overlap the chart above?** Trigger *or* territory overlap means it is an edit to an
   existing agent, not a new one.
5. **Does the failure log already cover it?** Re-solving a solved problem is the common case.
6. Only then, `/agent-creator` to build and wire it.

Keep this file current. When a rule is bought with real pain, add the row — the log is worth
more than the principles, because principles get re-derived and scars do not.
