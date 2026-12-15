#!/usr/bin/env bash
#
# Build and launch Hearth on a simulator that belongs to one environment, and
# only that one: "Hearth Dev" for the dev project, "Hearth Prod" for prod.
#
# Why two simulators rather than one. The app keeps its Supabase session in
# the Keychain under a single key (SecureSessionStorage.sessionKey), and the
# Keychain belongs to the simulator, not to the build. One simulator switched
# between dev and prod therefore holds one project's refresh token while
# talking to the other, which the server rejects, and the app signs out. Give
# each project its own simulator and each keeps its own session: sign in once,
# at the Mac, and every later build installed over the top of it opens
# already signed in. No password is stored anywhere, here or in the app.
#
# What ends a session anyway: signing out in the app, erasing the simulator,
# or the project revoking it. Then sign in once more by hand.
#
# Usage:
#   tool/sim.sh dev                  # build, install, launch on Hearth Dev
#   tool/sim.sh prod                 # the same on Hearth Prod
#   tool/sim.sh prod --launch-only   # skip the build, open what is installed
#
# prod is the household's real data. Anything done in the Prod simulator is
# done to the daily logs, the same as on a phone.
#
set -euo pipefail

die() { printf '%s\n' "$*" >&2; exit 1; }

BUNDLE_ID="com.brendangrady.hearth"
DEVICE_TYPE="com.apple.CoreSimulator.SimDeviceType.iPhone-18-Pro"

[ $# -ge 1 ] || die "usage: tool/sim.sh <dev|prod> [--launch-only]

The environment is required and has no default: prod is the phones' own
Supabase project, holding the daily logs."

ENVIRONMENT="$1"; shift
case "$ENVIRONMENT" in
  dev)  CONFIG="config/local.json"; SIM_NAME="Hearth Dev"  ;;
  prod) CONFIG="config/prod.json";  SIM_NAME="Hearth Prod" ;;
  *)    die "unknown environment '$ENVIRONMENT' (expected dev or prod)" ;;
esac
# For the tests only, which need a config whose project they control. The
# check below still reads whatever file this names, so it moves nothing past
# the guard.
CONFIG="${HEARTH_SIM_CONFIG:-$CONFIG}"

LAUNCH_ONLY=0
for arg in "$@"; do
  case "$arg" in
    --launch-only) LAUNCH_ONLY=1 ;;
    *) die "unknown option '$arg' (expected --launch-only)" ;;
  esac
done

[ -f "$CONFIG" ] || die "No $CONFIG. It is gitignored and per-machine; see
the Secrets hygiene section of CLAUDE.md for what belongs in it."

# The same check install_to_phones.sh makes, for the same reason: the
# filename decides which config is read, not which database it names. A dev
# simulator pointed at prod would carry the dev session into prod's sign-in
# screen at best, and write to the logs at worst.
WHY="$(mktemp)"
LOCK="build/.sim.lock"
cleanup() {
  rm -f "$WHY"
  [ "${HOLDS_LOCK:-0}" = "1" ] && rmdir "$LOCK" 2>/dev/null
  return 0
}
trap cleanup EXIT
RESOLVED="$(dart run tool/resolve_target.dart "$CONFIG" 2>"$WHY" \
  | sed -n 's/.*HEARTH_PROJECT=//p')" || true
[ -n "$RESOLVED" ] || die "Could not tell which Supabase project $CONFIG points at:

$(tail -5 "$WHY")"
[ "$RESOLVED" = "$ENVIRONMENT" ] || die "$CONFIG points at the $RESOLVED project, but '$ENVIRONMENT' was asked for.

Launching this would put a $RESOLVED session in the $SIM_NAME simulator. Fix
the config, or name the environment it actually holds."

# The simulator, by name, made if it does not exist. The newest iOS runtime
# that can run DEVICE_TYPE, so a fresh one is never older than what the phones
# run. "That can run it" matters: Xcode installs device-specific runtimes
# beside the general one (iOS-27-2-iPhone19-4 next to iOS-27-2), and the
# newest by version alone is one of those, which refuses the device.
#
# A same-named simulator that exists but is unavailable (an Xcode update
# removed its runtime) is a refusal, not a cue to make another: the new one
# would have no session, and if the runtime came back there would be two of
# the name and no telling which one holds it.
udid_of() {
  xcrun simctl list devices -j | python3 -c '
import json, sys
name = sys.argv[1]
found = [d for devices in json.load(sys.stdin)["devices"].values()
         for d in devices if d["name"] == name]
usable = [d for d in found if d.get("isAvailable")]
if len(found) > 1:
    print("several"); sys.exit(0)
if found and not usable:
    print("unavailable"); sys.exit(0)
print(usable[0]["udid"] if usable else "")
' "$1"
}

UDID="$(udid_of "$SIM_NAME")"
case "$UDID" in
  several) die "More than one simulator is named $SIM_NAME, so there is no telling
which one holds the session. Delete the one you are not signed in on
(xcrun simctl list devices) and re-run." ;;
  unavailable) die "$SIM_NAME exists but its iOS runtime is no longer installed, so it
cannot boot. Install that runtime again (Xcode > Settings > Components) to
keep its session, or delete it to start afresh and sign in again." ;;
esac
if [ -z "$UDID" ]; then
  RUNTIME="$(xcrun simctl list runtimes available -j | python3 -c '
import json, sys
device = sys.argv[1]
ios = [r for r in json.load(sys.stdin)["runtimes"]
       if r.get("platform") == "iOS" and r.get("isAvailable")
       and any(d["identifier"] == device
               for d in r.get("supportedDeviceTypes", []))]
ios.sort(key=lambda r: [int(p) for p in r["version"].split(".")])
print(ios[-1]["identifier"] if ios else "")
' "$DEVICE_TYPE")"
  [ -n "$RUNTIME" ] || die "No installed iOS runtime can run $DEVICE_TYPE."
  UDID="$(xcrun simctl create "$SIM_NAME" "$DEVICE_TYPE" "$RUNTIME")"
  printf 'Created simulator %s (%s)\n' "$SIM_NAME" "$UDID"
fi

# Booting an already-booted device is an error to simctl and nothing to us.
xcrun simctl boot "$UDID" 2>/dev/null || true
# The window is a nicety, not a requirement: the app runs on a booted device
# with or without one, and not every Xcode install ships Simulator.app.
SIM_APP="$(xcode-select -p)/Applications/Simulator.app"
if [ -d "$SIM_APP" ]; then
  open "$SIM_APP" --args -CurrentDeviceUDID "$UDID" || true
fi
xcrun simctl bootstatus "$UDID" >/dev/null

if [ "$LAUNCH_ONLY" -eq 0 ]; then
  # Every simulator build lands in the same build/ios/iphonesimulator, so two
  # runs overlapping (dev and prod, or two sessions) could install one
  # project's bundle in the other project's simulator: the config check above
  # is about the file, not the bundle. The lock covers this script against
  # itself. It cannot cover a bare `flutter build` or `flutter run` for a
  # simulator in this checkout at the same moment, so do not run one alongside.
  mkdir -p build
  mkdir "$LOCK" 2>/dev/null || die "Another tool/sim.sh is building in this checkout ($LOCK exists).
Wait for it to finish. If none is running, the lock is left over from a run
that was killed: remove it with rmdir $LOCK and re-run."
  HOLDS_LOCK=1
  SHA="$(git rev-parse --short HEAD)"
  printf 'Building from %s (%s) for %s\n' "$CONFIG" "$SHA" "$SIM_NAME"
  flutter build ios --simulator --debug \
    --dart-define-from-file="$CONFIG" \
    --dart-define=GIT_SHA="$SHA"
  APP="build/ios/iphonesimulator/Runner.app"
  [ -d "$APP" ] || die "The build reported success but $APP is not there."
  # Installed over the top, never uninstalled first: the session lives in
  # this simulator's Keychain and an install leaves it where it is.
  xcrun simctl install "$UDID" "$APP"
  rmdir "$LOCK"; HOLDS_LOCK=0
  BUILT="a $ENVIRONMENT build of $SHA"
else
  # Nothing here can tell which project an installed bundle was built for,
  # so say what was launched, not what it talks to.
  BUILT="the build already installed"
fi

xcrun simctl get_app_container "$UDID" "$BUNDLE_ID" >/dev/null 2>&1 \
  || die "Hearth is not installed on $SIM_NAME. Run without --launch-only."

xcrun simctl terminate "$UDID" "$BUNDLE_ID" 2>/dev/null || true
xcrun simctl launch "$UDID" "$BUNDLE_ID" >/dev/null

printf 'Hearth is running on %s (%s): %s.\n' "$SIM_NAME" "$UDID" "$BUILT"
