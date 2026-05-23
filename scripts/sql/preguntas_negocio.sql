-- ============================================================================
-- 10 PREGUNTAS DE NEGOCIO - Informe 2 Batch Taxis NY
-- Alcance: Yellow Taxi, Julio - Septiembre 2024
-- Dataset: taxi_ny.yellow_trips_clean
-- ============================================================================
-- NOTA SOBRE EL ALCANCE:
-- El estandar pide rangos "2022 a 2024" en algunas preguntas. Como nuestro caso
-- esta acotado a Q3 2024 (taxi amarillo), todas las queries se ejecutan sobre
-- ese rango. Esto se documenta en la introduccion del Informe 2.
-- ============================================================================


-- ============================================================================
-- PREGUNTA 1: Trayecto con MAYOR demanda en Q3 2024, con anio, mes y horario
-- (NOTA: el estandar repite la pregunta de "menor" dos veces; se interpreta
--  la 1 como MAYOR demanda, que es lo logico segun el contexto del documento)
-- ============================================================================
SELECT
  pickup_zone   AS origen,
  dropoff_zone  AS destino,
  anio_pickup,
  mes_pickup,
  hora_pickup,
  COUNT(*)      AS total_viajes
FROM `taxi_ny.yellow_trips_clean`
WHERE pickup_zone IS NOT NULL AND dropoff_zone IS NOT NULL
GROUP BY origen, destino, anio_pickup, mes_pickup, hora_pickup
ORDER BY total_viajes DESC
LIMIT 1;


-- ============================================================================
-- PREGUNTA 2: Trayecto con MENOR demanda en Q3 2024
-- (HAVING >= 5 evita devolver una combinacion atipica con un solo viaje;
--  asi el resultado representa un trayecto defendible)
-- ============================================================================
SELECT
  pickup_zone   AS origen,
  dropoff_zone  AS destino,
  anio_pickup,
  mes_pickup,
  hora_pickup,
  COUNT(*)      AS total_viajes
FROM `taxi_ny.yellow_trips_clean`
WHERE pickup_zone IS NOT NULL AND dropoff_zone IS NOT NULL
GROUP BY origen, destino, anio_pickup, mes_pickup, hora_pickup
HAVING total_viajes >= 5
ORDER BY total_viajes ASC
LIMIT 1;


-- ============================================================================
-- PREGUNTA 3: TOP 3 paradas con MAYOR demanda y en que anio/mes/horario
-- (parada = zona de pickup)
-- ============================================================================
SELECT
  pickup_zone    AS parada,
  pickup_borough AS distrito,
  anio_pickup,
  mes_pickup,
  hora_pickup,
  COUNT(*)       AS total_viajes
FROM `taxi_ny.yellow_trips_clean`
WHERE pickup_zone IS NOT NULL
GROUP BY parada, distrito, anio_pickup, mes_pickup, hora_pickup
ORDER BY total_viajes DESC
LIMIT 3;


-- ============================================================================
-- PREGUNTA 4: TOP 3 paradas con MENOR demanda
-- ============================================================================
SELECT
  pickup_zone    AS parada,
  pickup_borough AS distrito,
  anio_pickup,
  mes_pickup,
  hora_pickup,
  COUNT(*)       AS total_viajes
FROM `taxi_ny.yellow_trips_clean`
WHERE pickup_zone IS NOT NULL
GROUP BY parada, distrito, anio_pickup, mes_pickup, hora_pickup
HAVING total_viajes >= 5
ORDER BY total_viajes ASC
LIMIT 3;


-- ============================================================================
-- PREGUNTA 5: TOP 3 horarios con MAYOR demanda (Q3 2024)
-- ============================================================================
SELECT
  hora_pickup     AS hora_del_dia,
  COUNT(*)        AS total_viajes
FROM `taxi_ny.yellow_trips_clean`
GROUP BY hora_del_dia
ORDER BY total_viajes DESC
LIMIT 3;


-- ============================================================================
-- PREGUNTA 6: TOP 3 horarios con MENOR demanda (Q3 2024)
-- ============================================================================
SELECT
  hora_pickup     AS hora_del_dia,
  COUNT(*)        AS total_viajes
FROM `taxi_ny.yellow_trips_clean`
GROUP BY hora_del_dia
ORDER BY total_viajes ASC
LIMIT 3;


-- ============================================================================
-- PREGUNTA 7: TOP 5 viajes con MAYOR duracion
-- Tipo de taxi: amarillo (todos en este dataset)
-- ============================================================================
SELECT
  'Yellow Taxi'           AS tipo_taxi,
  vendor_id               AS vendor,
  pickup_zone             AS origen,
  dropoff_zone            AS destino,
  pickup_borough          AS distrito_origen,
  dropoff_borough         AS distrito_destino,
  anio_pickup,
  mes_pickup,
  dia_pickup,
  FORMAT_TIMESTAMP('%H:%M:%S', tpep_pickup_datetime)  AS hora_inicio,
  FORMAT_TIMESTAMP('%H:%M:%S', tpep_dropoff_datetime) AS hora_termino,
  duracion_minutos
FROM `taxi_ny.yellow_trips_clean`
ORDER BY duracion_minutos DESC
LIMIT 5;


-- ============================================================================
-- PREGUNTA 8: TOP 5 viajes con MENOR duracion (duracion > 0)
-- ============================================================================
SELECT
  'Yellow Taxi'           AS tipo_taxi,
  vendor_id               AS vendor,
  pickup_zone             AS origen,
  dropoff_zone            AS destino,
  pickup_borough          AS distrito_origen,
  dropoff_borough         AS distrito_destino,
  anio_pickup,
  mes_pickup,
  dia_pickup,
  FORMAT_TIMESTAMP('%H:%M:%S', tpep_pickup_datetime)  AS hora_inicio,
  FORMAT_TIMESTAMP('%H:%M:%S', tpep_dropoff_datetime) AS hora_termino,
  duracion_minutos
FROM `taxi_ny.yellow_trips_clean`
WHERE duracion_minutos > 0
ORDER BY duracion_minutos ASC
LIMIT 5;


-- ============================================================================
-- PREGUNTA 9: TOP 10 "taxis" con mayor disponibilidad en 2024 y su horario/zona
-- NOTA TECNICA: el dataset de Yellow Taxi NO incluye placa/patente del vehiculo
-- por privacidad. El identificador disponible es VendorID (proveedor TPEP).
-- Se interpreta "disponibilidad" como cantidad de viajes registrados.
-- ============================================================================
SELECT
  vendor_id,
  CASE vendor_id
    WHEN 1 THEN 'Creative Mobile Technologies'
    WHEN 2 THEN 'VeriFone Inc.'
    WHEN 6 THEN 'Myle Technologies'
    WHEN 7 THEN 'Helix'
    ELSE 'Otro'
  END                     AS proveedor,
  'Yellow Taxi'           AS tipo_taxi,
  pickup_borough          AS zona_principal,
  hora_pickup             AS horario_pico,
  COUNT(*)                AS viajes_registrados
FROM `taxi_ny.yellow_trips_clean`
WHERE anio_pickup = 2024
GROUP BY vendor_id, proveedor, tipo_taxi, zona_principal, horario_pico
ORDER BY viajes_registrados DESC
LIMIT 10;


-- ============================================================================
-- PREGUNTA 10: Tarifa mas cara de un viaje en 2024
-- ============================================================================
SELECT
  'Yellow Taxi'           AS tipo_taxi,
  vendor_id               AS vendor,
  pickup_zone             AS origen,
  dropoff_zone            AS destino,
  pickup_borough          AS distrito_origen,
  dropoff_borough         AS distrito_destino,
  anio_pickup,
  mes_pickup,
  dia_pickup,
  FORMAT_TIMESTAMP('%H:%M:%S', tpep_pickup_datetime)  AS hora_inicio,
  FORMAT_TIMESTAMP('%H:%M:%S', tpep_dropoff_datetime) AS hora_termino,
  duracion_minutos,
  trip_distance           AS distancia_millas,
  fare_amount,
  tip_amount,
  tolls_amount,
  total_amount            AS tarifa_total
FROM `taxi_ny.yellow_trips_clean`
WHERE anio_pickup = 2024
ORDER BY total_amount DESC
LIMIT 1;
