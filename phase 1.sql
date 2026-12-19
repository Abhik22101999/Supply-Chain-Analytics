CREATE DATABASE supplychainproject;

/* ============================================================
   PROJECT   : Supply Chain & Manufacturing Analytics Platform
   PHASE     : Phase 1 — Database Design & Data Loading
   PREPARED BY: Abhishek Kumar
   TOOL      : Microsoft SQL Server
   DATE      : April 2026
   ============================================================
   DESCRIPTION:
   This script implements a Star Schema data warehouse for the
   Supply Chain & Manufacturing Analytics Platform. It covers:
     1. Database creation
     2. Staging layer (raw CSV ingestion)
     3. Dimension tables (DimDate, DimSupplier, DimSKU, etc.)
     4. Fact tables (Purchases, Shipments, Inventory, Production, Forecast)
     5. ETL from Staging ? Dimension ? Fact
     6. Data validation & row count verification
   ============================================================ */


-- ============================================================
-- SECTION 1: DATABASE SETUP
-- ============================================================



USE supplychainproject;
GO


-- ============================================================
-- SECTION 2: STAGING TABLES (Raw Layer)
-- Purpose: Land raw CSV data before transformation
-- ============================================================

-- Drop staging tables if they already exist (for re-runnability)
IF OBJECT_ID('Staging_Production',     'U') IS NOT NULL DROP TABLE Staging_Production;
IF OBJECT_ID('Staging_Inventory',      'U') IS NOT NULL DROP TABLE Staging_Inventory;
IF OBJECT_ID('Staging_Logistics',      'U') IS NOT NULL DROP TABLE Staging_Logistics;
IF OBJECT_ID('Staging_SalesForecast',  'U') IS NOT NULL DROP TABLE Staging_SalesForecast;
IF OBJECT_ID('Staging_PurchaseOrders', 'U') IS NOT NULL DROP TABLE Staging_PurchaseOrders;
IF OBJECT_ID('Staging_Suppliers',      'U') IS NOT NULL DROP TABLE Staging_Suppliers;
IF OBJECT_ID('Staging_Calendar',       'U') IS NOT NULL DROP TABLE Staging_Calendar;
GO

CREATE TABLE Staging_Calendar (
    date         DATE,
    year         INT,
    quarter      INT,
    month        INT,
    week         INT,
    day          INT,
    day_of_week  VARCHAR(20)
);

CREATE TABLE Staging_Suppliers (
    supplier_id    VARCHAR(10),
    supplier_name  VARCHAR(100),
    location       VARCHAR(100),
    rating         DECIMAL(3,2)
);

CREATE TABLE Staging_PurchaseOrders (
    purchase_order_id       VARCHAR(10),
    order_date              DATE,
    sku                     VARCHAR(10),
    supplier_id             VARCHAR(10),
    quantity                INT,
    promised_delivery_date  DATE,
    actual_delivery_date    DATE
);

CREATE TABLE Staging_SalesForecast (
    date               DATE,
    sku                VARCHAR(10),
    historical_demand  INT,
    forecasted_demand  INT
);

CREATE TABLE Staging_Logistics (
    shipment_id        VARCHAR(10),
    purchase_order_id  VARCHAR(10),
    transport_mode     VARCHAR(20),
    shipment_cost      DECIMAL(10,2),
    transit_delay_days INT
);

CREATE TABLE Staging_Inventory (
    sku            VARCHAR(10),
    warehouse_id   VARCHAR(10),
    supplier_id    VARCHAR(10),
    current_stock  INT,
    reorder_level  INT
);

CREATE TABLE Staging_Production (
    production_id    VARCHAR(10),
    date             DATE,
    sku              VARCHAR(10),
    output_quantity  INT,
    downtime_hours   DECIMAL(4,2),
    downtime_reason  VARCHAR(50)
);
GO

PRINT 'All staging tables created successfully.';
GO


-- ============================================================
-- SECTION 3: BULK INSERT — Load CSV Files into Staging
-- NOTE: Update file paths to match your local environment
-- ============================================================

BULK INSERT Staging_Calendar
FROM 'C:\Users\abhis\OneDrive\Documents\SupplyChainData\calendar.csv'
WITH (FIRSTROW = 2, FIELDTERMINATOR = ',', ROWTERMINATOR = '0x0a', TABLOCK);

BULK INSERT Staging_Suppliers
FROM 'C:\Users\abhis\OneDrive\Documents\SupplyChainData\suppliers.csv'
WITH (FIRSTROW = 2, FIELDTERMINATOR = ',', ROWTERMINATOR = '0x0a', TABLOCK);

BULK INSERT Staging_PurchaseOrders
FROM 'C:\Users\abhis\OneDrive\Documents\SupplyChainData\purchase_orders.csv'
WITH (FIRSTROW = 2, FIELDTERMINATOR = ',', ROWTERMINATOR = '0x0a', TABLOCK);

BULK INSERT Staging_SalesForecast
FROM 'C:\Users\abhis\OneDrive\Documents\SupplyChainData\sales_forecast.csv'
WITH (FIRSTROW = 2, FIELDTERMINATOR = ',', ROWTERMINATOR = '0x0a', TABLOCK);

BULK INSERT Staging_Logistics
FROM 'C:\Users\abhis\OneDrive\Documents\SupplyChainData\logistics.csv'
WITH (FIRSTROW = 2, FIELDTERMINATOR = ',', ROWTERMINATOR = '0x0a', TABLOCK);

BULK INSERT Staging_Inventory
FROM 'C:\Users\abhis\OneDrive\Documents\SupplyChainData\inventory.csv'
WITH (FIRSTROW = 2, FIELDTERMINATOR = ',', ROWTERMINATOR = '0x0a', TABLOCK);

BULK INSERT Staging_Production
FROM 'C:\Users\abhis\OneDrive\Documents\SupplyChainData\production.csv'
WITH (FIRSTROW = 2, FIELDTERMINATOR = ',', ROWTERMINATOR = '0x0a', TABLOCK);

GO
PRINT 'All CSV files loaded into staging tables.';
GO

-- Staging Row Count Verification
SELECT 'Staging_Calendar'       AS TableName, COUNT(*)             FROM Staging_Calendar       UNION ALL
SELECT 'Staging_Suppliers',                   COUNT(*)             FROM Staging_Suppliers       UNION ALL
SELECT 'Staging_PurchaseOrders',              COUNT(*)             FROM Staging_PurchaseOrders  UNION ALL
SELECT 'Staging_SalesForecast',               COUNT(*)             FROM Staging_SalesForecast   UNION ALL
SELECT 'Staging_Logistics',                   COUNT(*)             FROM Staging_Logistics        UNION ALL
SELECT 'Staging_Inventory',                   COUNT(*)             FROM Staging_Inventory        UNION ALL
SELECT 'Staging_Production',                  COUNT(*)             FROM Staging_Production;
-- Expected: 2192, 10, 800, 2000, 700, 120, 1200
GO


-- ============================================================
-- SECTION 4: DIMENSION TABLES (Star Schema)
-- ============================================================

IF OBJECT_ID('FactSalesForecast',  'U') IS NOT NULL DROP TABLE FactSalesForecast;
IF OBJECT_ID('FactProduction',     'U') IS NOT NULL DROP TABLE FactProduction;
IF OBJECT_ID('FactInventory',      'U') IS NOT NULL DROP TABLE FactInventory;
IF OBJECT_ID('FactShipments',      'U') IS NOT NULL DROP TABLE FactShipments;
IF OBJECT_ID('FactPurchaseOrders', 'U') IS NOT NULL DROP TABLE FactPurchaseOrders;
IF OBJECT_ID('DimDowntimeReason',  'U') IS NOT NULL DROP TABLE DimDowntimeReason;
IF OBJECT_ID('DimTransportMode',   'U') IS NOT NULL DROP TABLE DimTransportMode;
IF OBJECT_ID('DimWarehouse',       'U') IS NOT NULL DROP TABLE DimWarehouse;
IF OBJECT_ID('DimSKU',             'U') IS NOT NULL DROP TABLE DimSKU;
IF OBJECT_ID('DimSupplier',        'U') IS NOT NULL DROP TABLE DimSupplier;
IF OBJECT_ID('DimDate',            'U') IS NOT NULL DROP TABLE DimDate;
GO

-- DimDate: Full date dimension from calendar data
CREATE TABLE DimDate (
    DateKey     INT IDENTITY(1,1) PRIMARY KEY,
    Date        DATE        NOT NULL UNIQUE,
    Year        INT         NOT NULL,
    Quarter     INT         NOT NULL,
    Month       INT         NOT NULL,
    Week        INT         NOT NULL,
    Day         INT         NOT NULL,
    DayOfWeek   VARCHAR(20) NOT NULL
);

-- DimSupplier: Supplier master data
CREATE TABLE DimSupplier (
    SupplierKey   INT IDENTITY(1,1) PRIMARY KEY,
    SupplierID    VARCHAR(10)  NOT NULL UNIQUE,
    SupplierName  VARCHAR(100) NOT NULL,
    Location      VARCHAR(100),
    Rating        DECIMAL(3,2)
);

-- DimSKU: Product/SKU master
CREATE TABLE DimSKU (
    SKUKey  INT IDENTITY(1,1) PRIMARY KEY,
    SKU     VARCHAR(10) NOT NULL UNIQUE
);

-- DimWarehouse: Warehouse master (4 warehouses: WH01–WH04)
CREATE TABLE DimWarehouse (
    WarehouseKey  INT IDENTITY(1,1) PRIMARY KEY,
    WarehouseID   VARCHAR(10) NOT NULL UNIQUE
);

-- DimTransportMode: Logistics transport types (Air, Sea, Road, Rail)
CREATE TABLE DimTransportMode (
    TransportModeKey  INT IDENTITY(1,1) PRIMARY KEY,
    TransportMode     VARCHAR(20) NOT NULL UNIQUE
);

-- DimDowntimeReason: Production downtime cause classification
CREATE TABLE DimDowntimeReason (
    ReasonKey      INT IDENTITY(1,1) PRIMARY KEY,
    DowntimeReason VARCHAR(50) NULL
);
GO

PRINT 'All dimension tables created successfully.';
GO


-- ============================================================
-- SECTION 5: FACT TABLES
-- ============================================================

-- FactPurchaseOrders: Procurement transactions with delay KPI
CREATE TABLE FactPurchaseOrders (
    POKey             INT IDENTITY(1,1) PRIMARY KEY,
    PurchaseOrderID   VARCHAR(10)  NOT NULL,
    OrderDateKey      INT          NOT NULL REFERENCES DimDate(DateKey),
    SKUKey            INT          NOT NULL REFERENCES DimSKU(SKUKey),
    SupplierKey       INT          NOT NULL REFERENCES DimSupplier(SupplierKey),
    Quantity          INT          NOT NULL,
    PromisedDate      DATE,
    ActualDate        DATE,
    DelayDays         INT,           -- Negative = early, 0 = on-time, Positive = late
    IsLateDelivery    BIT           -- 1 = Late, 0 = On-Time or Early
);

-- FactShipments: Logistics cost and transit performance
CREATE TABLE FactShipments (
    ShipmentKey        INT IDENTITY(1,1) PRIMARY KEY,
    ShipmentID         VARCHAR(10)  NOT NULL,
    PurchaseOrderID    VARCHAR(10),
    TransportModeKey   INT          NOT NULL REFERENCES DimTransportMode(TransportModeKey),
    ShipmentCost       DECIMAL(10,2),
    TransitDelayDays   INT
);

-- FactInventory: SKU-level stock positions by warehouse
CREATE TABLE FactInventory (
    InventoryKey   INT IDENTITY(1,1) PRIMARY KEY,
    SKUKey         INT NOT NULL REFERENCES DimSKU(SKUKey),
    WarehouseKey   INT NOT NULL REFERENCES DimWarehouse(WarehouseKey),
    SupplierKey    INT NOT NULL REFERENCES DimSupplier(SupplierKey),
    CurrentStock   INT,
    ReorderLevel   INT,
    StockStatus    VARCHAR(20)  -- 'Critical', 'Low', 'Adequate'
);

-- FactProduction: Daily production output and downtime
CREATE TABLE FactProduction (
    ProductionKey    INT IDENTITY(1,1) PRIMARY KEY,
    ProductionID     VARCHAR(10),
    ProductionDateKey INT          NOT NULL REFERENCES DimDate(DateKey),
    SKUKey           INT          NOT NULL REFERENCES DimSKU(SKUKey),
    OutputQuantity   INT,
    DowntimeHours    DECIMAL(4,2),
    ReasonKey        INT          REFERENCES DimDowntimeReason(ReasonKey)
);

-- FactSalesForecast: Historical vs forecasted demand
CREATE TABLE FactSalesForecast (
    ForecastKey       INT IDENTITY(1,1) PRIMARY KEY,
    ForecastDateKey   INT NOT NULL REFERENCES DimDate(DateKey),
    SKUKey            INT NOT NULL REFERENCES DimSKU(SKUKey),
    HistoricalDemand  INT,
    ForecastedDemand  INT,
    ForecastVariance  INT  -- ForecastedDemand - HistoricalDemand
);
GO

PRINT 'All fact tables created successfully.';
GO


-- ============================================================
-- SECTION 6: POPULATE DIMENSION TABLES
-- ============================================================

-- DimDate
INSERT INTO DimDate (Date, Year, Quarter, Month, Week, Day, DayOfWeek)
SELECT date, year, quarter, month, week, day, day_of_week
FROM Staging_Calendar;

-- DimSupplier
INSERT INTO DimSupplier (SupplierID, SupplierName, Location, Rating)
SELECT supplier_id, supplier_name, location, rating
FROM Staging_Suppliers;

-- DimSKU (union across all source tables to capture all 30 SKUs)
INSERT INTO DimSKU (SKU)
SELECT DISTINCT sku FROM Staging_PurchaseOrders  UNION
SELECT DISTINCT sku FROM Staging_SalesForecast   UNION
SELECT DISTINCT sku FROM Staging_Inventory       UNION
SELECT DISTINCT sku FROM Staging_Production
ORDER BY sku;

-- DimWarehouse
INSERT INTO DimWarehouse (WarehouseID)
SELECT DISTINCT warehouse_id FROM Staging_Inventory ORDER BY warehouse_id;

-- DimTransportMode (Air, Rail, Road, Sea)
INSERT INTO DimTransportMode (TransportMode)
SELECT DISTINCT transport_mode FROM Staging_Logistics ORDER BY transport_mode;

-- DimDowntimeReason (includes NULL mapped as 'None')
INSERT INTO DimDowntimeReason (DowntimeReason)
SELECT DISTINCT downtime_reason FROM Staging_Production ORDER BY downtime_reason;

GO
PRINT 'All dimension tables populated.';
GO

-- Dimension Validation
SELECT 'DimDate'          AS DimensionTable, COUNT(*)             FROM DimDate          UNION ALL
SELECT 'DimSupplier',                        COUNT(*)             FROM DimSupplier       UNION ALL
SELECT 'DimSKU',                             COUNT(*)             FROM DimSKU            UNION ALL
SELECT 'DimWarehouse',                       COUNT(*)             FROM DimWarehouse      UNION ALL
SELECT 'DimTransportMode',                   COUNT(*)             FROM DimTransportMode  UNION ALL
SELECT 'DimDowntimeReason',                  COUNT(*)             FROM DimDowntimeReason;
-- Expected: 2192, 10, 30, 4, 4, 5
GO


-- ============================================================
-- SECTION 7: POPULATE FACT TABLES
-- ============================================================

-- FactPurchaseOrders
-- Includes DelayDays and IsLateDelivery flag for supplier KPI analysis
INSERT INTO FactPurchaseOrders (
    PurchaseOrderID, OrderDateKey, SKUKey, SupplierKey,
    Quantity, PromisedDate, ActualDate, DelayDays, IsLateDelivery
)
SELECT
    po.purchase_order_id,
    dd.DateKey,
    sk.SKUKey,
    sup.SupplierKey,
    po.quantity,
    po.promised_delivery_date,
    po.actual_delivery_date,
    DATEDIFF(DAY, po.promised_delivery_date, po.actual_delivery_date) AS DelayDays,
    CASE 
        WHEN DATEDIFF(DAY, po.promised_delivery_date, po.actual_delivery_date) > 0 
        THEN 1 ELSE 0 
    END AS IsLateDelivery
FROM Staging_PurchaseOrders po
INNER JOIN DimDate     dd  ON po.order_date   = dd.Date
INNER JOIN DimSKU      sk  ON po.sku          = sk.SKU
INNER JOIN DimSupplier sup ON po.supplier_id  = sup.SupplierID;

-- FactShipments
INSERT INTO FactShipments (ShipmentID, PurchaseOrderID, TransportModeKey, ShipmentCost, TransitDelayDays)
SELECT
    sh.shipment_id,
    sh.purchase_order_id,
    tm.TransportModeKey,
    sh.shipment_cost,
    sh.transit_delay_days
FROM Staging_Logistics sh
INNER JOIN DimTransportMode tm ON sh.transport_mode = tm.TransportMode;

-- FactInventory
-- Includes StockStatus derived flag for alerting
INSERT INTO FactInventory (SKUKey, WarehouseKey, SupplierKey, CurrentStock, ReorderLevel, StockStatus)
SELECT
    sk.SKUKey,
    wh.WarehouseKey,
    sup.SupplierKey,
    inv.current_stock,
    inv.reorder_level,
    CASE
        WHEN inv.current_stock = 0                              THEN 'Critical'
        WHEN inv.current_stock <= inv.reorder_level             THEN 'Low'
        ELSE                                                         'Adequate'
    END AS StockStatus
FROM Staging_Inventory inv
INNER JOIN DimSKU       sk  ON inv.sku          = sk.SKU
INNER JOIN DimWarehouse wh  ON inv.warehouse_id = wh.WarehouseID
INNER JOIN DimSupplier  sup ON inv.supplier_id  = sup.SupplierID;

-- FactProduction
INSERT INTO FactProduction (
    ProductionID, ProductionDateKey, SKUKey,
    OutputQuantity, DowntimeHours, ReasonKey
)
SELECT
    pr.production_id,
    dd.DateKey,
    sk.SKUKey,
    pr.output_quantity,
    pr.downtime_hours,
    dr.ReasonKey
FROM Staging_Production pr
INNER JOIN DimDate          dd ON pr.date            = dd.Date
INNER JOIN DimSKU           sk ON pr.sku             = sk.SKU
LEFT  JOIN DimDowntimeReason dr ON pr.downtime_reason = dr.DowntimeReason;

-- FactSalesForecast
-- Includes ForecastVariance = Forecasted - Historical (positive = over-forecast)
INSERT INTO FactSalesForecast (ForecastDateKey, SKUKey, HistoricalDemand, ForecastedDemand, ForecastVariance)
SELECT
    dd.DateKey,
    sk.SKUKey,
    sf.historical_demand,
    sf.forecasted_demand,
    (sf.forecasted_demand - sf.historical_demand) AS ForecastVariance
FROM Staging_SalesForecast sf
INNER JOIN DimDate dd ON sf.date = dd.Date
INNER JOIN DimSKU  sk ON sf.sku  = sk.SKU;

GO
PRINT 'All fact tables populated.';
GO


-- ============================================================
-- SECTION 8: DATA VALIDATION & QUALITY CHECKS
-- ============================================================

-- 8.1 Fact Table Row Counts
SELECT 'FactPurchaseOrders' AS FactTable, COUNT(*)              FROM FactPurchaseOrders  UNION ALL
SELECT 'FactShipments',                   COUNT(*)             FROM FactShipments        UNION ALL
SELECT 'FactInventory',                   COUNT(*)             FROM FactInventory         UNION ALL
SELECT 'FactProduction',                  COUNT(*)             FROM FactProduction        UNION ALL
SELECT 'FactSalesForecast',               COUNT(*)             FROM FactSalesForecast;
-- Expected: 800, 700, 120, 1200, 2000

-- 8.2 Supplier Delivery Performance Summary
SELECT
    COUNT(*)                                                    AS TotalOrders,
    SUM(CASE WHEN IsLateDelivery = 1 THEN 1 ELSE 0 END)        AS LateOrders,
    SUM(CASE WHEN IsLateDelivery = 0 THEN 1 ELSE 0 END)        AS OnTimeOrders,
    CAST(
        SUM(CASE WHEN IsLateDelivery = 1 THEN 1 ELSE 0 END) * 100.0
        / COUNT(*) AS DECIMAL(5,2)
    )                                                           AS LateDeliveryPct,
    AVG(CAST(DelayDays AS DECIMAL(6,2)))                        AS AvgDelayDays,
    MIN(DelayDays)                                              AS MinDelayDays,
    MAX(DelayDays)                                              AS MaxDelayDays
FROM FactPurchaseOrders;

-- 8.3 Inventory Stock Status Distribution
SELECT
    StockStatus,
    COUNT(*) AS SKUWarehouseCount,
    CAST(COUNT(*) * 100.0 / SUM(COUNT(*)) OVER() AS DECIMAL(5,2)) AS Pct
FROM FactInventory
GROUP BY StockStatus
ORDER BY SKUWarehouseCount DESC;

-- 8.4 Production Downtime Summary
SELECT
    dr.DowntimeReason,
    COUNT(*)                                AS Incidents,
    SUM(fp.DowntimeHours)                   AS TotalDowntimeHours,
    AVG(fp.DowntimeHours)                   AS AvgDowntimeHours
FROM FactProduction fp
LEFT JOIN DimDowntimeReason dr ON fp.ReasonKey = dr.ReasonKey
GROUP BY dr.DowntimeReason
ORDER BY TotalDowntimeHours DESC;

-- 8.5 Logistics Cost by Transport Mode
SELECT
    tm.TransportMode,
    COUNT(*)                                AS Shipments,
    SUM(fs.ShipmentCost)                    AS TotalCost,
    AVG(fs.ShipmentCost)                    AS AvgCostPerShipment,
    AVG(CAST(fs.TransitDelayDays AS DECIMAL(6,2))) AS AvgTransitDelay
FROM FactShipments fs
INNER JOIN DimTransportMode tm ON fs.TransportModeKey = tm.TransportModeKey
GROUP BY tm.TransportMode
ORDER BY TotalCost DESC;

-- 8.6 Forecast Accuracy Check
SELECT
    COUNT(*)                                                 AS TotalRecords,
    AVG(ABS(ForecastVariance))                               AS AvgAbsVariance,
    SUM(CASE WHEN ForecastVariance > 0 THEN 1 ELSE 0 END)   AS OverForecastCount,
    SUM(CASE WHEN ForecastVariance < 0 THEN 1 ELSE 0 END)   AS UnderForecastCount,
    SUM(CASE WHEN ForecastVariance = 0 THEN 1 ELSE 0 END)   AS ExactForecastCount
FROM FactSalesForecast;

GO
PRINT '========================================';
PRINT 'Phase 1: Database Design & Data Loading';
PRINT 'Status  : COMPLETED SUCCESSFULLY';
PRINT '========================================';
GO
