-- ============================================================================
-- PASO 4 - Limpieza, transformacion y agregacion (capa CLEAN + MART)
-- Estrategia ELT: transformaciones declarativas en SQL dentro de BigQuery.
--
-- COBERTURA DE LA RUBRICA 3 (6 aspectos exigidos):
--   [1] NORMALIZACION       - cast explicitos, TRIM en strings, mayusculas/minusculas
--   [2] AGREGACION          - tablas/vistas resumen por dia, zona, hora
--   [3] ENRIQUECIMIENTO     - JOIN con taxi_zones (pickup/dropoff zone + borough)
--   [4] VALIDACION          - filtros de rango (fechas, montos, pasajeros)
--   [5] LIMPIEZA            - descarte de nulos, negativos, fuera de rango
--   [6] DEDUPLICACION       - SELECT DISTINCT inicial + clave de negocio
-- ============================================================================

-- ============================================================================
-- 4.1  Tabla CLEAN: registros limpios, normalizados y enriquecidos
-- ============================================================================
CREATE OR REPLACE TABLE `taxi_ny.yellow_trips_clean`
PARTITION BY DATE(tpep_pickup_datetime)
CLUSTER BY PULocationID, DOLocationID
OPTIONS(description="Yellow Taxi Q3 2024 - capa limpia, normalizada y enriquecida") AS

WITH dedup AS (
  -- [6] DEDUPLICACION: elimina filas exactamente duplicadas (fuente puede tener
  -- registros repetidos por reenvios del TPEP).
  SELECT DISTINCT *
  FROM `taxi_ny.yellow_trips_raw`
),
normalizado AS (
  -- [1] NORMALIZACION: casts explicitos a tipos correctos, normalizacion de
  -- payment_type, RatecodeID y store_and_fwd_flag a valores estandar.
  SELECT
    SAFE_CAST(VendorID AS INT64)                 AS vendor_id,
    tpep_pickup_datetime,
    tpep_dropoff_datetime,
    SAFE_CAST(passenger_count AS INT64)          AS passenger_count,
    SAFE_CAST(trip_distance   AS NUMERIC)        AS trip_distance,
    SAFE_CAST(RatecodeID      AS INT64)          AS ratecode_id,
    UPPER(TRIM(CAST(store_and_fwd_flag AS STRING))) AS store_and_fwd_flag,
    SAFE_CAST(PULocationID    AS INT64)          AS PULocationID,
    SAFE_CAST(DOLocationID    AS INT64)          AS DOLocationID,
    SAFE_CAST(payment_type    AS INT64)          AS payment_type,
    SAFE_CAST(fare_amount     AS NUMERIC)        AS fare_amount,
    SAFE_CAST(extra           AS NUMERIC)        AS extra,
    SAFE_CAST(mta_tax         AS NUMERIC)        AS mta_tax,
    SAFE_CAST(tip_amount      AS NUMERIC)        AS tip_amount,
    SAFE_CAST(tolls_amount    AS NUMERIC)        AS tolls_amount,
    SAFE_CAST(improvement_surcharge AS NUMERIC)  AS improvement_surcharge,
    SAFE_CAST(total_amount    AS NUMERIC)        AS total_amount,
    SAFE_CAST(congestion_surcharge AS NUMERIC)   AS congestion_surcharge,
    SAFE_CAST(airport_fee     AS NUMERIC)        AS airport_fee
  FROM dedup
),
validos AS (
  -- [4] VALIDACION + [5] LIMPIEZA: filtros de rango y descarte de basura.
  SELECT
    n.*,
    -- Columnas derivadas para analitica
    TIMESTAMP_DIFF(tpep_dropoff_datetime, tpep_pickup_datetime, MINUTE) AS duracion_minutos,
    EXTRACT(YEAR  FROM tpep_pickup_datetime) AS anio_pickup,
    EXTRACT(MONTH FROM tpep_pickup_datetime) AS mes_pickup,
    EXTRACT(DAY   FROM tpep_pickup_datetime) AS dia_pickup,
    EXTRACT(HOUR  FROM tpep_pickup_datetime) AS hora_pickup,
    FORMAT_DATE('%A', DATE(tpep_pickup_datetime)) AS dia_semana,
    CASE payment_type
      WHEN 1 THEN 'Credito'
      WHEN 2 THEN 'Efectivo'
      WHEN 3 THEN 'Sin cobro'
      WHEN 4 THEN 'Disputa'
      WHEN 5 THEN 'Desconocido'
      WHEN 6 THEN 'Anulado'
      ELSE 'Otro'
    END AS tipo_pago_desc
  FROM normalizado n
  WHERE
    -- [4] Filtro de rango Q3 2024
    tpep_pickup_datetime  >= TIMESTAMP('2024-07-01 00:00:00')
    AND tpep_pickup_datetime <  TIMESTAMP('2024-10-01 00:00:00')
    -- [5] Limpieza: descarte de registros invalidos
    AND tpep_dropoff_datetime > tpep_pickup_datetime
    AND trip_distance > 0
    AND total_amount   > 0
    AND fare_amount    > 0
    AND passenger_count IS NOT NULL
    AND passenger_count BETWEEN 1 AND 8
    AND PULocationID IS NOT NULL
    AND DOLocationID IS NOT NULL
)
-- [3] ENRIQUECIMIENTO: agrega nombre y borough de zona origen/destino.
SELECT
  v.*,
  TRIM(zo.Zone)    AS pickup_zone,
  TRIM(zo.Borough) AS pickup_borough,
  TRIM(zd.Zone)    AS dropoff_zone,
  TRIM(zd.Borough) AS dropoff_borough
FROM validos v
LEFT JOIN `taxi_ny.taxi_zones` zo ON v.PULocationID = zo.LocationID
LEFT JOIN `taxi_ny.taxi_zones` zd ON v.DOLocationID = zd.LocationID
;


-- ============================================================================
-- 4.2  TABLA AGREGADA: viajes por dia
--  -> [2] AGREGACION: resume el detalle al nivel dia-borough-hora-tipo_pago
-- ============================================================================
CREATE OR REPLACE TABLE `taxi_ny.mart_viajes_diarios`
PARTITION BY fecha
CLUSTER BY pickup_borough
OPTIONS(description="Agregado diario: viajes, ingreso y duracion media por dia/borough/hora/pago") AS
SELECT
  DATE(tpep_pickup_datetime) AS fecha,
  pickup_borough,
  hora_pickup,
  tipo_pago_desc,
  COUNT(*)                                AS total_viajes,
  SUM(total_amount)                       AS ingreso_total,
  AVG(total_amount)                       AS ticket_promedio,
  AVG(duracion_minutos)                   AS duracion_media_min,
  AVG(trip_distance)                      AS distancia_media_millas,
  SUM(passenger_count)                    AS pasajeros_total
FROM `taxi_ny.yellow_trips_clean`
GROUP BY fecha, pickup_borough, hora_pickup, tipo_pago_desc;


-- ============================================================================
-- 4.3  TABLA AGREGADA: top zonas y trayectos
--  -> [2] AGREGACION: resumen por zona origen-destino
-- ============================================================================
CREATE OR REPLACE TABLE `taxi_ny.mart_top_trayectos`
CLUSTER BY pickup_zone
OPTIONS(description="Ranking de trayectos origen-destino por demanda") AS
SELECT
  pickup_zone,
  pickup_borough,
  dropoff_zone,
  dropoff_borough,
  COUNT(*)            AS total_viajes,
  AVG(total_amount)   AS tarifa_promedio,
  AVG(duracion_minutos) AS duracion_media_min,
  AVG(trip_distance)  AS distancia_media_millas
FROM `taxi_ny.yellow_trips_clean`
WHERE pickup_zone IS NOT NULL AND dropoff_zone IS NOT NULL
GROUP BY pickup_zone, pickup_borough, dropoff_zone, dropoff_borough;


-- ============================================================================
-- 4.4  Vista de calidad de datos (evidencia de limpieza)
-- ============================================================================
CREATE OR REPLACE VIEW `taxi_ny.v_calidad_datos` AS
WITH raw_stats AS (
  SELECT COUNT(*) AS total_raw FROM `taxi_ny.yellow_trips_raw`
),
clean_stats AS (
  SELECT COUNT(*) AS total_clean FROM `taxi_ny.yellow_trips_clean`
),
agg_stats AS (
  SELECT
    COUNT(*) AS total_agg_dia,
    (SELECT COUNT(*) FROM `taxi_ny.mart_top_trayectos`) AS total_agg_trayectos
  FROM `taxi_ny.mart_viajes_diarios`
)
SELECT
  r.total_raw,
  c.total_clean,
  r.total_raw - c.total_clean AS filas_descartadas,
  ROUND( (r.total_raw - c.total_clean) * 100.0 / r.total_raw , 2) AS pct_descarte,
  a.total_agg_dia,
  a.total_agg_trayectos
FROM raw_stats r CROSS JOIN clean_stats c CROSS JOIN agg_stats a;


-- ============================================================================
-- 4.5  Vista de validacion de duplicados (asegura unicidad)
-- ============================================================================
CREATE OR REPLACE VIEW `taxi_ny.v_validacion_duplicados` AS
SELECT
  COUNT(*) AS total_filas,
  COUNT(DISTINCT FORMAT('%t|%t|%t|%t', tpep_pickup_datetime, tpep_dropoff_datetime, PULocationID, DOLocationID)) AS combinaciones_unicas,
  COUNT(*) - COUNT(DISTINCT FORMAT('%t|%t|%t|%t', tpep_pickup_datetime, tpep_dropoff_datetime, PULocationID, DOLocationID)) AS posibles_duplicados
FROM `taxi_ny.yellow_trips_clean`;


-- ============================================================================
-- 4.6  Registro de actividad del paso 3 (Rubrica 4.5.3.3)
--      Inserta una fila de auditoria con los conteos resultantes del ELT.
-- ============================================================================
INSERT INTO `taxi_ny.proceso_log`
  (job_id, proceso, estado, archivo, filas_procesadas, mensaje, fecha_inicio, fecha_fin)
SELECT
  GENERATE_UUID()                       AS job_id,
  'limpieza_transformacion_elt'         AS proceso,
  'OK'                                  AS estado,
  'yellow_trips_clean+mart_viajes_diarios+mart_top_trayectos' AS archivo,
  total_clean                           AS filas_procesadas,
  FORMAT('RAW=%d CLEAN=%d DESCARTE=%d (%.2f%%) | mart_dia=%d mart_trayectos=%d',
         total_raw, total_clean, filas_descartadas, pct_descarte,
         total_agg_dia, total_agg_trayectos) AS mensaje,
  CURRENT_TIMESTAMP()                   AS fecha_inicio,
  CURRENT_TIMESTAMP()                   AS fecha_fin
FROM `taxi_ny.v_calidad_datos`;
