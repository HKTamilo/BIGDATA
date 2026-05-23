#!/usr/bin/env python3
"""
PASO 2 - Ingesta de datos desde fuente oficial TLC NYC al DataLake (Cloud Storage)

Descarga los archivos parquet de Yellow Taxi (julio, agosto, septiembre 2024)
y los sube al bucket. Incluye:
- Control de errores (try/except, reintentos)
- Control de duplicidad (verifica si el archivo ya existe en GCS antes de subir)
- Registro de actividad (insert en tabla proceso_log de BigQuery)
- Validacion (verifica tamano de descarga y conteo de filas con pyarrow)

Uso:
    python3 02_ingesta.py
"""
import os
import sys
import time
import uuid
import hashlib
import logging
import subprocess
from datetime import datetime, timezone
from pathlib import Path
from urllib.request import urlopen, Request
from urllib.error import URLError, HTTPError

try:
    import pyarrow.parquet as pq
    from google.cloud import storage, bigquery
except ImportError:
    print("[ERROR] Instalar dependencias:  python3 -m pip install --user pyarrow google-cloud-storage google-cloud-bigquery")
    sys.exit(1)

# ---------- Configuracion (leida del entorno; export antes de correr) ----------
PROJECT_ID = os.environ.get("PROJECT_ID") or subprocess.getoutput("gcloud config get-value project").strip()
BUCKET = os.environ.get("BUCKET", f"{PROJECT_ID}-taxi-datalake")
RAW_PREFIX = os.environ.get("RAW_PREFIX", "raw/yellow_taxi/2024")
ZONES_PREFIX = os.environ.get("ZONES_PREFIX", "raw/zones")
BQ_DATASET = os.environ.get("BQ_DATASET", "taxi_ny")
BASE_URL = "https://d37ci6vzurychx.cloudfront.net/trip-data"
ZONES_URL = "https://d37ci6vzurychx.cloudfront.net/misc/taxi_zone_lookup.csv"
MESES = ["2024-07", "2024-08", "2024-09"]
TMP_DIR = Path("/tmp/taxi_ingesta")
TMP_DIR.mkdir(parents=True, exist_ok=True)

# ---------- Logging ----------
LOG_FILE = TMP_DIR / f"ingesta_{datetime.now():%Y%m%d_%H%M%S}.log"
logging.basicConfig(
    level=logging.INFO,
    format="%(asctime)s [%(levelname)s] %(message)s",
    handlers=[logging.FileHandler(LOG_FILE), logging.StreamHandler()],
)
log = logging.getLogger("ingesta")

storage_client = storage.Client(project=PROJECT_ID)
bq_client = bigquery.Client(project=PROJECT_ID)
bucket_obj = storage_client.bucket(BUCKET)


def registrar_log(job_id, proceso, estado, archivo=None, filas=None, mensaje=None, fecha_inicio=None):
    """Registro de actividad en BigQuery (auditoria)."""
    try:
        ahora = datetime.now(timezone.utc)
        row = {
            "job_id": job_id,
            "proceso": proceso,
            "estado": estado,
            "archivo": archivo,
            "filas_procesadas": filas,
            "mensaje": (mensaje or "")[:1000],
            "fecha_inicio": (fecha_inicio or ahora).isoformat(),
            "fecha_fin": ahora.isoformat(),
        }
        table_ref = f"{PROJECT_ID}.{BQ_DATASET}.proceso_log"
        errors = bq_client.insert_rows_json(table_ref, [row])
        if errors:
            log.warning(f"No se pudo registrar log: {errors}")
    except Exception as e:
        log.warning(f"Fallo registro de log: {e}")


def descargar_archivo(url, destino, reintentos=3):
    """Descarga con reintentos exponenciales."""
    for intento in range(1, reintentos + 1):
        try:
            log.info(f"Descargando {url} (intento {intento}/{reintentos})")
            req = Request(url, headers={"User-Agent": "DUOC-BigData/1.0"})
            with urlopen(req, timeout=120) as resp, open(destino, "wb") as f:
                while chunk := resp.read(1024 * 1024):
                    f.write(chunk)
            size_mb = destino.stat().st_size / (1024 * 1024)
            log.info(f"   -> {size_mb:.1f} MB en {destino}")
            return True
        except (URLError, HTTPError, TimeoutError) as e:
            log.warning(f"   Fallo intento {intento}: {e}")
            if intento < reintentos:
                espera = 2 ** intento
                log.info(f"   Esperando {espera}s antes del proximo intento")
                time.sleep(espera)
    return False


def archivo_ya_existe_en_gcs(gcs_path, sha256_local):
    """Control de duplicidad: compara hash con metadato del blob si existe."""
    blob = bucket_obj.blob(gcs_path)
    if not blob.exists():
        return False
    blob.reload()
    hash_remoto = (blob.metadata or {}).get("sha256")
    if hash_remoto and hash_remoto == sha256_local:
        log.info(f"   [SKIP] {gcs_path} ya existe con mismo hash")
        return True
    log.info(f"   [REEMPLAZO] {gcs_path} existe pero con hash distinto; se sobreescribe")
    return False


def calcular_sha256(path):
    h = hashlib.sha256()
    with open(path, "rb") as f:
        while chunk := f.read(1024 * 1024):
            h.update(chunk)
    return h.hexdigest()


def validar_parquet(path):
    """Validacion basica del archivo descargado."""
    try:
        pf = pq.ParquetFile(path)
        n_filas = pf.metadata.num_rows
        n_cols = pf.metadata.num_columns
        log.info(f"   Validacion OK: {n_filas:,} filas, {n_cols} columnas")
        return n_filas
    except Exception as e:
        log.error(f"   Validacion fallida: {e}")
        return None


def subir_a_gcs(path_local, gcs_path, sha256):
    blob = bucket_obj.blob(gcs_path)
    blob.metadata = {"sha256": sha256, "subido_en": datetime.now(timezone.utc).isoformat()}
    blob.upload_from_filename(str(path_local))
    log.info(f"   Subido a gs://{BUCKET}/{gcs_path}")


def procesar_mes(mes):
    """Pipeline completo para un mes: descarga -> valida -> hash -> sube."""
    job_id = str(uuid.uuid4())
    inicio = datetime.now(timezone.utc)
    archivo = f"yellow_tripdata_{mes}.parquet"
    url = f"{BASE_URL}/{archivo}"
    local = TMP_DIR / archivo
    gcs_path = f"{RAW_PREFIX}/{archivo}"

    log.info(f"=== Procesando {mes} ===")
    try:
        if not descargar_archivo(url, local):
            raise RuntimeError("Descarga fallida tras reintentos")

        filas = validar_parquet(local)
        if filas is None:
            raise RuntimeError("Archivo parquet invalido")

        sha = calcular_sha256(local)
        if archivo_ya_existe_en_gcs(gcs_path, sha):
            registrar_log(job_id, "ingesta", "SKIP_DUPLICADO", archivo, filas, "Ya existe en GCS", inicio)
            return True

        subir_a_gcs(local, gcs_path, sha)
        registrar_log(job_id, "ingesta", "OK", archivo, filas, None, inicio)
        return True

    except Exception as e:
        log.exception(f"Error procesando {mes}")
        registrar_log(job_id, "ingesta", "ERROR", archivo, None, str(e), inicio)
        return False
    finally:
        if local.exists():
            local.unlink()  # libera espacio en /tmp


def procesar_zonas():
    """Descarga el lookup de zonas (necesario para mapear LocationID a barrios)."""
    job_id = str(uuid.uuid4())
    inicio = datetime.now(timezone.utc)
    local = TMP_DIR / "taxi_zone_lookup.csv"
    gcs_path = f"{ZONES_PREFIX}/taxi_zone_lookup.csv"
    try:
        if not descargar_archivo(ZONES_URL, local):
            raise RuntimeError("Descarga zonas fallida")
        sha = calcular_sha256(local)
        if not archivo_ya_existe_en_gcs(gcs_path, sha):
            subir_a_gcs(local, gcs_path, sha)
        registrar_log(job_id, "ingesta_zonas", "OK", "taxi_zone_lookup.csv", None, None, inicio)
    except Exception as e:
        log.exception("Error procesando zonas")
        registrar_log(job_id, "ingesta_zonas", "ERROR", "taxi_zone_lookup.csv", None, str(e), inicio)


def main():
    log.info(f"Project: {PROJECT_ID} | Bucket: gs://{BUCKET} | Log: {LOG_FILE}")
    exitos, fallos = 0, 0
    for mes in MESES:
        if procesar_mes(mes):
            exitos += 1
        else:
            fallos += 1
    procesar_zonas()
    log.info(f"=== RESUMEN: {exitos} exitos, {fallos} fallos ===")
    sys.exit(0 if fallos == 0 else 1)


if __name__ == "__main__":
    main()
