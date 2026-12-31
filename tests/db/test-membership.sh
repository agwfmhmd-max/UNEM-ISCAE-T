#!/usr/bin/env bash
# Local enrollment regression suite, independent of legacy push and community fixtures.
set -euo pipefail
cd "$(dirname "$0")/../.."
BASE="${PGURL:-postgres:///postgres}"
if [[ ! "$BASE" =~ ^postgres(ql)?://([^@/?]+@)?(localhost|127\.0\.0\.1)?(:[0-9]+)?/[A-Za-z0-9_]+$ ]]; then
  echo 'Use a local PostgreSQL instance.' >&2
  exit 2
fi
DB="unem_membership_$$"
psql "$BASE" -qc "create database $DB"
trap 'psql "$BASE" -qc "drop database if exists $DB" >/dev/null 2>&1 || true' EXIT
SCR="${BASE%/*}/$DB"
sqlfile() { psql "$SCR" -q -v ON_ERROR_STOP=1 -f "$1" >/dev/null; }
sqlfile tests/db/supabase_stub.sql
migration=supabase/migrations/20261230120000_membership_opt_in.sql
while IFS= read -r file; do
  sqlfile "$file"
  if [[ "$file" == "$migration" ]]; then break; fi
done < db/MANIFEST.txt
for pass in 1 2; do
  sqlfile supabase/migrations/20261230223000_student_login_statistics.sql
  sqlfile supabase/migrations/20261231001000_student_study_levels.sql
  sqlfile supabase/migrations/20261231100000_room_moderator_scopes.sql
  sqlfile supabase/migrations/20261231113000_portal_controls.sql
done
sqlfile tests/db/student-login-statistics.sql
sqlfile tests/db/study-levels.sql
sqlfile tests/db/room-scopes.sql
sqlfile tests/db/portal-controls.sql
echo 'PASS: sign-in statistics, permissions, dual enrollment and room access'
sqlfile tests/db/membership-opt-in.sql
sqlfile tests/db/membership-requests.sql
sqlfile "$migration"
psql "$SCR" -tA -v ON_ERROR_STOP=1 -c "select public.membership_visibility()->>'visible'" | grep -qx true
echo 'PASS: membership permissions, approval, schedule, direct access and repeat migration'
