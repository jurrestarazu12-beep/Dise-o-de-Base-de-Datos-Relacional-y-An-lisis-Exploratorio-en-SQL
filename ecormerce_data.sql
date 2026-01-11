use amazon_sales_db;

/*
Código para resetear los indices de las tablas para poder volver a ejecutar el script

SET FOREIGN_KEY_CHECKS = 0;
TRUNCATE TABLE fact_sales;
TRUNCATE TABLE dim_order;
TRUNCATE TABLE dim_status;
TRUNCATE TABLE dim_product;
TRUNCATE TABLE dim_shipping;
TRUNCATE TABLE dim_calendar;
SET FOREIGN_KEY_CHECKS = 1;

*/

-- ============================================================
-- 02_data.sql
-- Carga de datos desde la tabla staging "sales_raw" hacia el modelo.
-- Objetivo:
--  1) Poblar tablas de dimensiones con valores únicos (DISTINCT) para evitar redundancia y hacer algún select para ver si las tablas son correctas.
--  2) Poblar fact_sales con métricas agregadas y claves internas (FKs).
-- ============================================================


/* ================================================
Obs :
	“Las tablas de dimensiones contienen únicamente valores únicos porque representan entidades del negocio.
	La repetición de información se mantiene en la tabla de hechos, que es donde se almacenan las transacciones.
	De este modo evitamos redundancia y facilitamos análisis agregados mediante JOINs.”
   ================================================ */


-- Primera visualización de sales_raw
select * from sales_raw ;

-- ============================================================
-- 1) Carga de dimensiones
-- ============================================================

-- ------------------------------------------------------------
-- 1.1 dim_calendar
-- Se construye a partir de la columna `Date` de sales_raw.
-- - STR_TO_DATE: convierte un texto a tipo DATE
-- - DAY/MONTH/YEAR: extraen componentes
-- - DISTINCT: evita repetir la misma fecha múltiples veces
-- ------------------------------------------------------------

INSERT INTO dim_calendar (full_date, day_num, month_num, year_num)
SELECT DISTINCT
  STR_TO_DATE(`Date`, '%m-%d-%Y') AS full_date,
  DAY(STR_TO_DATE(`Date`, '%m-%d-%Y')) AS day_num,
  MONTH(STR_TO_DATE(`Date`, '%m-%d-%Y')) AS month_num,
  YEAR(STR_TO_DATE(`Date`, '%m-%d-%Y')) AS year_num
FROM sales_raw
WHERE `Date` IS NOT NULL;

-- Visualización de la tabla 
select * from dim_calendar;

-- ------------------------------------------------------------
-- 1.2 dim_shipping
-- Dimensión de destino de envío a partir de ciudad/estado/postal/país.
-- DISTINCT garantiza combinaciones únicas.
-- ------------------------------------------------------------


INSERT INTO dim_shipping (ship_city, ship_state, ship_postal_code, ship_country)
SELECT DISTINCT
  `ship-city`, 
  `ship-state`, 
  `ship-postal-code`, 
  `ship-country`
FROM sales_raw;

-- Visualización de la tabla 
select * from dim_shipping;


-- ------------------------------------------------------------
-- 1.3 dim_product
-- Dimensión de producto basada en SKU (identificador único), categoría, talla, estilo y ASIN.
-- DISTINCT evita productos repetidos.
-- ------------------------------------------------------------

INSERT INTO dim_product (sku, category, size, style, asin)
SELECT
  SKU,
  MAX(Category) AS category,
  MAX(Size) AS size,
  MAX(Style) AS style,
  MAX(ASIN) AS asin
FROM sales_raw
WHERE SKU IS NOT NULL
GROUP BY SKU;
-- Visualización de dim_product
select * from dim_product;


-- ------------------------------------------------------------
-- 1.4 dim_status
-- Dimensión con combinaciones únicas de estado del pedido y del courier.
-- DISTINCT evita repetir la misma combinación.
-- ------------------------------------------------------------

INSERT INTO dim_status (order_status, courier_status)
SELECT DISTINCT
  Status, 
  `Courier Status`
FROM sales_raw
WHERE Status IS NOT NULL;

-- Visuzalicaión de dim_status
select * from dim_status;

-- ============================================================
-- 1.5 Carga de dim_order (requiere JOINs)
-- ============================================================

-- dim_order representa la cabecera del pedido:
-- - Se usa JOIN con dim_calendar para obtener date_id
-- - Se usa JOIN con dim_shipping para obtener shipping_id
-- - LEFT(promotion-ids,255) evita error por texto demasiado largo (se ha comentado en el script ecomerce_schema)
-- - <=> se usa en el join con shipping para empatar también en valores NULL (NULL-safe equality)

INSERT INTO dim_order (
  order_id, date_id, shipping_id,
  sales_channel, fulfilment, ship_service_level,
  promotion_ids, is_b2b, fulfilled_by
)
SELECT
  r.`Order ID` AS order_id,
  MAX(c.date_id) AS date_id,
  MAX(s.shipping_id) AS shipping_id,
  MAX(r.`Sales Channel`) AS sales_channel,
  MAX(r.Fulfilment) AS fulfilment,
  MAX(r.`ship-service-level`) AS ship_service_level,
  MAX(LEFT(r.`promotion-ids`, 255)) AS promotion_ids,
  MAX(CASE WHEN r.B2B = 'Yes' THEN 1 ELSE 0 END) AS is_b2b,
  MAX(r.`fulfilled-by`) AS fulfilled_by
FROM sales_raw r
JOIN dim_calendar c
  ON c.full_date = STR_TO_DATE(r.`Date`, '%m-%d-%Y')
JOIN dim_shipping s
  ON s.ship_city        <=> r.`ship-city`
 AND s.ship_state       <=> r.`ship-state`
 AND s.ship_postal_code <=> r.`ship-postal-code`
 AND s.ship_country     <=> r.`ship-country`
WHERE r.`Order ID` IS NOT NULL
GROUP BY r.`Order ID`;

-- Visualización de la tabla
select * from dim_order;

-- ============================================================
-- 2) Carga de fact_sales (requiere JOINs + funciones de agregación)
-- ============================================================



INSERT INTO fact_sales (order_dim_id, product_id, status_id, qty, currency, amount)
SELECT
  o.order_dim_id,
  p.product_id,
  st.status_id,
  SUM(COALESCE(r.Qty, 0)) AS qty,
  MAX(r.currency) AS currency,
  SUM(
    COALESCE(
      CAST(REPLACE(r.Amount, ',', '') AS DECIMAL(12,2)),
      0
    )
  ) AS amount
FROM sales_raw r
JOIN dim_order o ON o.order_id = r.`Order ID`
JOIN dim_product p ON p.sku = r.SKU
JOIN dim_status st
  ON st.order_status = r.Status
 AND (st.courier_status <=> r.`Courier Status`)
WHERE r.`Order ID` IS NOT NULL AND r.SKU IS NOT NULL
GROUP BY o.order_dim_id, p.product_id, st.status_id;
 
 
 -- Ultima visualización de las tablas
 select * from fact_sales;
