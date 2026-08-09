#!/usr/bin/env bash
set -euo pipefail

# Named volumes may initially be owned by root. Fix ownership once, then run
# the actual PostgreSQL processes as the postgres OS user.
if [ "$(id -u)" = "0" ]; then
  mkdir -p "$PGDATA"
  chown -R postgres:postgres "$PGDATA"
  exec gosu postgres bash "$0" "$@"
fi

export PGPASSWORD="${REPLICATION_PASSWORD}"

mkdir -p "$PGDATA"
chmod 700 "$PGDATA"

if [ ! -s "$PGDATA/PG_VERSION" ]; then
  echo "[replica] PGDATA is empty. Creating standby from primary..."
  rm -rf "${PGDATA:?}"/*

  until pg_isready -h "$PRIMARY_HOST" -p "$PRIMARY_PORT" -U "$REPLICATION_USER"; do
    echo "[replica] Waiting for primary..."
    sleep 2
  done

  pg_basebackup \
    -h "$PRIMARY_HOST" \
    -p "$PRIMARY_PORT" \
    -U "$REPLICATION_USER" \
    -D "$PGDATA" \
    -Fp \
    -Xs \
    -P \
    -R \
    -S replica_slot

  echo "[replica] Base backup completed."
fi

exec postgres -c hot_standby=on