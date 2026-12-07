# How work is dispatched

Adapted from an architecture Brendan brought over on 14 September 2026, built
for a different project with a planner agent and a memory ledger. Two of its
rules generalise and are the reason this file exists; the rest is fitted to
this repository and some of it is deliberately dropped.

The two that generalise:

1. **Ownership is the concurrency primitive.** Two pieces of work may run at
   once exactly when the sets of files they own are disjoint. No locks, no
   merge strategy.
2. **An agent's report is a hypothesis.** Re-run everything and read the code,
   not the summary.

Both earned themselves here on the first day. Two lanes ran concurrently with
disjoint ownership and produced no conflict; and of the two that reported a
clean gate, one was right about the tests and still had three real defects a
reading found.

---

## 1. Ownership

Work that fans out declares what it owns — file paths, a trailing `/` meaning
everything beneath. Two lanes may run together iff their sets are disjoint.

Three rules that come from being burned elsewhere and are kept verbatim:

- **A lane in review still owns its files.** Its pull request is open; a second
  lane editing them produces the conflict the model exists to prevent.
- **A lane owning nothing is an error**, because nothing serialises it.
- **A shared append point is a conflict generator**, whatever else it is.

## 2. The files no lane may own

These are appended to by nearly every change, so they cannot be owned without
serialising everything. Lanes **report what they owe** and the orchestrator
applies it serially, against the tree as it actually stands.

| File | Why it is a conflict generator |
|---|---|
| `test/support/swept_surfaces.dart` | Every new sheet or dialog appends an entry |
| `test/support/app_harness.dart` | Every new adapter adds a named parameter |
| `lib/app/providers.dart` | ~1,400 lines; every feature appends |
| `supabase/migrations/` | **Timestamp-named — two lanes reach for the same one.** See §3 |
| `supabase/migrations/.applied.json` | One manifest of every migration |
| `lib/data/local/hearth_database.dart`, `lib/core/build_info.dart` | `schemaVersion` must move in both at once |
| `drift_schemas/`, `test/data/local/generated_migrations/` | Regenerated wholesale, one version at a time |
| `docs/HEARTH_SPEC.md` | Nearly every change amends it |
| `CLAUDE.md`, `.github/workflows/ci.yml`, `pubspec.yaml` | One shared document each |
| `test/render/gallery.dart` | One scene list |

The value here is not conflict avoidance. It is that a lane computing against
a base that moved underneath it gets the answer wrong *without being wrong* —
a stale line number, a name already taken, a total from before another lane
landed. Only an actor with the current tree in front of it catches that.

## 3. Pre-assigned migration timestamps

A migration is named `YYYYMMDDHHMMSS_name.sql`, and two lanes adding one on the
same day will both reach for the same plausible minute. This is the same
insight as ownership: a shared counter with no allocator collides by
construction.

So the orchestrator assigns the timestamp before a lane starts, and
`test/architecture/migrations_are_history_test.dart` refuses a duplicate.

## 4. Declaration blocks

Every pull request body ends with three fields. All three must be present.

```
DEVIATIONS: none
NEGATIVE_TESTS: none
BLOCKED: none
```

**All three reading `none`, and CI green on every check → the pull request
merges itself.** Anything else — a non-empty field, a missing field, a red or
pending check — stops and waits for Brendan.

Missing has to stop, or the lane that never wrote the section is exactly the
one whose exceptions stay invisible.

- **DEVIATIONS** — where the work differs from what was asked, including
  anything deliberately not done. Never ranked, only surfaced: a lane that
  overrules its brief citing something that outranks it may well be right, and
  a rule that ranked it would be wrong half the time.
- **NEGATIVE_TESTS** — which new guards were proven able to *fail*, by breaking
  them on purpose. A gate that has only ever passed is indistinguishable from
  a gate that does nothing. This replaces a mutation-testing field from the
  original; there is no mutation testing here and a field nobody can fill
  honestly is worse than no field.
- **BLOCKED** — **"this change is not safe to merge", and nothing else.** Not
  "downstream work remains blocked". A gate that punishes a lane for honestly
  scoping what it did not claim gets lied to.

## 5. Verification is the orchestrator's, always

Solo or fanned out, before anything lands:

```bash
dart format . && flutter analyze
flutter test > /tmp/hearth-test.log 2>&1; echo "EXIT: $?"
```

Read the exit code, never the tail. Then **read the diff**, not the summary.

When a lane reports, the report is where to look, not what to conclude.

## 6. A check that does not run is not a gate

`HEARTH_RENDER=1 flutter test test/render` was not in CI, and the House gallery
scenes sat broken across three merges because of it. An env-gated check is not
a gate; it is a thing somebody has to remember. Either put it in CI or treat
its result as unknown.

`deno lint` was missing from CI for the same reason, and a duplicate `case`
shipped that silently made a whole branch unreachable — `deno check` passes on
that happily.

**Both are in CI now** — the gallery as the `Render the gallery` step, `deno
lint` in the `functions` job — and this section said otherwise in the present
tense for long enough that anyone working out which checks were prose-only got
two wrong answers from the document meant to tell them. The lesson was right
and was acted on; the sentences describing it were not updated, which is the
same failure one level up. A claim about what CI does is worth no more than
the last time somebody read `ci.yml`.

The tags are now declared in `dart_test.yaml` and excluded from the main run
rather than loaded and skipped inside it, so the gallery runs exactly once
instead of twice. `live` is the one tag CI genuinely cannot run — it needs a
hosted project and credentials — and `tool/check_suite_coverage.dart` is told
so explicitly with `--not-run=test/integration`, which makes it print those
files by name. Previously they were loaded, skipped, and counted as covered:
a greener green than the truth.

## 6a. What the pipeline costs, measured

Written down because the argument about whether CI is too slow had been going
on in prose, and prose loses to a stopwatch. Numbers taken 2026-12-07.

**Before.** Every change ran the full suite **twice** — once on the pull
request, once again on `main` after the merge, because `on: push: branches:
[main]` existed. PR #179, a two-line version bump, therefore cost 15m43s
(failed) + 20m02s (passed) + ~20m (post-merge) ≈ **56 minutes of CI**.

Inside the 20-minute job: `Test` 978s (81%), `Render the gallery` 149s (12%),
toolchain setup 34s, `Analyze` 25s, formatting and checkout 8s.

Inside the suite — 445 suites, 7,111 tests, 1,677s of summed CPU:

| | cost | share |
|---|---|---|
| widget-pumping suites (`test/features`, `test/app`) | 1,422s | 85% |
| suite-load tax, 445 × ~1.19s | 529s | 32% (overlaps) |
| three a11y sweep files | 196s | 12% |
| suites loaded only to skip (`render`, `live`) | 46s | 3% |
| **all fourteen `test/architecture` guards** | **10.4s** | **0.6%** |

That last row is the one that changed the design. The cheapest checks in the
repository, the ones a local run has been observed skipping and so the ones CI
most uniquely provides, were reporting last — which is how a sub-second
assertion about a version constant took 15m43s to arrive.

**Changed.** The post-merge run on `main` is gone, replaced by a weekly run
and `workflow_dispatch`; the architecture guards, formatting and analysis
moved into a `guards` job that reports in about ninety seconds; `render` and
`live` are excluded by tag rather than loaded and skipped; the timeout moved
from 25 to 35 minutes, having been set when the suite took twelve and sat five
minutes above a run that reached 22m50s.

**Not changed, deliberately.** The three a11y sweeps still run on every
change. They are 12% of the cost and the largest single saving left on the
table, and §6 above is the reason they stay: accessibility is non-negotiable 6,
and a check that runs only when a path filter thinks it should is a check
somebody has to remember.

**Measured locally after the change**, running the three steps exactly as CI
now does them: main run 6,412 tests in 175.4s wall and 1,426s CPU; gallery 304
tests in 29s; coverage check `438 loaded, 445 on disk. Nothing skipped.`, with
the seven live suites excused and printed by name.

Resist reading that 1,426s against the 1,677s above as a saving of 251s. The
two runs are not on the same tree — this change adds tests of its own — nor
under the same machine load, and an unattributable number quoted as a result
is how the twelve-minute claim in `ci.yml` survived eight minutes of drift.
What *is* attributable is narrow and real: the suites that were loaded only to
skip, and the second load of `test/render`.

**Measured in CI**, on the run that first used this structure:

| job | time |
|---|---|
| Guards | **1m28s** (setup 22s, pub get 3s, format 4s, analyze 23s, architecture guards 26s) |
| Edge functions | 17s |
| Migrations and guards | 2m28s |
| Test suite | 18m56s (Test 951s, gallery 156s, setup 22s) |

Two of those numbers deserve to be read carefully rather than celebrated.

**Excluding the tags saved 27 seconds, not the 46 estimated.** The test step
went 978s to 951s. The 46s figure came from summing the load times of suites
that were loaded and skipped, which turns out to overstate what removing them
recovers. It is a real saving and a small one, and the estimate is recorded
here beside the measurement because the gap is the useful part.

**The job total barely moved: 20m02s to 18m56s**, and roughly half of that 66
seconds is formatting and analysis relocating to `guards` rather than work
disappearing. Anyone reading this change as "the suite got faster" has read it
wrong. The suite is the same size; what changed is when you hear about a
failure and how many times the suite runs.

That is where the saving actually is, and it is large:

- **Per change: ~40 minutes of CI to ~19.** Not from the suite being quicker
  but from it no longer running twice. Deleting `on: push: branches: [main]`
  is the whole of it.
- **First red light: ~15 minutes to 1m28s.** #179's failure — a version
  constant disagreeing with `pubspec.yaml` — would now arrive about sixty
  seconds in. Of those 88 seconds, 25 are checkout and toolchain that nothing
  can avoid.

Note that `Architecture guards` costs 26s in CI against 10.4s of summed CPU
locally. Both are correct and they measure different things: the runner has
far fewer cores, and those fourteen suites pay the same per-suite load tax as
every other. Quote the 26s when talking about CI.

**The 951-second test step is now the entire critical path**, and nothing in
this change touches it. Sharding it with `--total-shards` is the only lever
left that moves the number, which is why it is the first item of the next
phase rather than this one.

One number to keep an eye on rather than explain away: `Migrations and guards`
went 1m23s to 2m28s, and nothing here touches that job. Most likely runner
contention from a fourth concurrent job, but it is recorded as unexplained
until a few more runs say otherwise.

### Phase 2, and two estimates the measurements overturned

**Sharding, measured before it was written.** Four shards, timed locally on a
quiet machine:

| shard | wall | tests |
|---|---|---|
| 0 | 102s | 1,652 |
| 1 | 106s | 1,652 |
| 2 | 107s | 1,553 |
| 3 | 112s | 1,555 |
| whole suite | 175s | 6,412 |

The counts sum to exactly 6,412, so nothing is dropped or run twice, and the
shards balance within ten per cent — which was the open question, since one
shard inheriting all three a11y sweep files would have set the critical path
by itself.

**The estimate was wrong, and the way it was wrong is the useful part.** The
plan said "978s becomes roughly 250s". It does not, because `flutter test`
shards at the *test* level and not the file level: every shard loads all 411
suites and runs a quarter of what is in them. Fitting the measurements gives
175 = **84s every shard must repeat + 91s that divides**, so

| shards | predicted wall | speedup |
|---|---|---|
| 1 | 175s | — |
| 2 | 129s | 1.36× |
| 4 | 107s | 1.63× |
| 8 | 95s | 1.84× |
| ∞ | 84s | 2.08× |

Sharding asymptotes near **2×**, whatever number is chosen. Four was taken as
the knee; eight would buy 0.2× more for twice the jobs. Expect the CI test
step around 600s rather than 250s, and check that against the next run rather
than trusting this paragraph.

It is also worth saying plainly that this makes the suite **wider, not
cheaper**: total CPU goes up roughly fourfold. That is affordable only because
this repository is public and GitHub charges nothing for Actions minutes on a
public repo. On a private one the same change would be a quota decision.

**The font-load tax was measured and the idea dropped.** The plan proposed
moving `FontLoader` out of `test/flutter_test_config.dart`, on the strength of
the 529s suite-load row in the table above, and said explicitly that it would
be measured first and dropped if the saving was small. It is small. Ninety-
three `test/domain` suites at concurrency 1, two repetitions each:

| | wall | CPU |
|---|---|---|
| with fonts | 30.97s, 30.91s | 19.65s, 19.66s |
| without | 30.08s, 30.42s | 18.99s, 19.11s |

**0.69s across 93 suites** — about 7 milliseconds each, or roughly 3 seconds
across all 445. Against that, the a11y contrast scans measure real glyphs, so
a suite rendering text outside the harness would silently change what it
proves. Three seconds is not a reason to touch it.

**Measured in CI, on the first run of the sharded structure** (#182, run
47891437342 — all nine checks green):

| job | time |
|---|---|
| Test suite 0 | 10m29s |
| Test suite 1 | 9m59s |
| Test suite 2 | 9m16s |
| Test suite 3 | 10m23s |
| Render gallery | 2m58s |
| Every suite actually ran | 32s |
| Guards | 1m45s |
| Migrations and guards | 1m28s |
| Edge functions | 15s |

Critical path **11m01s** — the slowest shard at 629s plus the 32s coverage job
that waits on it — against 21m50s for the single `Test suite` job on #181.
**1.98x.**

The prediction above said "expect the CI test step around 600s rather than
250s, and check that against the next run rather than trusting this
paragraph". The slowest shard was 629s. The local model transferred, which is
worth knowing for the next time someone wants to size a change here from a
laptop: the fixed-plus-divisible fit held, the plan's 4x estimate did not.

Two smaller things the run settled. The shards balance in CI as well as
locally — 9m16s to 10m29s, a 13% spread — so no shard is carrying the a11y
sweeps alone. And the gallery costs *more* as its own job (2m58s against 149s
as a step), because it pays its own checkout and toolchain setup; it is still
the right call, since those 149s were previously 149s of critical path.

The `changes` job, which gates the heavy jobs, did not exist on that run. It
was estimated here at "roughly 20-30s" and measured at **5s** on its first —
corrected rather than left, since an unmeasured number in this file is the
thing the whole section is against. On that run it also skipped `Edge
functions` and `Migrations and guards` outright, the pull request touching no
`supabase/` file.

**And the 529s row should now be read with suspicion.** It is 445 × a 1.19s
*average*, and those 93 domain suites measured about 0.33s of wall each — well
below it. The average is dominated by the widget suites, which pay their load
cost and then do real work. There was never a removable 529-second pot; the
84s-per-shard fixed cost above is the honest version of the same quantity, and
it is Dart compiling and loading suites, not fonts.

## 7. What this cannot do

Worth writing down, because the structure invites more trust than it has
earned:

- **It cannot see work nobody queued.** Nothing detects a task that was never
  added.
- **It cannot tell a narrower implementation from a complete one.** A lane that
  implements half a requirement, correctly, passes everything.
- **It cannot catch a value that is wrong but self-consistent.** The shopping
  list said "4 lb" of a sauce sold in 24-ounce jars: every test passed, every
  number was right, and the answer was useless.

## What was dropped, and why

- **The planner tier.** The original has a planner outside the process that
  rules on questions an executor may not decide. There is no second party
  here, so `astra_ruling` and `human` collapse into Brendan.
- **The review packet and inbox.** Both exist to feed that planner. With one
  person, a pull request body is the packet.
- **`SURVIVED_MUTANTS`.** See §4.
