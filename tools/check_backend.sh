#!/usr/bin/env bash
# ٹیسٹ ڈیٹا صرف عارضی مقامی ڈیٹابیس میں بنایا جاتا ہے۔
set -euo pipefail
cd "$(dirname "$0")/../backend"
export POSTGRES_HOST=127.0.0.1 POSTGRES_PORT=55432 POSTGRES_DB=postgres POSTGRES_USER=postgres
POSTGRES_PASSWORD=$(openssl rand -hex 24)
export POSTGRES_PASSWORD
cid=$(docker run --rm -d -e POSTGRES_PASSWORD -p 127.0.0.1:55432:5432 postgres:16)
trap 'docker stop "$cid" >/dev/null' EXIT
for attempt in {1..60}; do
    if docker exec "$cid" pg_isready -h 127.0.0.1 -U postgres >/dev/null; then break; fi
    sleep 1
done
docker exec "$cid" pg_isready -h 127.0.0.1 -U postgres
cat migrations/0{0,1,2}*.sql migrations/03[01]*.sql | docker exec -i "$cid" psql -q -U postgres -v ON_ERROR_STOP=1
"${PYTHON:-python3}" -B -m unittest discover -v -s tests -p check_mobile.py
docker exec "$cid" createdb -U postgres admin_test
AMAN_TEST_ADMIN_DB=isolated "${PYTHON:-python3}" -B -m unittest discover -v -s tests -p test_admin_login.py
