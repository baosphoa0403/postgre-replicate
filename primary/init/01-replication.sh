#!/bin/bash
set -euo pipefail

echo "=========================================="
echo "[primary-init] Starting replication setup"
echo "[primary-init] User: ${REPLICATION_USER}"
echo "=========================================="

psql -v ON_ERROR_STOP=1 \
  --username "$POSTGRES_USER" \
  --dbname "$POSTGRES_DB" <<EOSQL

DO \$\$
BEGIN
    IF NOT EXISTS (
        SELECT 1
        FROM pg_roles
        WHERE rolname = '${REPLICATION_USER}'
    ) THEN
        CREATE ROLE ${REPLICATION_USER}
            WITH REPLICATION
            LOGIN
            PASSWORD '${REPLICATION_PASSWORD}';
    END IF;
END
\$\$;

SELECT pg_create_physical_replication_slot('replica_slot')
WHERE NOT EXISTS (
    SELECT 1
    FROM pg_replication_slots
    WHERE slot_name = 'replica_slot'
);

EOSQL

echo "[primary-init] Replication setup completed."