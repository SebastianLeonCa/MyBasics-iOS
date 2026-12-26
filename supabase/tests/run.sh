#!/bin/bash
# Prueba la migración v1.0 -> actual en un Postgres temporal (necesita Docker). No toca Supabase.
set -euo pipefail
cd "$(dirname "$0")/../.."
name="mybasics-test-$$"
docker run -d --rm --name "$name" -e POSTGRES_PASSWORD=test postgres:16-alpine >/dev/null
trap 'docker stop "$name" >/dev/null' EXIT
until docker exec "$name" pg_isready -h 127.0.0.1 -U postgres >/dev/null 2>&1; do sleep 0.5; done
sql() { docker exec -i "$name" psql -h 127.0.0.1 -U postgres -v ON_ERROR_STOP=1 -q; }
sql < supabase/tests/setup.sql
git show fb2d722:supabase/schema.sql | sql >/dev/null     # esquema de la v1.0
sql < supabase/tests/seed_v1.sql
sql < supabase/schema.sql >/dev/null
sql < supabase/schema.sql >/dev/null                      # idempotente
sql < supabase/tests/subscriptions_test.sql 2>&1 | grep -E 'ok:|FALLA|ERROR'
