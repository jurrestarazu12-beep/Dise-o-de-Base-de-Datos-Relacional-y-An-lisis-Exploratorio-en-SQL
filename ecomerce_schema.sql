CREATE DATABASE IF NOT EXISTS amazon_sales_db;

USE amazon_sales_db;

/*
Se ha decidido construir el siguiente esquema de tablas para el proyecto:

Se parte de un dataset de Kaggle (formato .csv) con información transaccional de e-commerce de Amazon.
Este CSV se importó como tabla "sales_raw" y, a partir de ella, se construyen las tablas del modelo
relacional.

TABLAS DE DIMENSIONES:
- dim_calendar: Representa el calendario (fechas) para análisis temporal (día, mes, año).
- dim_shipping: Representa la ubicación/destino del envío (ciudad, estado, código postal, país).
- dim_product: Representa atributos del producto (SKU, categoría, talla, estilo, ASIN).
- dim_status: Representa el estado del pedido y/o del envío (order_status, courier_status).
- dim_order: Representa la cabecera del pedido (Order ID, fecha, envío y atributos del pedido).

TABLA DE HECHOS:
- fact_sales: Tabla de hechos con métricas agregadas por pedido y producto (cantidad e importe),
  relacionada mediante FKs con las dimensiones.
*/

-- ============================================================
-- DIM: Calendar
-- ============================================================

CREATE TABLE IF NOT EXISTS dim_calendar (
    date_id INT AUTO_INCREMENT PRIMARY KEY,  -- Identificador interno de la fecha. Facilita joins (FK desde dim_order). 
											 -- AUTO_INCREMENT no es estrictamente necesario, pero simplifica y hace eficiente la carga.
    full_date DATE NOT NULL UNIQUE,     	 -- Fecha completa en formato DATE.
											 -- UNIQUE asegura que cada fecha exista una sola vez en la dimensión.   
                                             
    day_num INT NOT NULL,					 -- Día del mes (1-31)
    month_num INT NOT NULL,					 -- Mes (1-12).
    year_num INT NOT NULL					 -- Año (por ejemplo, 2022).
);
-- NOT NULL ayuda a garantizar integridad en esta dimensión.



-- ============================================================
-- DIM: Shipping
-- ============================================================

CREATE TABLE IF NOT EXISTS dim_shipping (
    shipping_id INT AUTO_INCREMENT PRIMARY KEY,  -- Identificador interno del destino de envío.
    ship_city VARCHAR(100),						 -- Ciudad de envío.
    ship_state VARCHAR(100),					 -- Estado/región de envío
    ship_postal_code VARCHAR(20),				 -- Código postal.
    ship_country VARCHAR(100)					 -- País.
);
-- Muchas columnas pueden ser NULL si el dataset original no las rellena siempre.


-- ============================================================
-- DIM: Product
-- ============================================================

CREATE TABLE IF NOT EXISTS dim_product (
    product_id INT AUTO_INCREMENT PRIMARY KEY, -- Es el Id del producto, será útil para relacionarlo con fact_table. El auto_increment no es estrictamente necesario pero es eficiente para la parte de data
    sku VARCHAR(64) NOT NULL UNIQUE,       	   -- SKU (Stock Keeping Unit): identificador interno de inventario/catálogo.
											   -- UNIQUE asegura que no existan dos productos con el mismo SKU en la dimensión.
    category VARCHAR(100),					   -- Categoría del producto.
    size VARCHAR(50),						   -- Talla o tamaño (si aplica).			
    style VARCHAR(100),						   -- Estilo/modelo (si aplica).
    asin VARCHAR(32)						   -- ASIN (Amazon Standard Identification Number): identificador estándar de Amazon.
);
-- Predominan VARCHAR porque vienen como texto en el CSV.



-- ============================================================
-- DIM: Status
-- ============================================================

CREATE TABLE IF NOT EXISTS dim_status (
    status_id INT AUTO_INCREMENT PRIMARY KEY,  -- Identificador interno del estado.
    order_status VARCHAR(50) NOT NULL, 	       -- Estado del pedido (por ejemplo: Cancelled, Shipped, Delivered, etc.).
    courier_status VARCHAR(50),				   -- Estado logístico del envío/actual (por ejemplo: In Transit, Delivered, etc.).
											   -- Puede ser NULL si el dataset no lo informa.
    UNIQUE (order_status, courier_status)	   -- Garantiza que no se repita la misma combinación de (order_status, courier_status).
											   -- Ejemplo: ("Shipped", "In Transit") solo puede existir una vez.

);
-- Esta dimensión tiene pocos registros.




-- ============================================================
-- DIM: Order
-- ============================================================

CREATE TABLE IF NOT EXISTS dim_order (
    order_dim_id INT AUTO_INCREMENT PRIMARY KEY,  -- Identificador interno del pedido. Se usa como FK en fact_sales.
    order_id VARCHAR(50) NOT NULL UNIQUE,		  -- Identificador original del pedido (del CSV).
											      -- UNIQUE asegura que cada pedido aparezca una sola vez en dim_order.
    date_id INT NOT NULL,						  -- FK hacia dim_calendar (fecha del pedido).
    shipping_id INT NOT NULL,					  -- FK hacia dim_shipping (destino del envío).
    sales_channel VARCHAR(50),					  -- Canal de venta (por ejemplo: app/web/marketplace según el dataset)
    fulfilment VARCHAR(50),						  -- Tipo de fulfilment (quién gestiona/realiza el envío: Amazon, Merchant, etc.).
    ship_service_level VARCHAR(50),				  -- Nivel/tipo de servicio de envío (estándar, exprés, etc.).
    promotion_ids VARCHAR(255),					  -- Identificadores de promociones aplicadas.
												  -- Nota: si el dataset trae textos largos, puede ser necesario usar TEXT (no VARCHAR(255)). Más adelante se ve como se trata este caso.
    is_b2b TINYINT DEFAULT 0,					  -- Indicador 0/1 (Se una como booleano pero el tipo es int): si la operación es B2B (Business-to-Business).
    fulfilled_by VARCHAR(50),					  -- Campo adicional relacionado con quién completa el pedido (según el dataset).

    FOREIGN KEY (date_id) REFERENCES dim_calendar(date_id),      -- Relación: cada pedido tiene una fecha existente en dim_calendar.

    FOREIGN KEY (shipping_id) REFERENCES dim_shipping(shipping_id)  -- Relación: cada pedido tiene un destino existente en dim_shippin.
);


-- ============================================================
-- FACT: Sales
-- ============================================================

CREATE TABLE IF NOT EXISTS fact_sales (
    sales_id BIGINT AUTO_INCREMENT PRIMARY KEY,  -- Identificador interno de la fila de hechos.
    order_dim_id INT NOT NULL,					 -- FK hacia dim_order (pedido).
    product_id INT NOT NULL,					 -- FK hacia dim_product (producto).
    status_id INT NOT NULL,						 -- FK hacia dim_status (estado asociado)
    qty INT NOT NULL,							 -- Cantidad comprada (métrica).
    currency CHAR(3),							 -- Divisa (por ejemplo INR).
    amount DECIMAL(12,2),						 -- Importe total (métrica). DECIMAL(12,2) permite hasta 12 dígitos, 2 decimales.

    FOREIGN KEY (order_dim_id) REFERENCES dim_order(order_dim_id),  -- Relacion mediante FK de facts_sales y dim_order
    FOREIGN KEY (product_id) REFERENCES dim_product(product_id),    -- Relacion mediante FK de facts_sales y dim_product
    FOREIGN KEY (status_id) REFERENCES dim_status(status_id),       -- Relacion mediante FKx de facts_sales y dim_status

    UNIQUE (order_dim_id, product_id)    -- Evita duplicados de líneas de hecho para el mismo (pedido, producto).
									     -- Es decir: no puede haber dos filas en fact_sales con el mismo pedido y el mismo SKU/producto.
);

-- Con esto concluimos la creacion de database.
