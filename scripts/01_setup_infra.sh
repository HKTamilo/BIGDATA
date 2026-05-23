#!/bin/bash
# ============================================================================
# PASO 1 - Crear infraestructura base (bucket + dataset BigQuery)
# Idempotente: si ya existe, no falla, solo informa.
# ============================================================================
set -euo pipefail
source "$(dirname "$0")/00_config.sh"

LOG_FILE="/tmp/setup_infra_$(date +%Y%m%d_%H%M%S).log"
exec > >(tee -a "$LOG_FILE") 2>&1

echo "==> [$(date)] Iniciando setup de infraestructura"

# ---- 1. Crear bucket Cloud Storage ----
if gsutil ls -b "gs://$BUCKET" > /dev/null 2>&1; then
  echo "[INFO] Bucket gs://$BUCKET ya existe, se reutiliza"
else
  echo "[INFO] Creando bucket gs://$BUCKET en $LOCATION"
  gsutil mb -l "$LOCATION" -b on "gs://$BUCKET"
fi

# Habilitar versionado (control de duplicidad / recuperacion)
gsutil versioning set on "gs://$BUCKET"
echo "[OK] Versionado activado en bucket"

# ---- 2. Crear dataset BigQuery ----
if bq --location="$LOCATION" show "$PROJECT_ID:$BQ_DATASET" > /dev/null 2>&1; then
  echo "[INFO] Dataset $BQ_DATASET ya existe"
else
  echo "[INFO] Creando dataset $BQ_DATASET"
  bq --location="$LOCATION" mk \
    --dataset \
    --description "Dataset Informe 2 Batch Taxis NY - Yellow Q3 2024" \
    "$PROJECT_ID:$BQ_DATASET"
fi

# ---- 3. Crear tabla de log de ejecuciones (registro de actividad) ----
bq query --use_legacy_sql=false <<EOF
CREATE TABLE IF NOT EXISTS \`$PROJECT_ID.$BQ_DATASET.proceso_log\` (
  job_id STRING NOT NULL,
  proceso STRING NOT NULL,
  estado STRING NOT NULL,
  archivo STRING,
  filas_procesadas INT64,
  mensaje STRING,
  fecha_inicio TIMESTAMP NOT NULL,
  fecha_fin TIMESTAMP
);
EOF

echo "[OK] Infraestructura lista. Log: $LOG_FILE"
