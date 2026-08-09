# Postgres Index Lab

Lab môi trường PostgreSQL 16 để học index và streaming replication (primary → replica).

## Cấu trúc project

```
postgres-index-lab/
├── docker-compose.yml      # Single Postgres (lab index đơn giản)
├── docker-compose-v2.yml   # Primary + Replica (streaming replication)
├── primary/
│   ├── init/01-replication.sh   # Tạo role replicator + slot
│   └── pg_hba.conf              # Cho phép replication từ replica
├── replica/
│   └── entrypoint.sh            # pg_basebackup rồi chạy standby
└── sql/                         # Script SQL gắn vào single instance
```

| File | Mục đích |
|------|----------|
| `docker-compose.yml` | 1 Postgres (`index_lab`) trên port `5432` |
| `docker-compose-v2.yml` | Primary `:5432` + Replica `:5433` |

## Yêu cầu

- Docker + Docker Compose
- Port `5432` / `5433` trống

## Cách 1 — Single Postgres (index lab)

```bash
docker compose up -d
```

| Thông tin | Giá trị |
|-----------|---------|
| Host | `localhost:5432` |
| User / Password | `postgres` / `postgres` |
| Database | `index_lab` |

```bash
# Kết nối
psql -h localhost -U postgres -d index_lab

# Gắn script vào container (thư mục ./sql)
docker exec -it postgres-index-lab psql -U postgres -d index_lab -f /scripts/your_script.sql

# Dừng / xóa volume
docker compose down
docker compose down -v
```

## Cách 2 — Primary + Replica

### Khởi động

```bash
docker compose -f docker-compose-v2.yml up -d
docker compose -f docker-compose-v2.yml ps
docker compose -f docker-compose-v2.yml logs -f
```

### Kết nối

| Node | Port | Ghi chú |
|------|------|---------|
| Primary | `localhost:5432` | Read / Write |
| Replica | `localhost:5433` | Read-only (hot standby) |

| Thông tin | Giá trị |
|-----------|---------|
| User / Password | `postgres` / `postgres` |
| Database | `app_db` |
| Replication user | `replicator` / `replicator_password` |

```bash
# Primary
psql -h localhost -p 5432 -U postgres -d app_db

# Replica
psql -h localhost -p 5433 -U postgres -d app_db
```

### Kiểm tra replication

Trên **primary**:

```sql
SELECT client_addr, state, sync_state, replay_lsn
FROM pg_stat_replication;

SELECT slot_name, active, restart_lsn
FROM pg_replication_slots;
```

Trên **replica**:

```sql
SELECT pg_is_in_recovery();  -- phải trả về true

SELECT status, received_lsn, latest_end_lsn
FROM pg_stat_wal_receiver;
```

Thử sync dữ liệu:

```bash
# Ghi trên primary
docker exec -it postgres-primary psql -U postgres -d app_db \
  -c "CREATE TABLE IF NOT EXISTS demo(id serial primary key, note text); INSERT INTO demo(note) VALUES ('hello replica');"

# Đọc trên replica
docker exec -it postgres-replica psql -U postgres -d app_db \
  -c "SELECT * FROM demo;"
```

### Dừng / reset sạch

```bash
docker compose -f docker-compose-v2.yml down

# Xóa volume (init lại primary + basebackup replica từ đầu)
docker compose -f docker-compose-v2.yml down -v
```

## Luồng replication (v2)

1. **Primary** khởi động với `wal_level=replica`, tạo role `replicator` và slot `replica_slot` (script `primary/init/01-replication.sh`, chỉ chạy lần đầu khi data dir trống).
2. **Replica** đợi primary healthy → `pg_basebackup` với `-R -S replica_slot` → tạo `standby.signal` + `primary_conninfo`.
3. Replica chạy ở chế độ hot standby (`hot_standby=on`), stream WAL từ primary.

```
Client ──► Primary :5432  ──WAL / slot──►  Replica :5433
              (R/W)                          (R/O)
```

## Lưu ý

- Credential hardcode chỉ dùng cho lab local — **không** dùng production.
- Init script primary chỉ chạy khi volume trống. Đổi role/slot sau khi đã khởi tạo → cần `down -v` rồi `up` lại.
- Thư mục data local (`primary/primary_data`, `replica/replica_data`) nếu có thì **không commit** (đã có trong `.gitignore`). Compose v2 dùng named volume Docker, không bind mount các thư mục này.
- `sql/` dùng với `docker-compose.yml` (mount `/scripts`). Compose v2 chưa mount thư mục này.

## Troubleshooting

| Triệu chứng | Cách xử lý |
|-------------|------------|
| Replica không lên / loop "Waiting for primary" | `docker compose -f docker-compose-v2.yml logs postgres-primary` — kiểm tra healthcheck |
| `pg_basebackup` auth failed | Kiểm tra `REPLICATION_*` trùng giữa compose, `pg_hba.conf`, và init script |
| Slot đã tồn tại / conflict | `down -v` rồi tạo lại; hoặc trên primary: `SELECT pg_drop_replication_slot('replica_slot');` |
| Replica từ chối ghi | Đúng hành vi — standby chỉ đọc. Ghi trên primary |
| Port đã dùng | Đổi mapping trong compose hoặc dừng service đang chiếm `5432`/`5433` |
# postgre-replicate
