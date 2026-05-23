#!/bin/bash
# ============================================================================
# PASO 3 - Cargar archivos parquet desde Cloud Storage a BigQuery (capa RAW)
# Estrategia: ELT - cargar tal cual viene de la fuente y luego transformar en BQ.
# ============================================================================
set -euo pipefail
source "$(dirname "$0")/00_config.sh"

LOG_FILE="/tmp/carga_bq_$(date +%Y%m%d_%H%M%S).log"
exec > >(tee -a "$LOG_FILE") 2>&1

JOB_ID="carga-raw-$(date +%s)"
FECHA_INI=$(date -u +"%Y-%m-%dT%H:%M:%SZ")

echo "==> [$(date)] Iniciando carga RAW a BigQuery"

# ---- 1. Cargar parquet de los 3 meses a una tabla unificada ----
# bq load auto-detecta el esquema desde parquet.
# WRITE_TRUNCATE para idempotencia: si se reejecuta, sobrescribe.
# Particionado por dia de pickup, clustered por PULocationID para optimizar queries.

echo "[INFO] Cargando archivos parquet a tabla RAW (particionada)"

bq load \
  --location="$LOCATION" \
  --source_format=PARQUET \
  --replace \
  --time_partitioning_field=tpep_pickup_datetime \
  --time_partitioning_type=DAY \
  --clustering_fields=PULocationID,DOLocationID \
  "$PROJECT_ID:$BQ_DATASET.$BQ_TABLE_RAW" \
  "gs://$BUCKET/$RAW_PREFIX/yellow_tripdata_2024-0*.parquet"

# ---- 2. Cargar tabla de zonas (dimension) ----
echo "[INFO] Cargando lookup de zonas"
bq load \
  --location="$LOCATION" \
  --source_format=CSV \
  --skip_leading_rows=1 \
  --replace \
  --autodetect \
  "$PROJECT_ID:$BQ_DATASET.$BQ_TABLE_ZONES" \
  "gs://$BUCKET/$ZONES_PREFIX/taxi_zone_lookup.csv"

# ---- 3. Validar conteos ----
echo "[INFO] Validando conteos"
TOTAL_RAW=$(bq query --use_legacy_sql=false --format=csv \
  "SELECT COUNT(*) FROM \`$PROJECT_ID.$BQ_DATASET.$BQ_TABLE_RAW\`" | tail -1)
TOTAL_ZONAS=$(bq query --use_legacy_sql=false --format=csv \
  "SELECT COUNT(*) FROM \`$PROJECT_ID.$BQ_DATASET.$BQ_TABLE_ZONES\`" | tail -1)

echo "    Total viajes RAW: $TOTAL_RAW"
echo "    Total zonas:      $TOTAL_ZONAS"

# ---- 4. Registrar en proceso_log ----
bq query --use_legacy_sql=false <<EOF
INSERT INTO \`$PROJECT_ID.$BQ_DATASET.proceso_log\`
  (job_id, proceso, estado, archivo, filas_procesadas, mensaje, fecha_inicio, fecha_fin)
VALUES
  ('$JOB_ID', 'carga_raw_bq', 'OK',
   'yellow_tripdata_2024-0[789].parquet',
   $TOTAL_RAW, 'Carga RAW completada',
   TIMESTAMP('$FECHA_INI'), CURRENT_TIMESTAMP());
EOF

echo "[OK] Carga RAW finalizada. Log: $LOG_FILE"
