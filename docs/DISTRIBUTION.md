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
com.brendangrady.hearth*, valid to **2027-09-01**, with the App Groups
entitlement signed. A free personal team could not have produced it, and
would have given a profile good for **seven days** — both phones dying
mid-week, every week, needing the Mac to revive.

The consequence worth writing down is the reverse one: the membership
cannot lapse without the share extension becoming unsignable and both
phones losing the app at the next reinstall.

## What each phone needs, once

- **Developer Mode** on — Settings → Privacy & Security → Developer Mode.
  It reboots the phone.
- **One cable session with the Mac**: trust the computer, register the
  device against the team, and tick *Connect via network* in Xcode's
  Devices window.

Brendan's phone is already paired — `xcrun devicectl list devices` knows it
by name and UDID — so it needs Developer Mode and the network tick, not a
fresh pairing. His partner's phone needs the full one-time trip.

After that, installs are wireless whenever the phones and the Mac are on
the same network.

## Two Supabase projects

Today there is exactly one project, and it is the one the phones will use.
`supabase db reset`, `supabase db push` and every local experiment point at
the database that would hold the daily logs. Working locally without
disturbing daily use is not possible in that arrangement — not as a matter
of discipline, as a matter of architecture.

- The **existing project becomes prod**. Nothing moves, nothing is
  migrated, the phones keep their data.
- A **new project becomes dev**. Local work links there.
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

Two gaps remain:

- **`pubspec.yaml` has never moved off `1.0.0+1`.** It advances per
  phone-facing release. The drift guard means that is two lines in one
  commit, not a thing to remember.
- **The commit SHA is not shown.** Version alone cannot distinguish two
  builds of the same version, which is exactly what iterating against two
  phones produces. The short SHA is passed at build time by the install
  script and joins the diagnostics line, so "has her phone got the fix?"
  becomes answerable by looking rather than by remembering.

## Rollback is a copy you kept, not a command

Direct install has no staged rollout and no previous version to revert to.
The only rollback is installing the last good build over the top, which
requires still having it. `tool/install_to_phones.sh` keeps each
phone-facing build under `releases/<version>+<sha>/`, outside `build/`,
which is gitignored and routinely wiped — an iOS build has already been
observed deleting `build/native_assets/`.

## The data becomes irreplaceable

Once the trial starts, the logs *are* the product.

- **Backups.** Point-in-time recovery on the prod project, or a scheduled
  `pg_dump` stored somewhere that is not that project.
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
- **The current provisioning profile expires 2027-09-01.** When it does,
  both apps stop launching until reinstalled. That belongs in a calendar,
  not in a surprise.
- **A lapsed membership has the same effect** as an expired profile.

## The release ritual

1. Work lands on `main` through a PR, CI green.
2. Bump `pubspec.yaml` — name and build number both.
3. Promote any migration dev → prod, and confirm `supabase migration list`
   agrees for prod.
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
- **Backup mechanism**: point-in-time recovery, or a scheduled dump.
- **Whether an unlisted App Store release** is worth App Review later, in
  exchange for a permanent install and delivery that works away from home.
