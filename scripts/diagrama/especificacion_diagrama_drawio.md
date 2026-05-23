# Especificación del Diagrama de Arquitectura BATCH — draw.io

Diagrama solicitado por el estándar (sección **4.2.1 ARQUITECTURA PROCESO DE CARGA DE DATOS BATCH**). Debe asociar cada servicio GCP a la etapa del ciclo de vida del dato.

## Cómo armarlo en draw.io
1. Abrir https://app.diagrams.net/
2. Menú **File → Open Library** → buscar "Google Cloud Platform" o usar la categoría **GCP** del panel izquierdo (iconos oficiales).
3. Estructurar el diagrama de izquierda a derecha con **5 columnas-etapa** (ciclo de vida).
4. Cada caja-servicio debe tener: ícono GCP + nombre del servicio + descripción corta.

## Layout sugerido (5 columnas = 5 etapas del ciclo de vida)

```
┌─────────────────┬─────────────────┬─────────────────┬─────────────────┬─────────────────┐
│ CREACIÓN /      │ ALMACENAMIENTO  │ TRANSFORMACIÓN  │ USO /           │ RETENCIÓN /     │
│ OBTENCIÓN       │ (Data Lake)     │                 │ EXPLOTACIÓN     │ ELIMINACIÓN     │
├─────────────────┼─────────────────┼─────────────────┼─────────────────┼─────────────────┤
│ Fuente externa: │ Cloud Storage   │ BigQuery (SQL   │ BigQuery        │ Cloud Storage   │
│ TLC NYC site    │ bucket          │ ELT) capa CLEAN │ (analítica)     │ Object Lifecycle│
│ (Yellow Taxi    │ ┌─────────────┐ │ ┌─────────────┐ │ ┌─────────────┐ │ Management      │
│  Parquet        │ │ raw/        │ │ │ yellow_     │ │ │ yellow_     │ │ (delete/archive │
│  Q3 2024)       │ │ yellow_taxi │ │ │ trips_raw   │ │ │ trips_clean │ │ tras N días)    │
│                 │ │ /2024/      │ │ │ (tabla)     │ │ │             │ │                 │
│                 │ │             │ │ │             │ │ │ Vista de    │ │                 │
│                 │ │ + raw/zones/│ │ │ taxi_zones  │ │ │ calidad     │ │                 │
│                 │ └─────────────┘ │ └─────────────┘ │ └─────────────┘ │                 │
│                 │                 │                 │                 │                 │
│                 │                 │                 │ Looker Studio   │                 │
│                 │                 │                 │ (4 dashboards)  │                 │
└─────────────────┴─────────────────┴─────────────────┴─────────────────┴─────────────────┘
```

## Flujo (flechas)

1. **TLC NYC site** → `Cloud Storage raw/` (descarga vía script Python `02_ingesta.py`)
2. **Cloud Storage raw/** → `BigQuery yellow_trips_raw` (carga `bq load` parquet — paso 03)
3. **BigQuery raw** → `BigQuery yellow_trips_clean` (transformación SQL ELT — paso 04)
4. **BigQuery clean** → `Looker Studio` (visualización)
5. **Cloud Storage** → política de lifecycle (mover a Nearline/Coldline tras 90 días, eliminar tras 365)

## Capa transversal (debajo del diagrama principal, abarcando todas las columnas)

Cajas horizontales que cruzan todas las etapas:

- **Cloud IAM** — gestión de identidades y permisos
- **Cloud Logging + Log Buckets + Logs Explorer** — auditoría y monitoreo
- **Data Catalog** — catálogo y descubrimiento de datasets
- **Cloud DLP** — clasificación de datos sensibles (PII potencial en lookups)
- **Cloud Monitoring** — métricas de jobs

## Capa de orquestación / automatización (arriba del diagrama principal)

- **Cloud Scheduler** (cron mensual) → dispara
- **Cloud Workflows** (orquestador ligero) → invoca
- **Cloud Run job** o **Cloud Build** → ejecuta `02_ingesta.py` y `03_cargar_bigquery.sh`

> **Justificación de no usar Composer:** se evaluó Cloud Composer pero se descartó por overhead (entorno Airflow tarda 20+ min en aprovisionarse y excede el tiempo del lab Qwiklabs GSP823). Workflows + Scheduler cumple el mismo rol para una carga mensual.

## Servicios GCP que NO se utilizan (justificar en sección 3.2.4.2)

| Servicio | Por qué no |
|---|---|
| Cloud Composer | Overhead alto para una carga mensual con 3 archivos; Workflows + Scheduler basta |
| Dataproc | No hay procesamiento Spark/Hadoop necesario; BigQuery SQL cubre el ELT |
| Dataflow | Volumen modesto (~10M filas/trim); `bq load` + SQL es más simple y barato |
| Pub/Sub | Es realtime, no aplica a este informe (va en Informe 3) |
| Dataproc Serverless | Mismo motivo que Dataproc |
| Bigtable | NoSQL clave-valor, no aplica a analítica histórica |
| Spanner / Cloud SQL | Son OLTP relacionales; el caso es OLAP analítico |

## Leyenda de colores sugerida
- **Azul**: servicios de almacenamiento (Cloud Storage, BigQuery)
- **Verde**: procesamiento (Workflows, scripts)
- **Amarillo**: visualización (Looker)
- **Gris**: capa transversal (IAM, Logging, DLP)

## Explicación que debe ir bajo el diagrama (sección 3.2.4.1)

> "El diagrama muestra el flujo BATCH del caso Yellow Taxi NY (Q3 2024). Los archivos parquet se descargan automáticamente desde el sitio público de TLC mediante un script Python que valida integridad (hash SHA-256) y los carga al DataLake en Cloud Storage. Desde ahí, BigQuery ingesta los datos en una tabla RAW particionada por día de pickup. Una transformación SQL declarativa (ELT) produce la tabla CLEAN enriquecida con el lookup de zonas. Looker Studio consume la capa CLEAN para los dashboards. Todo el flujo es orquestado por Cloud Workflows disparado mensualmente por Cloud Scheduler, con logs centralizados en Cloud Logging para auditoría y trazabilidad."
