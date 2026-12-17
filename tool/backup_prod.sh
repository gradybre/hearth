#!/usr/bin/env bash
# A dump of prod, taken by hand, into a place that is not prod.
#
# Once the trial starts the logs *are* the product, and there is currently no
# copy of them anywhere. This is the cheapest thing that closes that: a
# `pg_dump` the caller runs, writing a timestamped file wherever they say.
# It is the weaker of the two options in docs/DISTRIBUTION.md — point-in-time
# recovery is stronger and is a setting rather than a script — and it is here
# because it costs nothing and works today.
#
# **It never contains a credential.** The connection string arrives in
# `HEARTH_PROD_DB_URL` from the caller's shell and is never written to a file
# in this repository, never echoed, and never included in an error message.
# With the variable absent the script refuses rather than attempting a
# connection, because a backup script that falls back to a default is a
# backup script that one day dumps the wrong database.
#
# **It writes nothing until the dump has succeeded.** Everything lands on a
# `.partial` name and is renamed at the end. A half-written file that sorts
# newest is worse than no file at all: it is the one you would reach for.
#
# **And it reads back what it wrote.** `pg_restore --list` has to parse the
# archive and find table data in it before the file is given its real name.
# That is not a restore — only §Backups' rehearsal is — but it does rule out
# the failure where the dump is zero bytes and nobody looks for two months.
#
# macOS ships bash 3.2, so: no `mapfile`, no associative arrays, no `${v^^}`.
#
# Usage:  HEARTH_PROD_DB_URL='postgresql://…' tool/backup_prod.sh <output-dir>

set -euo pipefail

# Distinct codes, because the whole point of a guard is that the failure says
# which guard it was. The docs quote these.
E_USAGE=2    # wrong arguments
E_NO_URL=3   # HEARTH_PROD_DB_URL unset or empty
E_BAD_URL=4  # it is set, but it is not a postgres URI
E_NO_DEST=5  # the output directory is missing, not a directory, or read-only
E_NO_TOOL=6  # pg_dump/pg_restore missing or too old for a v17 server
E_DUMP=7     # the dump itself failed, or came back unreadable

# The schemas Hearth owns. `supabase_migrations` is included deliberately: it
# is what `supabase migration list` reads, so a restore that leaves it behind
# produces a database whose contents are right and whose migration history
# claims nothing has ever been applied.
DUMP_SCHEMAS='public private supabase_migrations'

# config.toml pins the server at major_version = 17. pg_dump refuses to dump a
# server newer than itself, and the failure it gives is about internal catalog
# versions rather than about the thing you need to fix, so check it here and
# say the actual sentence. Homebrew's libpq is keg-only and not on PATH by
# default, which is exactly how you end up with an old pg_dump from somewhere
# else; `HEARTH_PG_DUMP` points at the right one without editing PATH.
SERVER_MAJOR=17

usage() {
  cat <<'EOF'
Usage: HEARTH_PROD_DB_URL='postgresql://…' tool/backup_prod.sh <output-dir>

Writes three files into <output-dir>, stamped with the UTC time of the run:

  hearth-prod-<stamp>.dump       custom-format pg_dump of public, private
                                 and supabase_migrations (schema + data)
  hearth-prod-<stamp>-auth.sql   data-only dump of auth.users and
                                 auth.identities — the accounts every
                                 household row points at
  hearth-prod-<stamp>.sha256     checksums of both, for verifying the copy
                                 that ends up on another disk

Environment:
  HEARTH_PROD_DB_URL   required. The prod connection string (direct
                       connection, not the pooler). Keep it in the Keychain
                       and export it from there; never type it inline, and
                       never put it in a file in this repo.
  HEARTH_PG_DUMP       optional. Path to pg_dump if it is not on PATH, e.g.
                       /opt/homebrew/opt/libpq/bin/pg_dump

The restore procedure, and how often to run this, are in
docs/DISTRIBUTION.md under "Backups".
EOF
}

die() {
  # Status first, then the sentence. Never the connection string.
  local status=$1
  shift
  printf 'backup_prod: %s\n' "$1" >&2
  shift
  while [ $# -gt 0 ]; do
    printf '              %s\n' "$1" >&2
    shift
  done
  exit "$status"
}

case "${1:-}" in
  -h|--help)
    usage
    exit 0
    ;;
esac

if [ $# -ne 1 ]; then
  usage >&2
  die "$E_USAGE" "expected exactly one argument, the output directory; got $#."
fi

dest=$1

# --- the credential ---------------------------------------------------------

if [ -z "${HEARTH_PROD_DB_URL:-}" ]; then
  die "$E_NO_URL" \
    'HEARTH_PROD_DB_URL is not set, so there is nothing to connect to.' \
    'The URI, direct connection rather than the pooler:' \
    '' \
    '    postgresql://postgres:<pw>@db.<ref>.supabase.co:5432/postgres' \
    '' \
    '`supabase projects list` gives the host, so the password is the only' \
    'part to look up; the dashboard resets it under Database ->' \
    'Configuration. Store it once, then export it from there:' \
    '' \
    '    security add-generic-password -U -a "$USER" -s hearth-prod-db-url -w' \
    '    export HEARTH_PROD_DB_URL="$(security find-generic-password \' \
    '      -a "$USER" -s hearth-prod-db-url -w)"' \
    '' \
    'The first prompts for the value rather than taking it as an argument,' \
    'so the password reaches neither ~/.zsh_history nor the process table.' \
    'Typing the URI inline is the mistake that looks careful. It also does' \
    'not go in config/, in this repo, or in a commit — CLAUDE.md, secrets' \
    'hygiene. There is deliberately no default: a backup script with a' \
    'fallback target eventually dumps the wrong one.'
fi

case "$HEARTH_PROD_DB_URL" in
  postgresql://*|postgres://*) ;;
  *)
    die "$E_BAD_URL" \
      'HEARTH_PROD_DB_URL does not look like a connection URI.' \
      'It has to begin postgresql:// or postgres://. The value is not' \
      'printed here because it is a password.' \
      'A common cause: the dashboard copy button gave you the psql command' \
      'line rather than the URI, so the string starts "psql".'
    ;;
esac

# --- where it lands ---------------------------------------------------------

if [ ! -d "$dest" ]; then
  die "$E_NO_DEST" \
    "output directory does not exist: $dest" \
    'Create it first. This script will not create it: a typo in the path' \
    'would otherwise produce a directory nobody ever looks in, holding the' \
    'only copy of the data.'
fi

if [ ! -w "$dest" ]; then
  die "$E_NO_DEST" "output directory is not writable: $dest"
fi

# --- the tools --------------------------------------------------------------

pg_dump_bin=${HEARTH_PG_DUMP:-pg_dump}

if ! command -v "$pg_dump_bin" >/dev/null 2>&1; then
  die "$E_NO_TOOL" \
    "pg_dump not found (looked for: $pg_dump_bin)." \
    'On macOS: brew install libpq. It is keg-only, so either add' \
    '/opt/homebrew/opt/libpq/bin to PATH or point HEARTH_PG_DUMP at the' \
    'pg_dump inside it.'
fi

# pg_restore is used below to read the archive back. It ships alongside
# pg_dump, so look for it next to the one we actually resolved.
pg_dump_path=$(command -v "$pg_dump_bin")
pg_restore_bin="$(dirname "$pg_dump_path")/pg_restore"
if [ ! -x "$pg_restore_bin" ]; then
  if command -v pg_restore >/dev/null 2>&1; then
    pg_restore_bin=$(command -v pg_restore)
  else
    die "$E_NO_TOOL" \
      'pg_restore not found next to pg_dump or on PATH.' \
      'It is needed to read the archive back before the dump is accepted,' \
      'and it is the tool a restore uses, so its absence is worth stopping' \
      'for rather than skipping the check.'
  fi
fi

version_line=$("$pg_dump_path" --version 2>/dev/null || true)
# "pg_dump (PostgreSQL) 17.2" -> 17; "18beta1" -> 18. bash 3.2, so sed.
client_major=$(printf '%s\n' "$version_line" | awk '{print $3}' |
  sed 's/[^0-9].*$//')

if [ -z "$client_major" ]; then
  die "$E_NO_TOOL" \
    "could not read a version from $pg_dump_path." \
    "It printed: ${version_line:-<nothing>}"
fi

if [ "$client_major" -lt "$SERVER_MAJOR" ]; then
  die "$E_NO_TOOL" \
    "pg_dump is major version $client_major; prod is Postgres $SERVER_MAJOR." \
    'An older pg_dump refuses a newer server, and the error it gives is' \
    'about catalog versions rather than about this. Install libpq 17 or' \
    'later and point HEARTH_PG_DUMP at it.'
fi

# --- the dump ---------------------------------------------------------------

stamp=$(date -u +%Y%m%dT%H%M%SZ)
base="$dest/hearth-prod-$stamp"
dump_file="$base.dump"
auth_file="$base-auth.sql"
sums_file="$base.sha256"

for existing in "$dump_file" "$auth_file" "$sums_file"; do
  if [ -e "$existing" ]; then
    die "$E_DUMP" \
      "refusing to overwrite an existing backup: $existing" \
      'Two runs inside the same second. Wait one and try again.'
  fi
done

cleanup() {
  rm -f "$dump_file.partial" "$auth_file.partial" "$sums_file.partial"
}
trap cleanup EXIT

schema_args=''
for schema in $DUMP_SCHEMAS; do
  schema_args="$schema_args --schema=$schema"
done

printf 'backup_prod: dumping %s -> %s\n' "$DUMP_SCHEMAS" "$dump_file"

# Custom format: it is compressed, and pg_restore can pick objects out of it
# one at a time, which is what a partial restore needs.
#
# No --no-owner and no --no-privileges, both on purpose. The grants to the
# `anon` and `authenticated` roles are what let the app read anything at all;
# dropping them produces a restored database that looks complete and answers
# every query with a permission error. Ownership is a decision for restore
# time, where pg_restore --no-owner can still make it.
# shellcheck disable=SC2086 # schema_args is a built list of flags, not a path
if ! "$pg_dump_path" \
  --format=custom \
  --compress=9 \
  $schema_args \
  --file="$dump_file.partial" \
  --dbname="$HEARTH_PROD_DB_URL"; then
  die "$E_DUMP" \
    'pg_dump failed; no backup was written.' \
    'Nothing has been left behind in the output directory.'
fi

printf 'backup_prod: dumping auth.users and auth.identities\n'

# The accounts, separately and as plain SQL.
#
# Everything household-scoped references auth.users, so a dump of public
# alone restores into a fresh project as a pile of foreign-key violations.
# Two tables rather than the whole auth schema: the rest of it is sessions,
# refresh tokens and Supabase's own migration bookkeeping, which a restore
# should not be putting back.
#
# This file contains password hashes. It is as sensitive as the dump itself —
# see §Backups on where these are allowed to live.
if ! "$pg_dump_path" \
  --data-only \
  --table=auth.users \
  --table=auth.identities \
  --file="$auth_file.partial" \
  --dbname="$HEARTH_PROD_DB_URL"; then
  die "$E_DUMP" \
    'pg_dump could not read auth.users / auth.identities.' \
    'The role in HEARTH_PROD_DB_URL needs to be `postgres` — a pooler or' \
    'application role cannot see the auth schema. Nothing has been left' \
    'behind in the output directory.'
fi

# --- read it back -----------------------------------------------------------

# A dump that cannot be listed cannot be restored, and this is the cheapest
# moment to find that out. `pg_restore --list` parses the whole archive
# header; grepping for TABLE DATA is the part that distinguishes a valid
# archive of nothing from a valid archive of the household's logs.
if ! toc=$("$pg_restore_bin" --list "$dump_file.partial" 2>&1); then
  die "$E_DUMP" \
    'the dump was written but pg_restore could not read it back.' \
    'It has been deleted rather than left looking like a backup.'
fi

data_entries=$(printf '%s\n' "$toc" | grep -c 'TABLE DATA' || true)
if [ "$data_entries" -eq 0 ]; then
  die "$E_DUMP" \
    'the dump is a valid archive containing no table data at all.' \
    'That is what an empty database, or the wrong one, looks like. It has' \
    'been deleted rather than left looking like a backup.'
fi

if [ ! -s "$auth_file.partial" ]; then
  die "$E_DUMP" \
    'the auth dump is empty.' \
    'Without auth.users a restore into a fresh project cannot satisfy a' \
    'single foreign key. Nothing has been kept.'
fi

# --- checksums, then the real names -----------------------------------------

(
  cd "$dest"
  shasum -a 256 \
    "$(basename "$dump_file.partial")" \
    "$(basename "$auth_file.partial")"
) | sed 's/\.partial$//' >"$sums_file.partial"

mv "$dump_file.partial" "$dump_file"
mv "$auth_file.partial" "$auth_file"
mv "$sums_file.partial" "$sums_file"

trap - EXIT

dump_size=$(wc -c <"$dump_file" | tr -d ' ')

printf '\nbackup_prod: done.\n'
printf '  %s  (%s bytes, %s table-data entries)\n' \
  "$dump_file" "$dump_size" "$data_entries"
printf '  %s\n' "$auth_file"
printf '  %s\n' "$sums_file"
printf '\n'
printf 'This is a copy, not a backup, until it is somewhere that is not this\n'
printf 'Mac and not that Supabase project. See docs/DISTRIBUTION.md, Backups.\n'
