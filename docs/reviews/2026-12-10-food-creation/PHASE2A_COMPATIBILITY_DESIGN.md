# Phase 2a — the three data contracts, and what they cost

Written before the migration, as the plan says. Two phones that update at
different moments is the constraint behind every decision here (CLAUDE.md
rule 9), so for each contract: what it adds, what an **older** build does when
it meets data from a newer one, and what a **newer** build does with data
already in prod.

Schema is at `schemaVersion` **31**. Only one of the three needs a column.

---

## 1 · Preferred display serving

**What it is.** `Food.preferredServingId` — the portion the editor and the
detail screen *lead with*. Separate from `defaultServing`, which is the first
declared row and is the denominator the plan and repeat maths divide by. The
two are different jobs that one field has been doing badly: the only way to
change what a food offers first is to reorder its servings, which §5.5 pins
to pack convention and which silently moves the denominator.

**Shape.** One nullable column on `foods`. Nullable is the whole trick: every
row in prod means "no preference expressed", which is read as today's
behaviour exactly. There is no backfill, so there is nothing to get wrong.

```
Food.preferredServing => servingOptions.firstWhereOrNull(id == preferredServingId)
                         ?? defaultServing
```

Never reorders a food's servings. Never touches `defaultServing`.

**Older build meets a newer food.** It does not select the column, so it shows
the first serving — which is what it shows today. No wrong number, no
inactive feature; it simply has no preference to honour.

**Newer build meets prod data.** Null everywhere, so identical to today.

**The one real hazard, and it is the one CLAUDE.md names.** The phone will
start sending `preferred_serving_id` to the hosted `upsert_food`. If that
function has not been taught the column, every pull reverts it — exactly the
`is_default` failure already written down in rule 8, where three features were
silently broken while every local check passed. So: **the hosted migration
goes up before the build that writes the column ships**, and §4's additive
contract note in the spec says so.

Cost: migration + `schemaVersion` 32 + schema dump + generated migration test
+ transport + export/import + `schema_guards.sql`. The full ritual, once.

---

## 2 · Broader reviewed portion equivalences

**What it is.** `PackageNutrition` today answers exactly one question —
how many volume servings are in a mass package — and `isValid` enforces that
narrowly and deliberately (`serving.kind == volume`, `package.kind == mass`).
The redesign needs package↔mass, volume↔volume, named counts and multipacks.

**Shape: no column, no migration.** It is already version-stamped JSON in one
`foods.package_nutrition` text column, and an unrecognised version is kept
whole in `rawJson` and reported invalid. That machinery is exactly right and
was built for this. A version-2 payload needs no schema change at all.

**The trap, and it would have been expensive.** `isValid` opens with

```dart
if (version != _currentVersion) return false;
```

Bump `_currentVersion` to 2 and that line **deactivates every existing
version-1 record** on the new build. Not corrupts — they stay on disk and come
back if you downgrade — but every confirmed package relationship in prod would
quietly stop applying, with no message, because the staleness cue is driven by
the same `isValid`. Silent, reversible only by another release, and it would
have looked like the new feature working.

So the gate becomes a supported **set** with per-version rules: version 1
keeps its mass→volume restriction untouched, version 2 carries the new kinds.
Nothing that validates today stops validating.

**Older build meets a version-2 record.** Unknown version, held opaque,
inert. That is the correct failure direction — a relationship not applied
beats one applied with rules the build does not have — but it is worth saying
plainly: **a package link made on the new phone does nothing on the old one
until it updates.** The link is not lost, it is waiting.

**Newer build meets prod data.** Version 1, still valid, still applying.

**What I need from you:** which equivalences v2 covers. My recommendation is
all four the review asks for (package↔mass, volume↔volume, named counts,
multipacks), each with its evidence source, approximate flag, preparation and
status, because they are one payload and shipping half of them means a second
version bump later for the rest.

---

## 3 · Per-nutrient presence

**The problem.** `ServingDraft.macros` turns a blank kcal into a stated `0`,
and the column agrees: `kcal`, `proteinG`, `carbG`, `fatG` all carry
`withDefault(0)`. So "I did not enter this" and "this food has none of it"
are the same stored value, for the four nutrients that matter most. The minor
three already get this right — nullable, no default, null is unknown, and the
reason is written on the table.

**Two ways to fix it, and they are not close.**

**(a) Make the four majors nullable.** Honest, and the shape the minor three
already have. It is also a Drift `TableMigration` rebuild of
`food_serving_options`, and that table's own doc records why a rebuild is
feared here: a rebuild applies new constraints to every row it copies, so a
device holding data the new definition refuses *fails to open its own
database*. On top of that, every macro computation, aggregation and frozen
snapshot in the app reads these four as non-null. It is a wide change with a
failure mode measured in "the app will not start".

**(b) Record presence beside the values — my recommendation.** One nullable
text column on `food_serving_options`, `statedNutrients`, holding the keys
somebody actually entered. Null means *no record was kept*, which is read as
today: all four stated. Nothing historical is reinterpreted — a 0 logged in
March stays a declared zero, and a frozen `macro_snapshot` is never touched
by any of this. New entries record what was typed, and the editor and the
detail screen can finally show "—" rather than "0 g" for a nutrient nobody
claimed.

(b) is additive, needs no rebuild, cannot stop an app opening, and leaves the
door open to (a) later if the display ever needs true nulls. The cost is that
presence and value live in two places and must be written together — a single
repository mapping, with a test.

**Older build meets a newer row.** Does not select the column; reads the four
values as it does today. A nutrient the new build shows as "—" shows as "0" on
the old one, which is exactly today's reading and not a wrong number.

**Newer build meets prod data.** Null column everywhere → all four treated as
stated → identical to today.

This shares contract 1's migration and `schemaVersion` bump; it is one more
additive column in the same change, not a second ritual.

---

## What I am asking you to agree

1. **Three contracts, one migration.** `preferred_serving_id` on `foods` and
   `stated_nutrients` on `food_serving_options`, both nullable, both meaning
   "as today" when absent. `schemaVersion` 31 → 32. Package equivalences need
   no schema change.
2. **`isValid` accepts a set of versions.** Otherwise the version-2 payload
   silently deactivates every package relationship in prod.
3. **Presence recorded beside the values, not nullable majors.** The honest
   shape is a table rebuild on the one table whose doc says a rebuild can stop
   the app opening.
4. **The hosted migration goes up before the build that writes the columns.**
   Which also means: prod backup first, per rule 10, and `supabase migration
   list` agreeing afterwards.

Push to prod happens at ship time, not in this phase. Nothing here touches a
log, a plan or a frozen snapshot.

---

## What building it changed, and one caveat you should know

Agreed and built as designed. Three things worth recording.

**The density getter was gated on the wrong predicate.** `gramsPerMillilitre`
first read `appliesAutomatically`, so a *confirmed* record whose basis was
`drained` produced 0.599 g/ml — the precise case R9 exists to refuse. One of
the new tests caught it. It now reads `convertsOnItsOwn`, which is also what
`Food.activePackageServing` gates on, so neither the density route nor the
package-count route can be reached by an unconfirmed or
not-measured-as-packaged record.

**Version 1 is what a plain package link still writes.** Not a late change of
mind: it is the whole of the skew safety. `PackageNutrition.manual` writes
version 1 byte for byte as before, and only the four new equivalences get
version 2 — so an ordinary package link made on the new phone keeps applying
on the phone that has not updated. Had every new record become version 2,
every one of them would have sat inert over there for no visible reason. A
version-1 record carrying version-2 keys is refused by both validators, in
Dart and in SQL, because that is the one shape that would be read under the
wrong rules.

**The caveat: an older phone's edit erases a presence record.** Serving rows
are replaced wholesale by `upsert_food` — by design, and that is what lets a
modifier become an ordinary food again. An older build rewriting a food sends
serving rows with no `stated_nutrients` on them, so the record is dropped. I
proved this against local Postgres rather than reasoning about it.

The failure is benign in the one direction that matters: the field reverts to
null, which every build reads as "all four stated", which is today's
behaviour. It never produces a wrong figure — it loses the knowledge that a
figure was never entered, and re-entering it restores that. `preferred_serving_id`
is **not** affected, because it lives on the food row and follows the
key-presence rule, which I also proved: an older build's silent write changed
the food's name and left the preference standing.

**Verified:** 1596 domain tests, 1123 across architecture and data, the
historical migration replay from every version to 32, `supabase db reset`
clean, `schema_guards.sql` clean, and eleven validator cases run directly
against Postgres agreeing with the Dart ones. Nothing pushed to prod.
