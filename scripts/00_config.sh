#!/bin/bash
# ============================================================================
# CONFIGURACION GLOBAL - Informe 2 Batch Taxis NY
# Equipo Big Data DUOC AVY1101-02D
# ============================================================================
# El PROJECT_ID se toma automaticamente del lab Qwiklabs activo.

export PROJECT_ID="$(gcloud config get-value project 2>/dev/null)"
export REGION="us-central1"
export LOCATION="US"

# Bucket DataLake (Cloud Storage)
export BUCKET="${PROJECT_ID}-taxi-datalake"

# Zonas del DataLake
export RAW_PREFIX="raw/yellow_taxi/2024"
export CLEAN_PREFIX="clean/yellow_taxi/2024"
export ZONES_PREFIX="raw/zones"

# Dataset BigQuery
export BQ_DATASET="taxi_ny"
export BQ_TABLE_RAW="yellow_trips_raw"
export BQ_TABLE_CLEAN="yellow_trips_clean"
export BQ_TABLE_ZONES="taxi_zones"

# Meses de alcance
export MESES=("2024-07" "2024-08" "2024-09")

# URLs de fuente oficial TLC NYC
export BASE_URL="https://d37ci6vzurychx.cloudfront.net/trip-data"
export ZONES_URL="https://d37ci6vzurychx.cloudfront.net/misc/taxi_zone_lookup.csv"

echo "[OK] Configuracion cargada"
echo "    PROJECT_ID = $PROJECT_ID"
echo "    BUCKET     = gs://$BUCKET"
echo "    DATASET    = $BQ_DATASET"
echo "    MESES      = ${MESES[*]}"
