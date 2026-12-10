# Distribution — two phones, and keeping them running

The requirement, in Brendan's words: load Hearth onto his phone and his
partner's, maintain that as they use it daily, keep working locally without
disturbing that daily use, and push version-controlled updates to both
phones.

This is not a v1 feature — it is the thing the success bar depends on. The
bar is two straight weeks of daily logging replacing MacrosFirst, and a
build that expires mid-week, or a local migration that lands on the
database holding their logs, ends that run without a single bug being
involved.

---

## The decision

**Direct wireless development install from the Mac over the home network.**
No TestFlight, no App Store.

For two phones in one house, TestFlight's value is remote delivery and its
crash/feedback plumbing. The price is a release pipeline that does not
otherwise exist here — fastlane, a macOS CI runner, `exportOptions.plist`,
an App Store Connect API key — plus a 90-day expiry on every build, which
means shipping at least quarterly for ever or the app stops launching.
Delivery across the house needs none of that.

## The membership is already held, and it is load-bearing

`ios/Runner/Runner.entitlements` and
`ios/ShareExtension/ShareExtension.entitlements` both declare
`com.apple.security.application-groups`. App Groups are not available to
free personal teams, so on a free account the share extension cannot be
signed at all — and because the main app declares the same entitlement,
neither can the app, unless App Groups is stripped and the share extension
abandoned.

So the Apple Developer Program is required by the app's own capabilities,
independent of how builds are delivered. Brendan is already enrolled, and
the proof is in the build rather than in anyone's memory: the signed
`Runner.app` embeds *iOS Team Provisioning Profile:
com.brendangrady.hearth*, valid to **2027-12-04**, with the App Groups
entitlement signed. A free personal team could not have produced it, and
would have given a profile good for **seven days** — both phones dying
mid-week, every week, needing the Mac to revive.

That date is not a constant, and this doc had it wrong for a day. It was
2027-09-01 until registering the second phone on 2026-12-04 reissued the
profile and pushed the expiry a year out from the reissue. So read it from
the build — `security cms -D -i <Runner.app>/embedded.mobileprovision` —
and treat any date written in a doc, this one included, as the day somebody
last looked.

The consequence worth writing down is the reverse one: the membership
cannot lapse without the share extension becoming unsignable and both
phones losing the app at the next reinstall.

## What each phone needs, once

- **Developer Mode** on — Settings → Privacy & Security → Developer Mode.
  It reboots the phone and asks again after the reboot. Until it is on, the
  phone reports `connected (no DDI)` and nothing can mount the developer
  disk image on it.
- **One cable session with the Mac**: trust the computer, register the
  device against the team, and tick *Connect via network* in Xcode's
  Devices window.
- **A signed-in Xcode and a current Program License Agreement** — on the
  Mac, not the phone. Registration is the only step here that has to reach
  Apple, which makes it the only one that can fail for reasons the phone
  cannot show you. Both were missing on 2026-12-04 and cost three rounds,
  each with a message pointing somewhere other than the cause:
  - `0xe8008012 … This provisioning profile cannot be installed on this
    device` / `ApplicationVerificationFailed`, on install. That is an
    unregistered UDID and not a Developer Mode problem — the phone said
    `connected`, Developer Mode was on, and the install still refused,
    because the profile embedded in the bundle lists devices and hers was
    not among them.
  - `error: No Accounts: Add a new account in Accounts settings`. Xcode had
    no Apple ID signed in at all. Builds for the already-registered phone
    kept working off the cached profiles in
    `~/Library/Developer/Xcode/UserData/Provisioning Profiles/`, so nothing
    looked wrong until a *new* device needed one issued. A signed-out Xcode
    is an expired profile with a delay on it: the cache works right up to an
    expiry that nothing can then renew.
  - `PLA Update available: You currently don't have access to this
    membership resource`. An unaccepted Program License Agreement gates the
    membership API while leaving every already-issued profile working.
    Accepted at developer.apple.com/account — it is a legal agreement, so it
    is Brendan's to accept and nobody else's, and it cannot be done from the
    command line.

With both in place, registering a phone is one command. It adds the
connected device and reissues **both** profiles — the app's and the share
extension's, which needs its own because of App Groups:

```bash
xcodebuild -workspace ios/Runner.xcworkspace -scheme Runner \
  -configuration Release -destination 'id=<udid>' \
  -allowProvisioningUpdates -allowProvisioningDeviceRegistration build
```

Then rebuild before installing. **A bundle that was already built cannot be
installed on a newly registered phone**: the profile is embedded at build
time, so the `.app` the other phone accepted lists the old device set and
the new phone rejects it. `tool/install_to_phones.sh prod` rebuilds and
installs to every phone it finds, which is also what keeps them on one SHA.

Both phones have now been through this — Brendan's in November, his
partner's on 2026-12-04 — and the reissued profiles carry three devices.

After that, installs are wireless whenever the phones and the Mac are on
the same network.

## Two Supabase projects

Both projects already exist. They were created on the same day in August and
the split has been written down since — `hearth` as "the real one",
`hearth-test` as what the live integration suite runs against
(`docs/SUPABASE_SETUP.md`). What was missing is that *local work* never
pointed at the second one: `config/local.json` has named `hearth` since the
day it was written, so `supabase db reset`, `supabase db push` and every
local experiment have been aimed at the database that will hold the daily
logs. Working locally without disturbing daily use was not possible in that
arrangement — not as a matter of discipline, as a matter of architecture.

| Project | Ref | Role |
|---|---|---|
| `hearth` | `iizsdbvohyhwbukrwilf` | **prod** — the phones |
| `hearth-test` | `rhyomdiihpiigynzeshu` | **dev** — local work, and the live suite |

- **`hearth` becomes prod.** Nothing moves, nothing is migrated, the phones
  keep their data. Every migration on disk already agrees with it
  (`supabase migration list`, checked 2026-11-30).
- **`hearth-test` becomes dev.** Local work links there. It had been paused
  by the free plan's inactivity timer; restoring it is a dashboard button
  and nothing else, since `supabase projects` has `list`, `create`,
  `api-keys` and `delete` and no way to un-pause. Restored 2026-11-30, and
  it turned out to be three months behind — 8 of 46 migrations, two stale
  functions — rather than the equivalent copy the docs claimed.
  `docs/SUPABASE_SETUP.md` carries the numbers.
- **Dev and the live suite share that one project**, deliberately. A suite
  that may wipe whatever it runs against is exactly what a dev project is
  for, and the alternative is a third database to keep migrated.
- `config/local.json` keeps its name and its job — the config local work
  uses, now pointing at dev. `config/prod.json` joins it for the phones.
  Both are already covered by `.gitignore`'s `config/*.json`, and
  `config/example.json` stays the only committed one, so no gitignore
  change is needed.
- Edge Function secrets are **per project** — `supabase secrets set` has to
  be run against each. A secret set once is set in one place only.
- Migrations promote **local → dev → prod**. Never `db push` to prod from a
  feature branch.
- A migration reaches prod when the build that needs it is about to reach
  the phones, and not before.

## How you know what is installed

Without TestFlight there is no server-side record of which build is on
which phone. The app has to say so itself, and most of this already exists:
Settings carries a diagnostics line reading `Hearth <version> · data
<schemaVersion> · export <exportFormatVersion>`, and
`test/architecture/build_info_test.dart` already fails the suite when
`BuildInfo.appVersion` drifts from `pubspec.yaml`. The reasoning for a
constant over `package_info_plus` is written down in `lib/core/build_info.dart`
and is not revisited here.

Both gaps that were recorded here are closed, and one of them closed with a
lesson attached:

- **`pubspec.yaml` advances per phone-facing release**, and does:
  `1.0.1+2`, `1.0.2+3`, `1.0.3+4`, each with a build kept under `releases/`.
  This said it "has never moved off `1.0.0+1`" for three releases after that
  stopped being true.
- **The commit SHA is shown.** The short SHA is passed at build time by the
  install script and joins the diagnostics line, so "has her phone got the
  fix?" is answerable by looking rather than by remembering.

The lesson is in the first bullet's old second sentence, which claimed the
drift guard made the bump "two lines in one commit, not a thing to remember."
It is two lines, and on `1.0.3+4` only one of them was written. The guard did
its job — `build_info_test` went red rather than letting a phone report a
version that did not exist — but it went red fifteen minutes and forty-three
seconds into a twenty-minute suite, and the fix cost a second full CI cycle.
A guard that catches a mistake is not the same as a mistake that cannot be
made, and the honest version of that sentence is: it is two lines, people
forget the second one, and the only question is how fast they find out. That
is why the architecture guards now run first and on their own.

## Rollback is a copy you kept, not a command

Direct install has no staged rollout and no previous version to revert to.
The only rollback is installing the last good build over the top, which
requires still having it. `tool/install_to_phones.sh` keeps each
phone-facing build under `releases/<version>+<sha>/`, outside `build/`,
which is gitignored and routinely wiped — an iOS build has already been
observed deleting `build/native_assets/`.

## The data becomes irreplaceable

Once the trial starts, the logs *are* the product.

- **Backups.** Prod's organization is on Supabase's Pro plan, so the
  provider has been taking scheduled backups all along. What there was none
  of until `tool/backup_prod.sh` is a copy that outlives the project, the
  account or the billing relationship — which is a different failure, not a
  smaller one. See §Backups below for how to run it, where the dumps go,
  and — the half that makes it a backup rather than a hope — how to restore
  one.
- **Additive-only migrations while two builds are live.** The phones update
  at different moments. A column dropped in the same release that stops
  using it breaks whichever phone has not updated yet. Drop it a release
  later, once both are past it.
- §7.2 already protects the window: a write that hits a function a
  migration has not yet created is treated as *being offline* rather than
  as a refusal — it stays queued and is retried, and nothing is lost. That
  behaviour is why a mid-update skew costs nothing, and it is worth not
  breaking.
- The on-device half is CLAUDE.md's rule 8: `schemaVersion` and the tables
  move together, and the replay tests hold it from both ends. A bad local
  migration eats the logs on the phone, where there is no point-in-time
  recovery to fall back on.

## Backups

A backup nobody has restored is a hypothesis. So this section is mostly the
restore, and the rehearsal that makes the restore something you have already
done once rather than something you are reading for the first time at the
worst possible moment.

### Taking one

```bash
# Once. The prompt is hidden and takes the whole URI, not just the password.
security add-generic-password -U -a "$USER" -s hearth-prod-db-url -w

# Then, in any shell that needs to reach prod.
export HEARTH_PROD_DB_URL="$(security find-generic-password -a "$USER" -s hearth-prod-db-url -w)"
export HEARTH_PG_DUMP=/opt/homebrew/opt/libpq/bin/pg_dump
tool/backup_prod.sh ~/Hearth\ Backups
```

The URI is `postgresql://postgres:<password>@db.<ref>.supabase.co:5432/postgres`
— **direct connection**, not the pooler. Only the password is ever unknown:
`supabase projects list` reports the host, and the dashboard's Connect button
shows the whole string. If the password itself is lost, Database →
Configuration resets it — Supabase moved that page out of Project Settings
in 2025 and the old URL still redirects, which is why the path is written
here as the destination rather than as a sequence of clicks.

Resetting it is safe for the phones. The app reaches Postgres through
PostgREST with the publishable key and never with this password, and no Edge
Function reads it; a reset drops open psql connections and nothing else. The
role has to be `postgres`: a pooler or application role cannot read
`auth.users`, and the script stops with that sentence if it cannot.

It is a password, so it lives in the Keychain and nowhere else. Not in
`config/`, not in this repo, not in a commit — and not typed inline either,
which is the one that looks careful and is not. A literal
`export HEARTH_PROD_DB_URL='postgresql://…'` writes the prod password into
`~/.zsh_history`, where it outlives the shell, the terminal, and whatever
intention produced it; an argument on a command line is also visible in the
process table while it runs. `security add-generic-password -w` prompts for
the value rather than taking it as an argument, so it reaches neither.

One wrinkle that produces a confusing failure rather than an obvious one: the
password is going inside a URI, so `@ / : # ?` in it must be percent-encoded
(`@` → `%40`, `/` → `%2F`) or the string parses as a different host. Supabase
generates alphanumeric passwords, so this only bites a hand-chosen one.

The script has no default target on purpose — a backup script with a fallback
eventually dumps the wrong database — and refuses with exit 3 when the
variable is absent rather than connecting to anything.

`pg_dump` is not on this Mac by default. `brew install libpq` provides it;
it is keg-only, so either put `/opt/homebrew/opt/libpq/bin` on PATH or set
`HEARTH_PG_DUMP` to the `pg_dump` inside it. It must be major version 17 or
later, because that is what `supabase/config.toml` pins the server at, and
an older client refuses a newer server with an error about catalog versions
that tells you nothing about the actual problem.

Each run writes three files stamped with the UTC time:

- `hearth-prod-<stamp>.dump` — custom-format dump of `public`, `private` and
  `supabase_migrations`, schema *and* data.
- `hearth-prod-<stamp>-auth.sql` — data-only dump of `auth.users` and
  `auth.identities`.
- `hearth-prod-<stamp>.sha256` — checksums of both.

Three deliberate choices in there:

- **`supabase_migrations` is included.** It is what `supabase migration list`
  reads. Leave it out and you get a restored database whose contents are
  right and whose migration history claims nothing has ever been applied,
  which is how the next `db push` replays forty-seven migrations over live
  data.
- **The auth rows are a separate file.** Every household-scoped row
  references `auth.users`, so a dump of `public` alone restores into a fresh
  project as a pile of foreign-key violations. Two tables rather than the
  whole `auth` schema: the rest is sessions, refresh tokens and GoTrue's own
  bookkeeping, which a restore should not be putting back.
- **Grants are kept.** No `--no-privileges`. The grants to `anon` and
  `authenticated` are what let the app read anything at all; a dump without
  them restores into a database that looks complete and answers every query
  with a permission error.

Nothing is written until the dump has succeeded: everything lands on a
`.partial` name, is read back with `pg_restore --list`, and is renamed only
if that list contains table data. A half-written file that sorts newest is
worse than no file, because it is the one you would reach for.

### What is *not* in it

Said here rather than discovered during a restore.

- **Recipe photos.** The bytes live in the `recipe-photos` Storage bucket,
  which is object storage; `pg_dump` cannot reach it, and the script does not
  pretend to. The partial mitigation is real but is not a backup: a photo
  that saved locally always uploaded, so the device that took it still has
  it. Copying the bucket needs its own trip through the dashboard or an S3
  client, and has not been automated.
- **The `on_auth_user_created` trigger.** It sits on `auth.users`, which is
  not one of the dumped schemas, so `pg_dump` does not carry it even though
  it carries the `public.handle_new_user()` function it calls. A restore has
  to put it back by hand — step 5 below. Miss it and everything looks fine
  until the next person signs up and gets no household.
- **Edge Function secrets.** Per project, set with `supabase secrets set`,
  and not in the database at all.

### Where they live, and how often

Dumps go **outside this repository and outside `~/Developer`** — the working
tree is the one place a stray `git add -f` could publish them. `~/Hearth
Backups/` is the convention.

They are as sensitive as the database: every meal either of them has ever
logged, plus the password hashes in `auth.users`. iCloud Drive is acceptable
for a two-person household and gets them off this Mac, which is the property
that matters most; an encrypted external disk is better. What is not
acceptable is leaving the only copy on the same Mac that runs the builds.

Cadence is the question "how many days of logging am I willing to retype":

- **Daily during the two-week trial**, while the data is new and the habit is
  what is being proved.
- **Weekly after that.**
- **Always immediately before promoting a migration to prod.** That is the
  moment the risk concentrates, and it is now step 3 of the release ritual.

Pruning is by hand — keep the last fourteen and one per month. The script
deletes nothing, deliberately: a backup tool that removes files is a backup
tool that one day removes the wrong ones.

### Restoring

**Rehearse this before you need it.** The whole procedure runs against the
local stack with no prod involved, and an hour spent on it now is the
difference between a restore and a first attempt at one.

```bash
colima start && supabase start
docker exec -i supabase_db_hearth psql -U postgres -d postgres \
  -c 'create database restore_rehearsal;'
pg_restore --no-owner \
  --dbname='postgresql://postgres:postgres@127.0.0.1:54322/restore_rehearsal' \
  ~/Hearth\ Backups/hearth-prod-<stamp>.dump
docker exec -i supabase_db_hearth psql -U postgres -d restore_rehearsal \
  -c 'select count(*) from public.meal_plan_entries;'
```

Those counts, against what prod actually holds, are the only evidence the
dump is a backup.

One expected wrinkle, so it is not mistaken for a failed backup: a bare
`create database` produces a database with no `auth` schema, so the foreign
keys to `auth.users` cannot be added and `pg_restore` ends non-zero
complaining about them. Those are post-data constraints — the tables and
every row still land, which is what the counts are checking. A real restore,
into a Supabase project that has an `auth` schema, does not hit this.

**The likely emergency is not total loss.** It is a bad migration or a bad
bulk write that garbles one table. For that, restore into a scratch database
as above, then copy the rows back — never restore over prod to fix one table.

**Total loss, into a fresh project**, in order, because the order is the part
that bites:

1. **Create the new project** and get its direct-connection URI. Do nothing
   else to it — in particular, do not sign anyone up.
2. **Restore the accounts first**, while `public` is still empty:
   `psql "$TARGET" -f hearth-prod-<stamp>-auth.sql`. This has to happen
   before the schema exists. `on_auth_user_created` fires on every insert
   into `auth.users` and manufactures a household and a profile; if the
   schema is already in place when these rows land, every user gets a second
   empty household that then collides with the real one from the dump.
3. **Restore the database**: `pg_restore --no-owner --dbname="$TARGET"
   hearth-prod-<stamp>.dump`. Schema and data together, with the foreign
   keys added after the data, which is exactly why the dump is schema+data
   and custom-format rather than data-only.
4. **Check the counts** against what you expect — `meal_plan_entries`,
   `recipes`, `foods`, `profiles` — and check `supabase migration list`
   agrees for the new project. If it reports nothing applied,
   `supabase_migrations` did not come across and step 3 needs looking at
   before anything else happens.
5. **Re-create the trigger the dump could not carry**, from
   `supabase/migrations/20260827190000_identity.sql`:

   ```sql
   drop trigger if exists on_auth_user_created on auth.users;
   create trigger on_auth_user_created
     after insert on auth.users
     for each row execute function public.handle_new_user();
   ```

6. **Re-set the Edge Function secrets** for the new project — they are per
   project and are not in any dump.
7. **Re-upload recipe photos** if the bucket is gone, or accept their loss.
   The devices still have the ones they took.
8. **Point `config/prod.json` at the new project** and reinstall on both
   phones. The URL and publishable key both change.

Verify the checksum before trusting a copy that has travelled:
`shasum -a 256 -c hearth-prod-<stamp>.sha256` from inside the directory.

### Point-in-time recovery — the stronger option, and Brendan's call

PITR is a Supabase setting, not code. It streams WAL continuously and lets
the project be rewound to a chosen moment rather than to the last time
somebody ran a script. It is strictly better than this script on the two
axes that matter most:

- **Window.** A daily dump means up to a day of logging gone. PITR's
  granularity is minutes.
- **Nothing to remember.** No laptop that has to be awake, no command anyone
  has to run, no silent gap because the trip away from home lasted ten days.

It is **not** strictly better on one axis, which is why this script still
earns its place: PITR lives inside the same Supabase project and the same
account. It is recovery from a mistake, not from the project being gone, the
account being locked, or a billing lapse. A dump on another disk is.

The cost is money, but not a plan change: prod's organization is already on
Pro, so scheduled backups are running today and PITR is an add-on on top of
something already being paid for rather than a jump from nothing. That makes
this a narrower decision than it first reads — the question is only whether
the window between scheduled backups is worth closing, not whether prod has
any provider-side protection at all. The tiers and the retention windows
move, so read the current matrix in the dashboard rather than any number
written here, and enable it under Database → Configuration → Backups.

**The recommendation, stated so it can be disagreed with:** turn PITR on for
prod the day daily logging starts, and keep the weekly dump as the
off-provider copy. The two protect against different failures and neither
substitutes for the other. Whether the monthly cost is worth it for two
people's meal logs is Brendan's call, and nothing here has been enabled.

**It was disagreed with. Decided 2026-12-07: no PITR.** The paragraph above
was written without a price next to it, and the price is the whole of what
settled it — $100/month for seven days of retention, charged per project and
explicitly outside the spend cap, with a Small compute add-on required
underneath. That is around $1,200 a year to narrow the exposure from hours
to minutes on two people's meal logs. The framing at the top of this section
— an add-on on something already being paid for, so a narrower decision than
it reads — was true and still misleading, because it invited the question
without the figure that answers it. These numbers are the day somebody last
looked, like the profile expiry further up: read the live matrix under
Database → Configuration → Backups before revisiting.

What stands in its place is `tool/backup_prod.sh` on a schedule, which
closes most of the same window for nothing and, unlike PITR, also covers the
failure PITR cannot — the project, the account or the billing relationship
going away. Two things follow that are worth saying plainly rather than
leaving implied. The exposure is now the hours since the last run, not
minutes. And that schedule does not exist yet: until it does, the window is
a day of provider snapshots plus whatever anyone last remembered to run by
hand, which on 2026-12-07 was nothing — the first prod schema change of this
release leaned on the provider's 11:37Z daily backup, not on a dump.

## Visibility

Giving up TestFlight gives up its crash reports and its feedback button,
so those get replaced or deliberately lived without. Until something exists
here, a problem on the partner's phone is invisible unless she describes
it — and "it did something weird" is not a bug report. The cheap version is
an error table the app writes to plus a "report a problem" affordance; the
standard version is Sentry or equivalent.

## Limits accepted deliberately

- **Updates need the home network.** Both phones and the Mac on it, Mac
  awake. Away from home there are no updates, which also means a bad build
  cannot be fixed remotely. This is the real cost of not using TestFlight,
  and it is accepted with eyes open.
- **The current provisioning profile expires 2027-12-04.** When it does,
  both apps stop launching until reinstalled. That belongs in a calendar,
  not in a surprise — but check the calendar entry against the build rather
  than trusting it, because registering a device reissues the profile and
  moves the date.
- **A lapsed membership has the same effect** as an expired profile, and so
  does an Xcode with no Apple ID signed in: the cached profiles keep
  working, and nothing can renew them.

## The release ritual

1. **The bump rides in the feature PR**, not after it: `pubspec.yaml` and
   `BuildInfo.appVersion`, name and build number, in one commit with the work.
   This used to be step 2, *after* "work lands on main" — which is not a rule
   anybody wrote, just what that ordering forced, and it cost a whole second
   PR and a second full CI cycle for two lines. Measured on #179: 15m43s,
   20m02s, and ~20m again after the merge, for a version bump.

   Two things make the ride-along safe now, and it would not have been before
   either of them. `build_info_test` — the sub-second assertion that those two
   lines agree — runs in the `guards` job and reports in about ninety seconds
   instead of twelve and a half minutes, so forgetting the second line is a
   cheap mistake rather than an expensive one; that is exactly what happened
   on #179. And `install_to_phones.sh prod` refuses a HEAD that is not an ancestor of
   `origin/main`, which is how the phones got ahead of main in `c4e99a2`.
   "Cannot get ahead" would be too strong: `ALLOW_OFF_MAIN=1` reopens it on
   purpose, for the evening when you mean it.

   The hazard the ride-along does add: two open PRs that both bump collide in
   `pubspec.yaml`, which is how `c4e99a2` lost a bump in a rebase.

   Be careful about what covers that, because the first version of this
   paragraph assigned it to CI and CI does not cover it. The `Version does not
   go backwards` step reads the *merge commit*, so it enforces one thing well
   — whatever lands, main's build number never decreases — and a collision
   that merely drops a bump leaves the number **equal**, which passes by
   design. So the collision is caught by neither CI nor the install script.
   What catches it is the release ritual itself: step 4 stamps the commit into
   the build and step 6 has you read the SHA off both phones, so a release
   whose bump went missing is visible at the moment you ship it rather than
   weeks later. Where several PRs are bundled (one CI run
   for several features), **one** bump covers the bundle.
2. Work lands on `main` through a PR, CI green.
3. If a migration is being promoted dev → prod: take a backup first
   (`tool/backup_prod.sh`), then promote, then confirm `supabase migration
   list` agrees for prod. The dump costs a minute and this is the step that
   can lose the logs.
4. `tool/install_to_phones.sh prod` - builds once with the prod config and
   the commit stamped in, then installs that exact bundle to every phone it
   finds. It refuses a dirty tree, because a stamped commit that does not
   describe what was built is worse than no stamp.
5. It keeps the `.app` under `releases/<version>+<sha>/` as the rollback
   copy, outside `build/` because `flutter clean` wipes that.
6. Open Settings on both phones and check the SHA is the one you shipped.

## What is deliberately not being built

fastlane, a macOS CI runner, `exportOptions.plist`, an App Store Connect
API key, release automation. Every item there exists to serve TestFlight or
the App Store. Revisit only if delivery has to work away from home.

---

## Still open — Brendan's calls

- **Crash and error reporting**: Sentry, the cheap error table, or nothing
  for now.
- **Point-in-time recovery** — **closed 2026-12-07: no.** Kept in this list
  rather than deleted from it, because an absent entry reads as an entry
  nobody ever raised. $100/month per project settled it; see §Backups.
- **Scheduling `tool/backup_prod.sh`** — open, and now load-bearing. With
  PITR declined, a dump nobody has run is the only off-provider copy there
  is, and the script is still something a person has to remember. It needs
  `HEARTH_PROD_DB_URL` reachable without a human present, which is the part
  that makes this a decision rather than a chore: a stored prod password is
  a new thing to protect. Until this exists, §Backups overstates what is
  protecting the logs.
- **Automatic dev → prod promotion** — **closed 2026-12-07: not built.**
  Kept here, like PITR above, because an absent entry reads as one nobody
  raised. It was planned and approved as the last phase of the process review,
  then dropped on two facts that were not on the table when it was approved.

  This repository is **public**, and a GitHub Actions artifact is downloadable
  by anyone who can read the repository — so the dump that rule 10 requires in
  front of a prod schema change cannot live in CI. That leaves shipping it to
  external storage, which is another credential and more surface, or leaning
  on the provider's nightly physical backup, which puts up to 24 hours of logs
  behind the one step most likely to lose them with nobody watching. Automated
  promotion therefore either breaks rule 10 or grows a second credentialled
  service to satisfy it.

  The recommendation on the table when it was dropped, for whoever picks this
  up: split it. `tool/promote.sh` for the write half, so the verified backup
  stays in front of the irreversible step, plus a parity job holding a role
  that can only `SELECT` from `supabase_migrations.schema_migrations` — data
  already public in this repo, so that credential leaks nothing a write role
  would. Neither exists today.

  What is accepted by not building it: nothing notices a migration that was
  merged and never promoted. That is the failure that once left three
  migrations local-only while every local check passed. The guard against it
  today is a person running `supabase migration list`, which is what rule 8
  already asks for and what this phase existed to stop relying on.
- **Whether an unlisted App Store release** is worth App Review later, in
  exchange for a permanent install and delivery that works away from home.
