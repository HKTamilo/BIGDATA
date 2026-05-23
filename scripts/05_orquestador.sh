#!/bin/bash
# ============================================================================
# ORQUESTADOR MAESTRO - Ejecuta el pipeline batch completo
# Ejecutar dentro de la sesion Qwiklabs GSP823.
# ============================================================================
# Uso:   bash 05_orquestador.sh
#
# Sequencia:
#   1) Setup infra (bucket + dataset)
#   2) Ingesta a Cloud Storage
#   3) Carga RAW a BigQuery
#   4) Transformacion ELT a tabla CLEAN
#   5) Validacion final
# ============================================================================
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "$0")" && pwd)"
source "$SCRIPT_DIR/00_config.sh"

PIPELINE_LOG="/tmp/pipeline_$(date +%Y%m%d_%H%M%S).log"
exec > >(tee -a "$PIPELINE_LOG") 2>&1

echo "############################################################"
echo "# PIPELINE BATCH TAXIS NY - Yellow Q3 2024"
echo "# Project: $PROJECT_ID"
echo "# Log:     $PIPELINE_LOG"
echo "# Inicio:  $(date)"
echo "############################################################"

trap 'echo "[FATAL] Pipeline detenido en linea $LINENO con error"; exit 1' ERR

# ---- 1. Infra ----
echo ""
echo ">>> [1/5] Setup de infraestructura"
bash "$SCRIPT_DIR/01_setup_infra.sh"

# ---- 2. Ingesta ----
echo ""
echo ">>> [2/5] Ingesta a Cloud Storage"
# Instalar deps Python si no existen (usar python3 -m pip para evitar choques de version)
python3 -m pip install --quiet --user pyarrow google-cloud-storage google-cloud-bigquery 2>&1 | tail -5 || true
python3 "$SCRIPT_DIR/02_ingesta.py"

# ---- 3. Carga RAW ----
echo ""
echo ">>> [3/5] Carga RAW a BigQuery"
bash "$SCRIPT_DIR/03_cargar_bigquery.sh"

# ---- 4. Transformacion ----
echo ""
echo ">>> [4/5] Transformacion ELT a tabla CLEAN"
bq query --use_legacy_sql=false --location="$LOCATION" \
  < "$SCRIPT_DIR/04_limpieza_transformacion.sql"

# ---- 5. Validacion final ----
echo ""
echo ">>> [5/5] Validacion final"
echo ""
echo "    Calidad de datos:"
bq query --use_legacy_sql=false --format=prettyjson \
  "SELECT * FROM \`$PROJECT_ID.$BQ_DATASET.v_calidad_datos\`"

echo ""
echo "    Conteo por mes (CLEAN):"
bq query --use_legacy_sql=false --format=pretty \
  "SELECT mes_pickup, COUNT(*) AS viajes
   FROM \`$PROJECT_ID.$BQ_DATASET.$BQ_TABLE_CLEAN\`
   GROUP BY mes_pickup ORDER BY mes_pickup"

echo ""
echo "    Ultimos registros del log de procesos:"
bq query --use_legacy_sql=false --format=pretty \
  "SELECT proceso, estado, archivo, filas_procesadas, fecha_fin
   FROM \`$PROJECT_ID.$BQ_DATASET.proceso_log\`
   ORDER BY fecha_fin DESC LIMIT 20"

echo ""
echo "############################################################"
echo "# PIPELINE COMPLETADO OK - $(date)"
echo "# Siguiente paso: ejecutar queries de sql/preguntas_negocio.sql"
echo "# Log completo: $PIPELINE_LOG"
echo "############################################################"
