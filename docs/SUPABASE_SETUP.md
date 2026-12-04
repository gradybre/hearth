# Supabase setup

Everything in `supabase/migrations/` runs against a local Postgres with no
account at all, so the schema and its policies are developed and validated
before any hosted project exists. This checklist is what to do when you're
ready to put Hearth on a real project.

**You are not the blocker.** The local stack issues real `sb_publishable_…`
keys and runs full Auth, Storage, and a mail catcher, so accounts, household
linking, and RLS under real user sessions are all built and verified locally.
Creating the hosted projects is a deploy step at the end of Phase 1, not a
prerequisite for building. Only two things genuinely cannot be exercised
locally, and both are called out below: leaked-password protection, and real
email delivery.

**I never handle keys.** Every step below that involves a credential is yours;
the repo only ever contains `config/example.json`, which has key names and
empty values.

---

## Local development (no account needed)

```bash
colima start          # container runtime — not Docker Desktop
supabase start        # local Postgres + Auth + Storage
supabase db reset     # re-apply every migration from scratch
supabase stop         # when you're done
```

`supabase start` prints a local URL and keys. Those are development values for
a stack listening on localhost, and are not production secrets — but generate
`config/local.json` from them rather than pasting them anywhere:

```bash
supabase status -o json | python3 -c 'import json,sys; d=json.load(sys.stdin); \
  json.dump({"SUPABASE_URL": d["API_URL"], \
             "SUPABASE_PUBLISHABLE_KEY": d["PUBLISHABLE_KEY"]}, \
            open("config/local.json","w"), indent=2)'
```

Then run against it:

```bash
flutter run -d ios --dart-define-from-file=config/local.json
```

The integration suite runs against this stack:

```bash
HEARTH_LIVE=1 flutter test --tags live test/integration
```

It is gated on the environment variable as well as the tag so a plain
`flutter test` skips it — a suite that goes red because a container is down
teaches everyone to ignore red.

Confirmation emails do not leave the machine — the local stack catches them at
**http://127.0.0.1:54324** (Mailpit). That is where to click the link when
testing sign-up.

---

## When you create the hosted projects

### 1. Two projects, not one

Both exist already: **hearth** and **hearth-test**. Since the distribution
decision they have names for their jobs — `hearth` is **prod**, the database
on the phones, and `hearth-test` is **dev**, what local work links to and
what the live integration suite runs against (spec §9.3). Pointing either
the tests or a local `db reset` at prod would let a failing test or a bad
migration reach the actual recipes and logs; that is what the split is for,
and it is CLAUDE.md's rule 9.

### 2. Settings to change in the dashboard

Under **Authentication → Sign In / Providers → Email**:

- [ ] **Confirm email** — on. (Spec §8.3 requires email verification.)
- [ ] **Minimum password length** — 12, matching `supabase/config.toml`.
- [ ] **Password requirements** — lowercase, uppercase, and digits.

Under **Authentication → URL Configuration**:

- [ ] **Site URL** — this is where a confirmation email sends someone *after*
      verifying. It defaults to `http://localhost:3000`, which is nothing: the
      account is confirmed and the browser then shows a connection error, which
      reads exactly like a broken app to whoever just signed up.

      Interim: set it to any page that loads. The real answer is a deep link
      back into Hearth, recorded in the gaps below.

Under **Authentication → Attack Protection**:

- [ ] **Leaked password protection** — on. This is the HaveIBeenPwned check
      from §8.3, and it exists only in the hosted dashboard; there is no local
      equivalent, so it cannot be verified by `supabase db reset`.

### 3. A storage bucket for recipe photos

Recipe photos are on-device only until this exists (spec §5.2). Under
**Storage**, create a bucket named `recipe-photos`, **not public** — the photos
are household data and RLS is what guards them, exactly as for every table.

### 4. Get the client configuration

From **Project Settings → API Keys**, copy:

- the **Project URL**
- the **publishable** key (`sb_publishable_…`)

Create `config/local.json` (gitignored) from the committed template:

```bash
cp config/example.json config/local.json
```

Fill in those two values. Both are public by design and safe in the app
bundle — RLS is what protects the data behind them (§8.1). A test asserts the
compiled-in key is not a secret one and fails the build if it ever is.

Which file points where — all gitignored except the template:

| File | Project | Used by |
|---|---|---|
| `config/local.json` | `hearth-test` (dev) | day-to-day `flutter run`, `supabase link` |
| `config/prod.json` | `hearth` (prod) | `tool/install_to_phones.sh prod` — the phones |
| `config/hosted-test.json` | `hearth-test` (dev) | `test/support/live_config.dart`, the live suite |
| `config/localstack.json` | `127.0.0.1:54321` | the Colima stack |
| `config/example.json` | — | the committed template: key names, empty values |

`config/hosted.json` is an older name for what `config/prod.json` now holds
and nothing reads it. Deleting it is safe; leaving it is a build pointed at
prod by a filename that does not say so.

### 5. What must never leave the dashboard

The **secret** key (`sb_secret_…`) bypasses RLS entirely. It goes in Edge
Function secrets and nowhere else:

```bash
supabase secrets set SUPABASE_SECRET_KEY=...
supabase secrets set ANTHROPIC_API_KEY=...      # Phase 3
supabase secrets set USDA_FDC_API_KEY=...       # Phase 2
```

Never in `config/`, never in the repo, never pasted into a chat. If one ever
lands in a commit: say so immediately and rotate it.

### 6. Push the schema

The two projects, created 2026-08-29. These are identifiers, not secrets: the
ref is the project's hostname and is embedded in every client request. The keys
and the database password are not here and never will be.

| Project | Ref | Role |
|---|---|---|
| `hearth` | `iizsdbvohyhwbukrwilf` | **prod** — the phones |
| `hearth-test` | `rhyomdiihpiigynzeshu` | **dev** — local work, and the live suite (§9.3) |

`hearth-test` was paused by the free plan's inactivity timer. Restoring it is
a dashboard button and nothing else — `supabase projects` has `list`,
`create`, `api-keys` and `delete`, and no way to un-pause — so it is the one
step of this that cannot be scripted.

Switching between them — and between either and the local stack — is one
command:

```bash
supabase link --project-ref iizsdbvohyhwbukrwilf   # or the test ref
supabase db push
```

Both projects carry the full schema and all four functions — as of
2026-11-30, and not before. That sentence used to be here without the date
and it was not true: restoring `hearth-test` showed **8 of 46 migrations**
applied, the last in August, and only `recipe-ai` (v7) and `usda-lookup`
(v5) deployed against prod's v29 and v11. Dev had been written down as
equivalent and left behind for three months, which is the other half of why
the live suite was quiet. `supabase db push` applied the missing 38 and
`supabase functions deploy` brought all four up; `supabase migration list
--linked` now reports 46 in both and nothing on either side alone.

The lesson is the one rule 8 already states, pointed at the second project:
a migration is not done until it is pushed, and "pushed" means pushed to
each project that is supposed to have it.

### The live suite runs against `hearth-test`, not the real one

`test/support/live_config.dart` reads `config/hosted-test.json`, so
`HEARTH_LIVE=1 flutter test --tags live test/integration` never touches the
phones' recipes or logs. Its publishable key is already in that file. Dev and
the live suite are the same project, which is deliberate: a suite that may
wipe what it runs against is what a dev database is for.

**One thing still outstanding, and it is yours** — dev carries only the
secrets Supabase provisions itself (`SUPABASE_URL`, `SUPABASE_DB_URL`,
`SUPABASE_JWKS`, the key triples). Every secret Hearth adds is absent, so the
function suites will fail there with "…is not set on this project" until you
run, with the real values:

```bash
supabase secrets set USDA_FDC_API_KEY=... --project-ref rhyomdiihpiigynzeshu
supabase secrets set ANTHROPIC_API_KEY=sk-ant-... --project-ref rhyomdiihpiigynzeshu
supabase secrets set AI_MONTHLY_CEILING_USD=... --project-ref rhyomdiihpiigynzeshu
```

Prod also holds `GOOGLE_OAUTH_CLIENT_ID`, `GOOGLE_OAUTH_CLIENT_SECRET`,
`SDM_PROJECT_ID` and `NEST_CALLBACK_URL` for the thermostat. Those are the
House pillar rather than v1, and `NEST_CALLBACK_URL` embeds a project ref, so
dev's would have to be a different value and a second redirect URI on the
Google side. Left unset deliberately — not forgotten.

`supabase secrets list` prints names and digests, never values, which is why
the gap above could be read off it without a key passing through anything.

The sync suites (`round_trip_live_test`, `library_sync_live_test`,
`ingredient_match_delete_live_test`) need none of this — they connect to the
local stack at a hardcoded `http://127.0.0.1:54321` and read its own
publishable key from `config/localstack.json`. They read
`config/local.json` until #167; that file names a hosted project, so they
were presenting a key the stack had never issued.
`test/architecture/live_suites_read_the_right_config_test.dart` holds the
line now — statically, because these suites are `--tags live` and CI does
not run them.

---

## Known gaps, recorded rather than forgotten

- **Dev's dashboard settings have never been applied.** §2 and §3 above are
  a per-project checklist, and `hearth-test` has had neither: no
  confirm-email, no 12-character minimum, no leaked-password protection, no
  `recipe-photos` bucket. Signing up against dev will therefore behave
  differently from signing up against prod, which makes dev a weak rehearsal
  for exactly the flow it is most useful for. `supabase config push` would
  carry the password rules across, but `config.toml` has
  `site_url = "http://127.0.0.1:3000"`, so pushing it as it stands would set
  dev's Site URL to a dead address — the failure §2 warns about. Edit that
  line first or do it in the dashboard.
- **The email confirmation link does not come back to the app.** Supabase
  verifies the address and then redirects to the Site URL, so the last thing a
  new user sees is a web page rather than Hearth. The fix is a deep link — a
  `hearth://` URL scheme registered in the iOS and macOS targets, added to
  **Authentication → URL Configuration → Redirect URLs**, and handled by
  `supabase_flutter`, which listens for auth callbacks already. Belongs with
  **§10 phase 5 (household sharing polish)**, and should land *before* a second
  person is invited: the first-run experience is the whole of what they see.
  The recovery half of this is now done and verified — see *Password
  recovery* below — so the remaining work is a second host on the same
  scheme, `hearth://confirm` alongside `hearth://recovery`, plus the
  dashboard entry for it.

- **A share code cannot be rotated.** `households.share_code` is generated once
  and there is no way to issue a new one, so a code that leaks — read aloud,
  screenshotted, pasted into a chat — lets anyone with an account join that
  household and read and edit the shared library forever. §5.1 does not call
  for rotation, but it is the obvious companion to unlinking, which is also
  unbuilt. Phase 5, with unlink.

- **Data written before first sign-in is not adopted.** An unconfigured build
  writes under a fixed `local-household` id; signing in switches to a real one,
  and those rows stay behind on disk rather than moving across. Only affects a
  development build — a real user signs up before they have a library — but it
  is a re-stamp plus a sync backfill if it ever needs doing.
- **Recipe photos are not synced.** They are written to the device and
  recorded in a local-only table; the upload half needs the bucket above.

- **Cross-household RLS negative tests are deferred** (§8.2, §12) — the
  accepted risk being that only two people have data. The trigger to pull them
  forward is a third person joining a household, which is exactly when the
  blast radius stops being small.
- **Unlinking a household is not implemented.** §5.1 says the shared library
  should be duplicated into each person's new solo household; that is a deep
  copy with full id remapping and needs its own change.
- **Joining carries the joiner's library with them.** §5.1 covers the reverse
  direction only, so this was a judgement call — flagged for confirmation in
  `20260827190500_household_join.sql`.

---

## Password recovery (spec §8.3, R13)

The app half is built and tested. The project half is not, and cannot be done
from here — it needs the dashboard.

### What the app does now

`Forgot password?` and Settings → Reset password both ask Supabase to mail a
link. **No `redirectTo` is sent unless one is configured**, so out of the box
the link lands on the project's own page in a browser, exactly as it always
has. Both screens say so rather than promising an in-app step.

That default is deliberate. A `redirectTo` the dashboard has not been told to
allow produces a link that *looks* right and goes nowhere, which is worse than
one that plainly goes elsewhere.

### Turning the in-app flow on

Two changes that must happen together. Either one alone is worse than neither.

1. **In the Supabase dashboard** — Authentication → URL Configuration → 
   Redirect URLs — add `hearth://recovery`. This is Brendan's to do: it is a
   change to a live project, and the destination is a decision about what the
   household owns, not something to invent here. It is **per project**: doing
   it for prod says nothing about dev.

2. **In the app's config**, pass the same value:

   ```
   --dart-define=SUPABASE_RECOVERY_REDIRECT=hearth://recovery
   ```

   It belongs in whichever config file points at a project whose dashboard
   has been told to allow it, alongside `SUPABASE_URL` and the publishable
   key. It is not a secret — it is a scheme name that ships in the bundle
   anyway. **Set in `config/prod.json`; deliberately not in
   `config/local.json`**, because dev's dashboard has not been told about it
   and a `redirectTo` the project does not allow produces a link that looks
   right and goes nowhere.

Once both are set, a recovery link opens the app, `passwordRecovery` fires,
and the app shows the new-password screen and **nothing else** until the
password is set — a recovery session is signed in, so without that gate the
app would open on the meal plan holding a session minted by an email.

**Delivery is verified**, on the simulator and on macOS, 2026-12-04. Method,
so it can be repeated without a real email: run the app, fire
`hearth://recovery?code=not-a-real-code` at it, and watch the log for

```
INFO: handle deeplink uri
WARNING: AuthException(message: Code verifier could not be found in local storage.)
```

Both lines together are the pass. The exception is the *expected* answer to a
fabricated code — it proves the link arrived, `supabase_flutter` recognised it
as an auth callback, and the exchange got as far as looking for the PKCE
verifier. Silence is the failure.

**On iOS the first such link raises a system dialog, `Open in "Hearth"?`, and
nothing is delivered until someone taps Open.** That is ordinary iOS behaviour
for a custom scheme, not a fault, but it costs a tap that no one warns you
about, and an undismissed one looks exactly like a dead link — it is what made
this flow appear broken for an afternoon. Worth knowing before concluding
anything from a link that "did nothing".

### A trap for whoever reads `ios/Runner/AppDelegate.swift` next

That override claims the whole `hearth://` scheme for the share extension and
returns `true` without calling `super`, which looks exactly like a bug that
would eat recovery links — `super` is what hands a URL to the registered
plugins, `app_links` among them, and `app_links` is what `supabase_flutter`
listens to.

It is not one, and the narrowing was written, tested and then reverted here
rather than left in. `ios/Runner/Info.plist` declares a
`UIApplicationSceneManifest` with `SceneDelegate: FlutterSceneDelegate`, so
iOS delivers URL opens to the **scene** delegate and never calls
`application(_:open:options:)` at all. Measured both ways on the simulator:
with the scheme-only match and with a host check added, the link arrives
identically. Narrowing it changes nothing today.

Which cuts the other way too — the share extension's own `hearth://shared`
handling runs through that same dead path, so whether its bring-forward still
works is an open question this did not answer.

### Why the link dead-ends until then

Worth stating plainly, because it looks like two separate faults and is one.
With no `redirectTo` configured, Supabase sends the link to the project's
**Site URL** — `http://localhost:3000` out of the box, per §2 — so the last
thing you see is a connection error. Pointing the Site URL at a page that
loads does **not** fix it: the SDK is on PKCE (gotrue's default, not
overridden in `lib/app/bootstrap.dart`), and `resetPasswordForEmail` mints a
code challenge whose verifier is stored on the device that asked. The link
carries a `code` that only that device's Hearth can exchange, so no web page
can complete a reset, ever. The deep link is not a nicety on top of a working
web flow; it is the only flow there is.

If this is discovered the hard way — locked out, with no build carrying the
redirect — the way back in is the Admin API against the project, which can
set a password directly. It needs the project's secret key, which goes in the
Keychain and not the shell, for the reasons in
[DISTRIBUTION.md](DISTRIBUTION.md#taking-one).

### Where the scheme is registered

| Platform | Registered | Notes |
|---|---|---|
| iOS | yes | `ios/Runner/Info.plist`, shared with the share extension |
| macOS | yes | `macos/Runner/Info.plist` |
| Windows | **no** | Needs a registry protocol handler at install time; not done, and not pretended otherwise |

Windows recovery therefore still lands on the project's web page even with the
redirect configured. That is a gap, it is named here, and it is the reason the
redirect is opt-in rather than assumed.

### What has not been verified

Honestly, because the release gate in the handoff asks for exactly this and
none of it can be done from a development machine without the hosted project:

- A real reset email received, and its link completing the flow end to end.
  What *is* verified is the half that needed a device: a `hearth://recovery`
  link reaches the app and gets as far as the PKCE exchange, on iOS and
  macOS. What is still untested is Supabase actually minting such a link and
  mailing it, which needs the dashboard entry in place.
- Whether a link opened on a **different device** from the one that asked can
  complete it. Same-device delivery working says nothing about this — the
  PKCE verifier is written by the device that called
  `resetPasswordForEmail`, so the honest expectation is that it cannot, and
  the test is to ask from the phone and open on that same phone.
- The project's own password policy, which the app deliberately does not
  duplicate: it shows what the server says rather than guessing the rule.
- Old-password behaviour after a reset, and signing in fresh with the new one.

Until those are done against the hosted project, **production recovery is
unfinished** regardless of what the tests say. The tests cover the app's
behaviour given a recovery session; they cannot cover an email arriving.
