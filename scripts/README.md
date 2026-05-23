# Pipeline BATCH Taxis NY — Guía de ejecución en Qwiklabs GSP823

Equipo Big Data DUOC AVY1101-02D · Informe 2 Sumativa 2
Alcance: **Yellow Taxi, Julio–Septiembre 2024**

---

## Contenido de la carpeta `scripts/`

| Archivo | Para qué sirve |
|---|---|
| `00_config.sh` | Variables de entorno (PROJECT_ID, BUCKET, dataset, meses, rutas GCS) |
| `01_setup_infra.sh` | Crea bucket Cloud Storage + dataset BigQuery + tabla `proceso_log` |
| `02_ingesta.py` | Descarga parquet de TLC y los sube a Cloud Storage (con dedup + hash + logging) |
| `03_cargar_bigquery.sh` | Carga parquet de GCS a tabla `yellow_trips_raw` particionada y clusterizada |
| `04_limpieza_transformacion.sql` | Crea `yellow_trips_clean`, marts, vistas + audit log del ELT |
| `05_orquestador.sh` | **Punto de entrada**: ejecuta los 4 pasos en cadena |
| `sql/preguntas_negocio.sql` | Las 10 queries de negocio del informe |
| `diagrama/especificacion_diagrama_drawio.md` | Instrucciones para armar el diagrama de arquitectura |
| `diagrama/arquitectura_batch.drawio` | Diagrama editable en draw.io |

---

## Orden de ejecución dentro del lab Qwiklabs

### 0) Antes de abrir el lab
1. Tener esta carpeta `scripts/` en un repositorio (GitHub, Drive, o ZIP) accesible desde el lab.
2. Tener listas las cuentas de Looker Studio del equipo.
3. Tener un editor para tomar **screenshots** rápidamente (Shift+Cmd+4 en Mac, Win+Shift+S en Windows).

### 1) Iniciar lab GSP823 y abrir Cloud Shell
- Click en el botón **Activate Cloud Shell** (arriba a la derecha en la consola GCP).
- Verificar que el proyecto está activo:
  ```bash
  gcloud config get-value project
  ```

### 2) Subir los scripts al Cloud Shell

Opción A — clonar desde Git (recomendada):
```bash
mkdir -p ~/taxi-batch && cd ~/taxi-batch
git clone <tu_repo>
cd <nombre_repo>/scripts
```

Opción B — subir un ZIP con el botón **Upload** del menú de Cloud Shell, luego:
```bash
unzip scripts.zip -d ~/taxi-batch
cd ~/taxi-batch/scripts
chmod +x *.sh
```

### 3) Ejecutar el pipeline completo
```bash
bash 05_orquestador.sh 2>&1 | tee pipeline_run.log
```

Esto deja todo listo en BigQuery. Tarda aprox **3–6 minutos** (descarga ~157 MB + carga + transformación).

> **Screenshot 1**: salida final del pipeline mostrando "PIPELINE COMPLETADO OK".

### 4) Ejecutar las 10 preguntas SQL una por una
En la consola de BigQuery (UI), copiar cada query de `sql/preguntas_negocio.sql` y ejecutarla. Por cada una, capturar:
- **Screenshot del SQL** (query en el editor)
- **Screenshot del resultado** (tabla de resultados)
- **Screenshot de mapa Google Maps** mostrando el trayecto/parada (para preguntas 1, 2, 3, 4, 7, 8, 10)
- **Screenshot de gráfico de BigQuery** (botón "Chart" sobre los resultados, para preguntas 5 y 6)

> Tip: en BigQuery UI puedes ir directo al botón "Explore data → Explore with Looker Studio" para generar gráficos rápidos.

### 5) Looker Studio — 4 visualizaciones del dashboard
Conectar Looker Studio a `taxi_ny.yellow_trips_clean`. Crear 4 gráficos correspondientes a 4 de las 10 preguntas (decidir en grupo cuáles fueron las que más les costaron). Sugerencia con mapeo a preguntas del estándar:

| # | Visualización | Tipo | Cubre pregunta |
|---|---|---|---|
| 1 | Heatmap viajes por hora × día de la semana | Tabla con colores | P5 / P6 (horarios de mayor y menor demanda) |
| 2 | Top 10 zonas pickup | Barras horizontales | P3 (paradas con mayor demanda) |
| 3 | Evolución diaria total de viajes Q3 2024 | Línea temporal | P10 (vista temporal de la actividad) |
| 4 | Distribución de tarifa total | Histograma | P7 / P8 (rangos de duración y tarifa) |

Filtros interactivos a incluir:
- Mes (jul/ago/sep)
- Borough origen
- Tipo de pago

> **Screenshot 2**: dashboard final con los 4 gráficos visibles.

### 6) Capturas adicionales requeridas por el ANEXO

| Paso del estándar | Qué capturar |
|---|---|
| Paso 1 — Fuentes | Sitio web TLC, URLs de parquet, código de `02_ingesta.py` |
| Paso 1 — Control de errores | Ejecución del script con un mes inválido (forzar fallo y mostrar try/except + log en BigQuery) |
| Paso 1 — Control duplicidad | Ejecutar `05_orquestador.sh` dos veces; segunda corrida muestra `[SKIP] ya existe con mismo hash` |
| Paso 1 — Registro actividad | `SELECT * FROM taxi_ny.proceso_log ORDER BY fecha_fin DESC` |
| Paso 1 — Validación | Log con `Validacion OK: N,NNN filas, N columnas` |
| Paso 2 — DataLake | UI de Cloud Storage mostrando `gs://<bucket>/raw/yellow_taxi/2024/` con los 3 parquet |
| Paso 2 — Versionado | Configuración del bucket con "Object versioning: Enabled" |
| Paso 3 — Limpieza | UI BigQuery con la tabla `yellow_trips_clean` y schema, vista de calidad `v_calidad_datos` |
| Paso 3 — Audit ELT | Fila con proceso `limpieza_transformacion_elt` en `proceso_log` |
| Paso 4 — Dashboard | Looker Studio con los 4 gráficos |

---

## Recovery en caso de cierre de sesión Qwiklabs

Si el lab expira, **el proyecto entero desaparece**. Para no perder evidencia:
1. **Descargar el log** `pipeline_run.log` al disco local antes de cerrar.
2. **Exportar el dashboard Looker** como PDF.
3. **Guardar la URL** del dashboard si el Looker está vinculado a una cuenta personal (no a la cuenta del lab).
4. **Reejecutar todo** en una nueva sesión con `bash 05_orquestador.sh` — el pipeline es idempotente.

---

## Justificaciones para el informe (sección DESARROLLO)

- **¿ETL o ELT?** → **ELT**. La transformación se hace dentro de BigQuery con SQL declarativo, aprovechando su potencia de cómputo. La carga RAW desde Cloud Storage es directa con `bq load`.
- **¿Orquestación?** → Sí, mediante un orquestador shell (`05_orquestador.sh`) que encadena los pasos con control de errores (`set -euo pipefail` + `trap`). En arquitectura de referencia se propone migrar a Cloud Workflows + Scheduler para producción.
- **¿Pipelines?** → Sí, secuencia de 5 etapas: ingesta → DataLake → carga RAW → transformación CLEAN → análisis.
- **¿Por qué BigQuery particionado por día?** → Las queries del informe filtran por mes y hora; la partición por día permite *pruning* de particiones y reduce costo/tiempo de query. El clustering por `PULocationID, DOLocationID` acelera los GROUP BY de trayectos.
- **Tipo de almacenamiento BigQuery** → tabla nativa estándar (no externa). Razón: ya pagamos el costo de carga una vez y todas las queries son rápidas; con tabla externa cada query reescanea los parquet.

---

## Cifras esperadas (para validar que el pipeline corrió bien)

Cifras aproximadas según el dataset TLC público:
- Yellow Taxi julio 2024 ≈ 3.08M viajes
- Yellow Taxi agosto 2024 ≈ 2.98M viajes
- Yellow Taxi septiembre 2024 ≈ 3.63M viajes
- **Total RAW ≈ 9.69M filas**
- **Filas descartadas en limpieza ≈ 5–10%** (registros con fechas fuera de rango, montos negativos, duraciones imposibles)
- **Total CLEAN ≈ 8.7–9.2M filas**

Si tus cifras se desvían mucho de esto, revisar logs.
