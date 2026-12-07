#!/usr/bin/env bash
#
# Build once, install to the household's phones over the home network.
#
# There is no TestFlight here (spec section 13, docs/DISTRIBUTION.md), so
# this is the whole delivery mechanism. Two things it is careful about,
# because both have a way of going wrong quietly:
#
#   1. The environment is never implicit. `dev` and `prod` are different
#      Supabase projects, and prod's database is the daily logs. A script
#      that defaulted to either would eventually point a phone at the wrong
#      one on a tired evening, and the failure would not be visible until
#      data was in the wrong place.
#
#   2. `flutter install` is deliberately not used. It has no --dart-define,
#      so it would rebuild without the config and without the commit stamp,
#      installing a differently-built app than the one just verified. The
#      build happens once here and Apple's own installer places that exact
#      bundle on each phone.
#
# Usage:
#   tool/install_to_phones.sh prod                 # every connected phone
#   tool/install_to_phones.sh dev  <udid> [<udid>] # only these
#
set -euo pipefail

die() { printf '%s\n' "$*" >&2; exit 1; }

[ $# -ge 1 ] || die "usage: tool/install_to_phones.sh <dev|prod> [device-udid ...]

The environment is required and has no default: prod is the phones' own
Supabase project, holding the daily logs."

ENVIRONMENT="$1"; shift
case "$ENVIRONMENT" in
  dev)  CONFIG="config/local.json" ;;
  prod) CONFIG="config/prod.json"  ;;
  *)    die "unknown environment '$ENVIRONMENT' (expected dev or prod)" ;;
esac

[ -f "$CONFIG" ] || die "No $CONFIG. It is gitignored and per-machine; see
the Secrets hygiene section of CLAUDE.md for what belongs in it."

# The filename decides which config is *read*; it decides nothing about which
# database the phones will then talk to. `config/*.json` is gitignored, so its
# contents are whatever is on this machine, and `config/hosted.json` sits in
# this tree today pointing at production under a name that does not say so.
# `tool/seeder/target.dart` was written after the same near miss one step
# earlier -- "a seeder that trusted the filename would have written a bulk
# batch straight into the phones' database" -- and this is that check, for the
# script that installs to the phones themselves.
#
# Run once, and keep both streams. The first version of this discarded stderr
# and then re-ran the resolver inside the `die` to recover it -- so the reason
# printed came from a different invocation than the one that failed, and a
# transient first failure whose second run succeeded produced a refusal with
# an empty body.
WHY="$(mktemp)"
trap 'rm -f "$WHY"' EXIT
RESOLVED="$(dart run tool/resolve_target.dart "$CONFIG" 2>"$WHY" \
  | sed -n 's/.*HEARTH_PROJECT=//p')" || true
[ -n "$RESOLVED" ] || die "Could not tell which Supabase project $CONFIG points at:

$(tail -5 "$WHY")

A localhost URL lands here too, and by design: the local \`supabase start\`
stack has no project ref, so it cannot be named, and 'cannot be named' is the
honest answer rather than 'not prod, therefore dev'. Point this at the dev
project if you meant dev."
[ "$RESOLVED" = "$ENVIRONMENT" ] || die "$CONFIG points at the $RESOLVED project, but '$ENVIRONMENT' was asked for.

Installing this would point a phone at the wrong database, and nothing would
look wrong until data was in the wrong place. Fix the config, or name the
environment it actually holds."

SHA="$(git rev-parse --short HEAD)"
VERSION="$(sed -n 's/^version: *//p' pubspec.yaml)"

# A prod build must be a commit that is on `main`. This is the guard that
# `c4e99a2` needed and did not have: a version bump made on `release/1.0.1`
# reached the phones, then the rebase onto main dropped it, and the phones
# were left running a build number main had never held. Nothing noticed,
# because `build_info_test` checks that pubspec and `BuildInfo` *agree* and
# never that either went up -- and against what the phones have, there was
# nothing in the repository to compare with at all.
#
# Keeping the phones at or behind main means a shipped commit is one main can
# account for. Not "impossible", which is what this comment said until review
# pointed at the next eight lines: `ALLOW_OFF_MAIN=1` reopens it deliberately,
# and `ALLOW_DIRTY=1` reopens the stamp. Both are escape hatches for a real
# evening, and a guard with an advertised bypass is a guard, not a proof.
#
# Three outcomes, kept apart on purpose. The first version of this swallowed
# both the fetch's failure and merge-base's errors, so being offline, having
# no credentials, or having no remote named `origin` all produced the same
# refusal as a genuinely off-main HEAD -- and that refusal recommended
# `ALLOW_OFF_MAIN=1`, so the guard's own failure mode trained the operator to
# switch it off. A guard you cannot distinguish from a network error is one
# that gets bypassed on the evening it matters.
if [ "$ENVIRONMENT" = "prod" ]; then
  if ! FETCH_WHY="$(git fetch --quiet origin main 2>&1)"; then
    die "Could not fetch origin/main, so there is nothing to check this build against:

$FETCH_WHY

This is not a refusal of the build -- it is not knowing. Get network or
credentials and re-run. ALLOW_OFF_MAIN=1 would skip the check entirely, which
is not the same as passing it."
  fi
  if ! git rev-parse --verify --quiet refs/remotes/origin/main >/dev/null; then
    die "The fetch succeeded but refs/remotes/origin/main still does not resolve,
so this checkout cannot say what main contains. Check the remote's refspec."
  fi
  if ! git merge-base --is-ancestor HEAD refs/remotes/origin/main; then
    [ "${ALLOW_OFF_MAIN:-0}" = "1" ] || die "$SHA is not on origin/main, so this build is not a commit main can account for.

That is how c4e99a2 happened: the phones went ahead of main, the commit that
put them there was later dropped in a rebase, and no check could see it.
Merge first, or re-run with ALLOW_OFF_MAIN=1 and accept that the phones will
be running something main does not contain."
  fi
fi

# A stamped commit from a dirty tree is a lie, and this stamp exists so that
# "has her phone got the fix?" can be answered by looking. Dev builds are
# allowed to be dirty; that is what they are for.
if [ "$ENVIRONMENT" = "prod" ] && [ -n "$(git status --porcelain)" ]; then
  [ "${ALLOW_DIRTY:-0}" = "1" ] || die "The working tree has uncommitted changes, so $SHA does not describe
what would be installed. Commit them, or re-run with ALLOW_DIRTY=1 if you
genuinely mean to put an unidentifiable build on a phone."
fi

# Physical iOS devices only. A simulator reports emulator=true, and macOS is
# not a phone; installing to either by accident wastes a build and, worse,
# reads as success.
if [ $# -gt 0 ]; then
  DEVICES=("$@")
else
  # Not `mapfile`: macOS ships bash 3.2, which does not have it, and this
  # is the auto-discovery path - the one that would break on the machine
  # this script exists for.
  DEVICES=()
  while IFS= read -r line; do
    [ -n "$line" ] && DEVICES+=("$line")
  done < <(flutter devices --machine 2>/dev/null | python3 -c '
import json, sys
try:
    devices = json.load(sys.stdin)
except Exception:
    sys.exit(0)
for d in devices:
    if d.get("targetPlatform") == "ios" and not d.get("emulator", True):
        print(d["id"])
')
fi

if [ "${#DEVICES[@]:-0}" -eq 0 ]; then
  die "No physical iPhone is reachable.

Each phone needs, once: Developer Mode on (Settings > Privacy & Security >
Developer Mode, which reboots it), a cable session with this Mac to trust it
and register it, and 'Connect via network' ticked in Xcode's Devices window.
After that it needs only to be unlocked and on the same network as this Mac."
fi

printf 'Building %s from %s (%s) for %d phone(s)\n' \
  "$VERSION" "$CONFIG" "$SHA" "${#DEVICES[@]}"

flutter build ios --release \
  --dart-define-from-file="$CONFIG" \
  --dart-define=GIT_SHA="$SHA"

APP="build/ios/iphoneos/Runner.app"
[ -d "$APP" ] || die "The build reported success but $APP is not there."

# Direct install has no staged rollout and nothing to revert to, so the only
# rollback is a copy of the previous build. build/ is wiped by flutter clean
# and by an iOS build of the other flavour, so the copy lives outside it.
KEEP="releases/${VERSION}+${SHA}"
mkdir -p "$KEEP"
rm -rf "${KEEP:?}/Runner.app"
cp -R "$APP" "$KEEP/Runner.app"

FAILED=0
for device in "${DEVICES[@]}"; do
  printf '\nInstalling to %s\n' "$device"
  if ! xcrun devicectl device install app --device "$device" "$APP"; then
    printf 'FAILED to install to %s\n' "$device" >&2
    FAILED=1
  fi
done

[ "$FAILED" -eq 0 ] || die "
At least one phone did not get this build. The ones that did are now on
$SHA and the ones that did not are on whatever they had; they are no longer
the same. Re-run for the phone that failed before assuming otherwise."

cat <<DONE

Installed $VERSION ($SHA) from $CONFIG to ${#DEVICES[@]} phone(s).
Rollback copy kept at $KEEP/Runner.app

Confirm on each phone: Settings > Syncing, where the diagnostics line should
end with "build $SHA". If it does not, that phone is running something else.
DONE
