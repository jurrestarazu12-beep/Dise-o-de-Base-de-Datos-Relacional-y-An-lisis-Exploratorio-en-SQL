USE amazon_sales_db;

-- ============================================================
-- 03_eda.sql
-- EDA sobre modelo estrella:
--   fact_sales (hechos) + dimensiones (calendar, shipping, product, status, order)
-- Objetivo: entender datos, relaciones y extraer insights iniciales.
-- ============================================================

-- ============================================================
-- 1) INTRODUCCIÓN: inspección de tablas, significado de columnas y algunas conclusiones que se pueden obtener
-- ============================================================

-- ----------------------------
-- 1.1 FACT_SALES (Tabla de hechos)
-- Granularidad: 1 fila por (pedido, producto, estado) agregada.
-- Columnas:
--   sales_id      -> PK autonumérica de la fila de hechos
--   order_dim_id  -> FK a dim_order (pedido)
--   product_id    -> FK a dim_product (producto)
--   status_id     -> FK a dim_status (estado del pedido/envío)
--   qty           -> cantidad agregada
--   currency      -> divisa (ej: INR)
--   amount        -> importe agregado
-- ----------------------------
SELECT * FROM fact_sales LIMIT 50;

-- Conteo de filas en la fact (tamaño del dataset analítico)
SELECT COUNT(*) AS fact_rows FROM fact_sales;


-- ----------------------------
-- 1.2 DIM_ORDER (Dimensión de pedidos)
-- Representa la "cabecera" del pedido.
-- Columnas típicas:
--   order_dim_id       -> PK interna
--   order_id           -> ID original del pedido (del CSV)
--   date_id            -> FK a dim_calendar
--   shipping_id        -> FK a dim_shipping
--   sales_channel      -> canal (ej: Amazon.in, etc.)
--   fulfilment         -> quién cumple el pedido (Amazon/Merchant)
--   ship_service_level -> tipo de envío
--   promotion_ids      -> promociones (texto)
--   is_b2b             -> 1 si B2B, 0 si no
--   fulfilled_by       -> quién gestiona
-- ----------------------------
SELECT * FROM dim_order LIMIT 10;


-- ----------------------------
-- 1.3 DIM_PRODUCT (Dimensión de producto)
-- Columnas típicas:
--   product_id -> PK interna
--   sku        -> identificador interno del producto (catálogo)
--   category   -> categoría
--   size/style -> atributos de catálogo
--   asin       -> identificador Amazon (si existe)
-- ----------------------------
SELECT * FROM dim_product LIMIT 10;

-- Top 10 categorías por nº de productos distintos
SELECT 
	category, 
    COUNT(*) AS num_products
FROM dim_product
GROUP BY category
ORDER BY num_products DESC
LIMIT 10;


-- ----------------------------
-- 1.4 DIM_STATUS (Dimensión de estados)
-- Suele tener pocos valores, pero es clave para KPIs:
--   status_id      -> PK interna
--   order_status   -> estado (Delivered/Cancelled/etc.)
--   courier_status -> estado del courier/logística (puede ser NULL)
-- ----------------------------
SELECT * FROM dim_status;



-- ----------------------------
-- 1.5 DIM_SHIPPING (Dimensión de envío)
-- Representa combinaciones únicas de destino:
--   shipping_id      -> PK interna
--   ship_city/state  -> ciudad / estado
--   ship_postal_code -> código postal
--   ship_country     -> país
-- ----------------------------
SELECT * FROM dim_shipping LIMIT 10;

-- Top 10 estados por número de destinos únicos
SELECT 
	ship_state, 
    COUNT(*) AS unique_destinations
FROM dim_shipping
GROUP BY ship_state
ORDER BY unique_destinations DESC
LIMIT 10;

-- ----------------------------
-- 1.6 DIM_CALENDAR (Dimensión de fechas)
-- Permite agrupar por día/mes/año.
-- ----------------------------
SELECT * FROM dim_calendar ORDER BY full_date ;

-- Rango temporal del dataset
SELECT MIN(full_date) AS min_date, MAX(full_date) AS max_date
FROM dim_calendar;




-- ============================================================
-- 2) Algunas conclusiones más interesantes, utilizando joins.
-- ============================================================

-- ----------------------------
-- JOIN #1 (INNER JOIN simple): fact_sales + dim_product
-- Objetivo: ver ventas por categoría de producto
-- ----------------------------

SELECT
  p.category,
  SUM(f.qty) AS total_qty,
  SUM(f.amount) AS total_amount
FROM fact_sales f
JOIN dim_product p ON f.product_id = p.product_id
GROUP BY p.category
ORDER BY total_amount DESC
LIMIT 10;


-- ============================================================
-- MISMO RESULTADO QUE UN JOIN, PERO USANDO UNA SUBCONSULTA
-- ============================================================
-- Aquí obtenemos category usando una subconsulta correlacionada:
-- Para cada fila de fact_sales busca la category del producto correspondiente.
SELECT
  (SELECT p.category
   FROM dim_product p
   WHERE p.product_id = f.product_id
   LIMIT 1) AS category,
  SUM(f.amount) AS total_amount,
  SUM(f.qty) AS total_qty
FROM fact_sales f
GROUP BY category
ORDER BY total_amount DESC
LIMIT 10;

-- Nota:
-- - Esto devuelve lo mismo que el JOIN con dim_product.
-- - En la práctica, JOIN suele ser más eficiente, pero la subquery cumple el requisito.



-- ----------------------------
-- JOIN #2 (LEFT JOIN): fact_sales + dim_status
-- Objetivo: ver ventas por estado(del pedido)
-- Si hubiera fact_sales.status_id NULL, con LEFT JOIN aparecería igualmente.
-- ----------------------------
SELECT
  st.order_status,
  st.courier_status,
  COUNT(*) AS rows_in_fact,
  SUM(f.amount) AS total_amount
FROM fact_sales f
LEFT JOIN dim_status st ON f.status_id = st.status_id
GROUP BY st.order_status, st.courier_status
ORDER BY total_amount DESC;



-- ----------------------------
-- JOIN #3 (TRIPLE JOIN): fact_sales + dim_order + dim_calendar
-- Objetivo: ventas por año/mes (visión temporal)
-- ----------------------------
SELECT
  c.year_num,
  c.month_num,
  SUM(f.amount) AS total_amount,
  SUM(f.qty) AS total_qty,
  COUNT(DISTINCT o.order_id) AS unique_orders
FROM fact_sales f
JOIN dim_order o     ON f.order_dim_id = o.order_dim_id
JOIN dim_calendar c  ON o.date_id = c.date_id
GROUP BY c.year_num, c.month_num
ORDER BY c.year_num, c.month_num;



-- -------------------------------------------------
-- Análisis exploratorio con CTE 
-- Ej 1 :
-- Paso 1: calculamos ventas por categoría en una tabla temporal "sales_by_category"
-- Paso 2: consultamos esa tabla (filtrando / ordenando)
-- ----------------------------
WITH sales_by_category AS (
  SELECT
    p.category,
    SUM(f.amount) AS total_amount,
    SUM(f.qty) AS total_qty
  FROM fact_sales f
  JOIN dim_product p ON f.product_id = p.product_id
  GROUP BY p.category
)
SELECT *
FROM sales_by_category
ORDER BY total_amount DESC
LIMIT 10;


-- ----------------------------
-- Ej 2 (encadenada): participación (%) por categoría
-- Primer CTE: ventas por categoría
-- Segundo CTE: total global (suma total)
-- Consulta final: calcula porcentaje
-- ----------------------------
WITH sales_by_category AS (
  SELECT
    p.category,
    SUM(f.amount) AS total_amount
  FROM fact_sales f
  JOIN dim_product p ON f.product_id = p.product_id
  GROUP BY p.category
),
grand_total AS (
  SELECT SUM(total_amount) AS all_amount
  FROM sales_by_category
)
SELECT
  s.category,
  s.total_amount,
  ROUND(s.total_amount * 100.0 / gt.all_amount, 2) AS pct_of_total
FROM sales_by_category s
JOIN grand_total gt
ORDER BY s.total_amount DESC
LIMIT 10;

-- De esta tabla se podrían sacar conclusiones interesantes, por ejemplo viendo la categoría más vendida, se puede ver cuales son los gustos
-- de los compradores, más aún se podría añadir una columan representadno al país y ver la diferencia entre paises, o hacer una función en la que
-- eligiendo el país te devuelva como resultado esta misma tabla del país seleccionado.
-- Por otro lado, viendo el porducto que menos porcentaje se lleva, se podrían o bien aplicar descuentos, camapañas publicitarias... para mejoras las ventas del mismo.



-- ============================================================
-- 5) VIEW (vista)
-- ============================================================

DROP VIEW IF EXISTS vw_monthly_sales;

CREATE VIEW vw_monthly_sales AS
SELECT
  c.year_num,
  c.month_num,
  SUM(f.amount) AS total_amount,
  SUM(f.qty) AS total_qty,
  COUNT(DISTINCT o.order_id) AS unique_orders
FROM fact_sales f
JOIN dim_order o    ON f.order_dim_id = o.order_dim_id
JOIN dim_calendar c ON o.date_id = c.date_id
GROUP BY c.year_num, c.month_num;

-- Probar la view:
SELECT * FROM vw_monthly_sales ORDER BY year_num, month_num;



-- ============================================================
-- 6) Función
-- ============================================================


DROP FUNCTION IF EXISTS fn_total_sales_by_category;

DELIMITER $$

CREATE FUNCTION fn_total_sales_by_category(cat VARCHAR(255))
RETURNS DECIMAL(15,2)
READS SQL DATA
BEGIN
  DECLARE total DECIMAL(15,2);

  SELECT
    COALESCE(SUM(f.amount), 0)
  INTO total
  FROM fact_sales f
  JOIN dim_product p ON f.product_id = p.product_id
  WHERE p.category = cat;

  RETURN total;
END $$

DELIMITER ;
SELECT fn_total_sales_by_category('Set') as total_sales;


-- Alguna conclusión final. 


DROP VIEW IF EXISTS final_view;
CREATE VIEW final_view AS
SELECT
  c.year_num,
  c.month_num,
  o.sales_channel,
  st.order_status,
  p.category,

  COUNT(*) AS lineas,                               -- nº de filas en fact_sales (líneas agregadas)
  COUNT(DISTINCT o.order_id) AS unique_orders,     -- nº de pedidos únicos
  SUM(f.qty) AS total_qty,                         -- unidades totales
  SUM(f.amount) AS total_amount,                   -- importe total

  ROUND(SUM(f.amount) / NULLIF(COUNT(DISTINCT o.order_id), 0), 2) AS avg_order_value,
  ROUND(SUM(f.qty) / NULLIF(COUNT(DISTINCT o.order_id), 0), 2) AS avg_units_per_order

FROM fact_sales f
JOIN dim_order o     ON f.order_dim_id = o.order_dim_id
JOIN dim_calendar c  ON o.date_id = c.date_id
JOIN dim_product p   ON f.product_id = p.product_id
JOIN dim_status st   ON f.status_id = st.status_id

GROUP BY
  c.year_num,
  c.month_num,
  o.sales_channel,
  st.order_status,
  p.category;





select * from final_view
order by total_amount DESC;

-- Ventas por mes
SELECT year_num, month_num, SUM(total_amount) AS total_amount
FROM final_view
GROUP BY year_num, month_num
ORDER BY year_num, month_num;


-- AOV chanel 
SELECT 
	sales_channel,
	SUM(total_amount) / NULLIF(SUM(unique_orders), 0) AS aov_channel
FROM final_view
GROUP BY sales_channel
ORDER BY aov_channel DESC;

-- Se deja como ejercicio al lector sacar otras posibles conclusiones :)