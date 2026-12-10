---
name: ship
description: Take finished work from the working tree to a reviewed, green pull request — branch, push, open the PR, run a fresh-context review over it, apply the fixes, push again, and report. Use when a coherent piece of work is done and ready for Brendan to look at. Merges only on CLAUDE.md's conditions; otherwise leaves it to him.
---

# Ship a piece of work

Turns a finished change into a pull request that has already been reviewed and
corrected, so what Brendan opens is the second draft rather than the first.

**Whether this merges is decided by what the PR has to say, not here.**
`CLAUDE.md`'s working-style rule governs: all three declaration fields present
and reading `none`, and CI green on every check -- merge it; a non-empty field,
a missing field, or a check that is red or still running -- stop, and it is
Brendan's.

This file used to read "this never merges", and the reasoning behind that
sentence is worth keeping even though the rule changed: the value of the
exercise is catching what I got wrong, and I am the wrong person to judge
whether my own fix for it was right. That is what the three fields are *for*.
A review finding that was fixed cleanly leaves `DEVIATIONS: none` and merges;
one I am not sure about leaves the field non-empty, which stops the merge --
so the judgement I am bad at is the one I have to write down rather than make.
`loop/cook-ingredients-v1/PLAN.md` recorded this supersession before this file
caught up with it.

## When

One PR per **coherent piece of work**, not per commit. A commit series that
belongs together — a domain change, its schema, its UI, its tests — is one
pull request. `CLAUDE.md` asks for small reviewable changes; that means small
*pull requests*, not one per file touched.

Do not use this for a one-line typo fix Brendan asked for mid-conversation.
Push that to `main` and tell him.

## First, ask whether anything else should ride along

Everything below this line is **shared**: one full suite, one pull request,
one fresh-context review, three CI jobs, one merge, one version bump, one
promotion, one install. Everything above it was **per-feature**: a branch,
the edit, that feature's own tests run focused.

Each feature currently pays for the shared half by itself, and the shared half
is where nearly all the time goes. So before taking a single shared step, ask
Brendan — with `AskUserQuestion`, since he is usually reading from his phone:

> This is ready to ship. Anything else you want bundled into the same pull
> request and the same release, or does this go alone?

Three answers to handle:

- **"Also build B here."** Build it on its own branch in its own worktree,
  then merge both into an integration branch. Development stays separate; the
  shared half runs once.
- **"I'm building B in another session."** Wait for that session's branch,
  then integrate both. Two sessions must not edit one checkout — `docs/ORCHESTRATION.md`
  allows concurrent lanes only where their file sets are disjoint, and one
  checkout is the overlap it forbids. Separate worktrees, then integrate.
- **"Alone."** Carry on to step 1.

The features need nothing to do with each other. Two unrelated changes in one
pull request is the point, not a compromise.

**Keep one commit series per feature, never a squashed bundle.** Both `git
bisect` and a single-feature revert depend on it, and so does the escape
hatch, which is the part that makes bundling safe to offer: **if one feature
turns out to need rework, re-cut the integration branch without its commits
and ship the rest.** A bundle with no way out would trade Brendan's time for
his ability to ship a fix today.

Two things bundling does not change. Each feature's own tests are still
authored and run with that feature, before this point — `CLAUDE.md` rule 5 is
untouched, and what gets shared is only the full suite and CI. And the
declaration block covers the whole bundle, so a non-empty `DEVIATIONS` or
`BLOCKED` on any one feature stops the merge for all of them; the answer then
is to unbundle, not to argue.

Never bundle without asking. Silently batching would turn "ship this one fix
now" into a wait on unrelated work.

## Steps

### 1. Make sure it is actually finished

Before branching, from the repository root:

```bash
dart format . && flutter analyze
flutter test --exclude-tags render,live --file-reporter json:test-report.json > /tmp/hearth-test.log 2>&1; echo "EXIT: $?"
HEARTH_RENDER=1 HEARTH_RENDER_DIR=/tmp/gallery flutter test test/render --tags render --file-reporter json:render-report.json >> /tmp/hearth-test.log 2>&1; echo "EXIT: $?"
dart run tool/check_suite_coverage.dart test-report.json render-report.json --not-run=test/integration
```

**Three commands because CI runs three**, and a local gate that tests
something different from CI is a local gate that lets CI find things. The tag
exclusion, the separate gallery run and the `--not-run` are each what the
workflow does; run them any other way and the `--not-run` path in particular
is never exercised locally at all.

**Read the exit code, never the tail alone.** `flutter test | tail -3` reports
the *tail's* status — a suite can fail and the pipeline still succeed. That is
not hypothetical: it is how a commit with a failing test got made in this repo
and had to be amended.

The `--file-reporter` form is not optional, and this skill used to omit it:
without a report there is nothing for `check_suite_coverage.dart` to read, and
`CLAUDE.md` is explicit that until that check has run, a green suite is
evidence about *part* of the suite.

If the change touched `supabase/`, the **local** half belongs here:

```bash
supabase db reset
docker exec -i supabase_db_hearth psql -U postgres -d postgres \
  -v ON_ERROR_STOP=1 < supabase/tests/schema_guards.sql
```

**The push to a hosted project does not. It happens after branching, in step
2.** This step used to run `supabase db push` under the heading "Before
branching", naming no project — so it went to whatever
`supabase/.temp/project-ref` happened to hold, which is gitignored,
per-machine, and invisible to the repository. On a checkout linked to prod
that is `/ship` writing a migration into the phones' database from an
unbranched tree, with no backup: `CLAUDE.md` rule 9 ("a feature branch never
pushes to prod") and rule 10 (back up first) broken by one command that looked
like housekeeping.

### 2. Branch and push

Never open a PR from `main`.

```bash
git switch -c <short-kebab-branch>
git push -u origin HEAD
```

Now, and only now, if the change touched `supabase/migrations/` — and only
ever at dev:

```bash
test "$(cat supabase/.temp/project-ref 2>/dev/null)" = rhyomdiihpiigynzeshu \
  || { echo "Not linked to dev. Refusing to push."; exit 1; }
supabase db push && supabase migration list
```

A migration is not done until it is pushed (`CLAUDE.md` rule 8) — but it is
pushed to **dev**, from a branch. The ref is checked rather than assumed,
because the filename and the link are both things that have pointed at the
wrong project before; `tool/seeder/target.dart` carries the canonical list of
the two refs and the near miss that produced it. Promotion to prod is the
release ritual's step, not this one, and it takes a backup first.

If the commits were already made on `main`, move them — but **check before
resetting**:

```bash
git switch -c <branch>              # takes the commits with it
git log --oneline origin/main..main # must be empty before the next line
git switch main && git reset --hard origin/main
```

That middle line is not ceremony. If work was committed across two sittings,
an earlier commit can sit on `main` and not on the new branch, and the reset
discards it silently.

### 3. Open the pull request

```bash
gh pr create --draft --title "<the commit's subject>" --body "$(cat <<'BODY'
<what changed and why>
BODY
)"
```

Draft, so review happens before it looks ready.

**Not `--fill`.** That copies the commit message into the body, which quietly
skips the paragraph below. The body should say what changed and **why**, in
the register the commit messages use — the reasoning, the decisions taken, and
the risks being carried. Do not restate the diff.

### 4. Review it with fresh eyes

```
/code-review <PR number> high --fix
```

The review runs in its own context, which is the point: it reads the diff
without the reasoning that produced it, so an assumption I never questioned is
visible as an assumption. `--fix` applies what survives verification.

**Judge the fixes rather than accepting them.** A review finding can be wrong,
and applying a wrong fix is worse than leaving a right thing alone. If a
finding is mistaken, say so in the PR body and leave the code.

Every bug the review finds gets a **failing regression test first**, then the
fix (`CLAUDE.md` rule 5). A fix with no test is a fix that comes back.

### 5. Push the corrections and confirm green

```bash
dart format . && flutter analyze
flutter test > /tmp/hearth-test.log 2>&1; echo "EXIT: $?"
git push
gh pr ready <PR number>
```

Then wait for CI **in the background**, never in the foreground:

```bash
until s=$(gh pr checks <PR number> --json bucket 2>/dev/null || true); \
  [ -n "$s" ] && echo "$s" | jq -e 'length > 0 and all(.[]; .bucket != "pending")' \
  >/dev/null; do sleep 30; done; gh pr checks <PR number>
```

Run that with **`run_in_background: true`**. The loop exits when the last check
leaves `pending`, and its completion re-invokes the session with the results.

`gh pr checks --watch` in the foreground is the wrong tool here and it has now
cost Brendan twice: the `dart` job takes seven or eight minutes, and a
foreground call blocks the whole session for all of it — he cannot ask
anything, sees nothing, cannot tell a live watch from a hung one, and ends up
stopping the task and saying "CI is complete" by hand. Backgrounding costs
nothing and keeps the session his.

`length > 0` is not ceremony: `gh pr checks` answers with an empty array in the
seconds before GitHub has registered the workflow, and `all` over nothing is
true — so without it the loop reports green immediately, before CI has started.

### 6. Report

Tell Brendan, in this order:

- the PR link;
- what the review found, and what was done about each finding — including
  anything deliberately **not** fixed, and why;
- whether CI is green, as a fact rather than an expectation;
- anything still carried as a risk.

Then apply the merge rule above: merge only on three `none`s and a green
board, and otherwise stop and leave it to him.

**Green means the printed check list says so.** Not an exit code: `gh pr
checks --watch` exits 0 when the run *concludes*, pass or fail, and reading
that as success in this session very nearly merged a red #179. Run
`gh pr checks <n>` and read the words.

## What this is not

The reviewer is a fresh context but the same model. It genuinely catches
things — assumptions unexamined, a rule applied in one place and not its
mirror, a test asserting the behaviour rather than the requirement — and this
session has several examples of exactly that. It is **not** a second pair of
eyes in the way a person is, and it should never be described to Brendan as
though it were.

The half that cannot be talked round is CI: `dart format`, `flutter analyze`,
`flutter test`, and the schema guards, reading exit codes. When the review and
CI disagree, CI is right.
