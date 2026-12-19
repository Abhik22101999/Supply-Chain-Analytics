/* ============================================================
   PROJECT    : Supply Chain & Manufacturing Analytics Platform
   PHASE      : Phase 2 — ETL & Data Transformation
   PREPARED BY: Abhishek Kumar
   TOOL       : Microsoft SQL Server
   DATE       : April 2026
   ============================================================
   WHAT THIS SCRIPT DOES (Step by Step):
   
   STEP 1  : Data Quality Audit       — find issues before touching data
   STEP 2  : Data Cleaning            — fix nulls, trim whitespace, standardize
   STEP 3  : Load Dimension Tables    — populate DimDate, DimSupplier, etc.
   STEP 4  : Load Fact Tables         — ETL from staging into warehouse
   STEP 5  : Derive KPI Views         — 6 core supply chain KPIs as SQL views
   STEP 6  : Validation & Reconcile   — confirm row counts match staging
   ============================================================ */

-- FIX 1: Use the CORRECT database name (same as Phase 1)
USE supplychainproject;
GO


-- ============================================================
-- STEP 1: DATA QUALITY AUDIT
-- Run first. Do not skip. Understand your data before loading.
-- ============================================================

PRINT '============================';
PRINT 'STEP 1: Data Quality Audit';
PRINT '============================';

-- 1A. Row counts from all staging tables
SELECT 'Staging_Calendar'       AS TableName, COUNT(*) AS Rows FROM Staging_Calendar      UNION ALL
SELECT 'Staging_Suppliers',                   COUNT(*)         FROM Staging_Suppliers      UNION ALL
SELECT 'Staging_PurchaseOrders',              COUNT(*)         FROM Staging_PurchaseOrders UNION ALL
SELECT 'Staging_SalesForecast',               COUNT(*)         FROM Staging_SalesForecast  UNION ALL
SELECT 'Staging_Logistics',                   COUNT(*)         FROM Staging_Logistics       UNION ALL
SELECT 'Staging_Inventory',                   COUNT(*)         FROM Staging_Inventory       UNION ALL
SELECT 'Staging_Production',                  COUNT(*)         FROM Staging_Production;
-- Expected: 2192, 10, 800, 2000, 700, 120, 1200

-- 1B. Null / blank checks
SELECT 'PurchaseOrders - NULL actual_delivery_date' AS Check_Name,
       COUNT(*) AS IssueCount
FROM Staging_PurchaseOrders
WHERE actual_delivery_date IS NULL
UNION ALL
SELECT 'PurchaseOrders - NULL promised_delivery_date',
       COUNT(*)
FROM Staging_PurchaseOrders
WHERE promised_delivery_date IS NULL
UNION ALL
SELECT 'Logistics - Zero or NULL shipment_cost',
       COUNT(*)
FROM Staging_Logistics
WHERE shipment_cost IS NULL OR shipment_cost <= 0
UNION ALL
SELECT 'Production - NULL or negative output_quantity',
       COUNT(*)
FROM Staging_Production
WHERE output_quantity IS NULL OR output_quantity < 0
UNION ALL
SELECT 'Inventory - Negative current_stock',
       COUNT(*)
FROM Staging_Inventory
WHERE current_stock < 0
UNION ALL
SELECT 'Suppliers - NULL rating',
       COUNT(*)
FROM Staging_Suppliers
WHERE rating IS NULL;
-- Expected: all 0 rows (clean dataset)

-- 1C. Delivery delay range check
-- Data shows: min = -2 days (early), max = 9 days (late)
SELECT
    MIN(DATEDIFF(DAY, promised_delivery_date, actual_delivery_date)) AS MinDelayDays,
    MAX(DATEDIFF(DAY, promised_delivery_date, actual_delivery_date)) AS MaxDelayDays,
    AVG(CAST(DATEDIFF(DAY, promised_delivery_date, actual_delivery_date) AS DECIMAL(6,2))) AS AvgDelayDays,
    SUM(CASE WHEN DATEDIFF(DAY, promised_delivery_date, actual_delivery_date) > 0 THEN 1 ELSE 0 END) AS LateOrders,
    SUM(CASE WHEN DATEDIFF(DAY, promised_delivery_date, actual_delivery_date) <= 0 THEN 1 ELSE 0 END) AS OnTimeOrEarlyOrders
FROM Staging_PurchaseOrders;

-- 1D. Distinct downtime reasons (to verify correct values)
SELECT DISTINCT downtime_reason, COUNT(*) AS Count
FROM Staging_Production
GROUP BY downtime_reason
ORDER BY Count DESC;
-- Expected: None, Maintenance, Labor Issue, Material Shortage, Machine Failure

-- 1E. Distinct transport modes
SELECT DISTINCT transport_mode FROM Staging_Logistics;
-- Expected: Air, Rail, Road, Sea

-- 1F. Inventory: SKU-Warehouse combos at or below reorder level
SELECT sku, warehouse_id, current_stock, reorder_level
FROM Staging_Inventory
WHERE current_stock <= reorder_level
ORDER BY current_stock ASC;

GO
PRINT 'STEP 1 Complete: Data Quality Audit done.';
GO


-- ============================================================
-- STEP 2: DATA CLEANING & STANDARDIZATION
-- Fix all issues found in Step 1 before loading into warehouse
-- ============================================================

PRINT '============================';
PRINT 'STEP 2: Data Cleaning';
PRINT '============================';

-- 2A. Trim whitespace from Staging_Suppliers
UPDATE Staging_Suppliers
SET supplier_name = LTRIM(RTRIM(supplier_name)),
    location      = LTRIM(RTRIM(location));

PRINT '2A Done: Supplier names and locations trimmed.';

-- 2B. Standardize transport_mode to Title Case
--     e.g. 'road' -> 'Road', 'AIR' -> 'Air'
UPDATE Staging_Logistics
SET transport_mode =
    UPPER(LEFT(LTRIM(RTRIM(transport_mode)), 1)) +
    LOWER(SUBSTRING(LTRIM(RTRIM(transport_mode)), 2, LEN(transport_mode)));

PRINT '2B Done: Transport modes standardized to Title Case.';

-- 2C. Replace 'None' downtime reason with 'No Downtime'
--     'None' in the data means the machine ran fine — label it clearly
UPDATE Staging_Production
SET downtime_reason = 'No Downtime'
WHERE LTRIM(RTRIM(downtime_reason)) = 'None'
   OR downtime_reason IS NULL
   OR LTRIM(RTRIM(downtime_reason)) = '';

PRINT '2C Done: Downtime reason None replaced with No Downtime.';

-- 2D. Remove duplicate shipment records (keep first occurrence)
WITH CTE_Duplicates AS (
    SELECT *,
           ROW_NUMBER() OVER (PARTITION BY shipment_id ORDER BY shipment_id) AS rn
    FROM Staging_Logistics
)
DELETE FROM CTE_Duplicates WHERE rn > 1;

PRINT '2D Done: Duplicate shipment records removed.';

-- 2E. Verify no orphan supplier_ids in purchase orders
SELECT po.purchase_order_id, po.supplier_id AS OrphanSupplierID
FROM Staging_PurchaseOrders po
LEFT JOIN Staging_Suppliers s ON po.supplier_id = s.supplier_id
WHERE s.supplier_id IS NULL;
-- Expected: 0 rows

GO
PRINT 'STEP 2 Complete: All cleaning done.';
GO


-- ============================================================
-- STEP 3: LOAD DIMENSION TABLES
-- Clear and reload all dimension tables from cleaned staging
-- ============================================================

PRINT '============================';
PRINT 'STEP 3: Load Dimension Tables';
PRINT '============================';

-- Clear fact tables first (FK dependency order)
DELETE FROM FactSalesForecast;
DELETE FROM FactProduction;
DELETE FROM FactInventory;
DELETE FROM FactShipments;
DELETE FROM FactPurchaseOrders;

-- Clear dimension tables
DELETE FROM DimDowntimeReason;
DELETE FROM DimTransportMode;
DELETE FROM DimWarehouse;
DELETE FROM DimSKU;
DELETE FROM DimSupplier;
DELETE FROM DimDate;

-- Reset identity counters
DBCC CHECKIDENT ('DimDate',           RESEED, 0);
DBCC CHECKIDENT ('DimSupplier',       RESEED, 0);
DBCC CHECKIDENT ('DimSKU',            RESEED, 0);
DBCC CHECKIDENT ('DimWarehouse',      RESEED, 0);
DBCC CHECKIDENT ('DimTransportMode',  RESEED, 0);
DBCC CHECKIDENT ('DimDowntimeReason', RESEED, 0);
GO

-- 3A. DimDate — full calendar 2019-2024
INSERT INTO DimDate (Date, Year, Quarter, Month, Week, Day, DayOfWeek)
SELECT date, year, quarter, month, week, day, day_of_week
FROM Staging_Calendar;
PRINT '3A Done: DimDate loaded — ' + CAST(@@ROWCOUNT AS VARCHAR) + ' rows.';

-- 3B. DimSupplier — 10 suppliers
INSERT INTO DimSupplier (SupplierID, SupplierName, Location, Rating)
SELECT supplier_id,
       LTRIM(RTRIM(supplier_name)),
       LTRIM(RTRIM(location)),
       rating
FROM Staging_Suppliers;
PRINT '3B Done: DimSupplier loaded — ' + CAST(@@ROWCOUNT AS VARCHAR) + ' rows.';

-- 3C. DimSKU — 30 unique SKUs across all source tables
INSERT INTO DimSKU (SKU)
SELECT DISTINCT sku FROM Staging_PurchaseOrders  UNION
SELECT DISTINCT sku FROM Staging_SalesForecast   UNION
SELECT DISTINCT sku FROM Staging_Inventory       UNION
SELECT DISTINCT sku FROM Staging_Production
ORDER BY sku;
PRINT '3C Done: DimSKU loaded — ' + CAST(@@ROWCOUNT AS VARCHAR) + ' rows.';

-- 3D. DimWarehouse — 4 warehouses (WH01-WH04)
INSERT INTO DimWarehouse (WarehouseID)
SELECT DISTINCT warehouse_id
FROM Staging_Inventory
ORDER BY warehouse_id;
PRINT '3D Done: DimWarehouse loaded — ' + CAST(@@ROWCOUNT AS VARCHAR) + ' rows.';

-- 3E. DimTransportMode — 4 modes (Air, Rail, Road, Sea)
INSERT INTO DimTransportMode (TransportMode)
SELECT DISTINCT transport_mode
FROM Staging_Logistics
ORDER BY transport_mode;
PRINT '3E Done: DimTransportMode loaded — ' + CAST(@@ROWCOUNT AS VARCHAR) + ' rows.';

-- 3F. DimDowntimeReason — 5 reasons (after cleaning)
INSERT INTO DimDowntimeReason (DowntimeReason)
SELECT DISTINCT downtime_reason
FROM Staging_Production
ORDER BY downtime_reason;
PRINT '3F Done: DimDowntimeReason loaded — ' + CAST(@@ROWCOUNT AS VARCHAR) + ' rows.';

GO
PRINT 'STEP 3 Complete: All dimension tables loaded.';
GO


-- ============================================================
-- STEP 4: LOAD FACT TABLES
-- ETL: Transform staging data and load into warehouse fact tables
-- This is the CORE of Phase 2
-- ============================================================

PRINT '============================';
PRINT 'STEP 4: Load Fact Tables';
PRINT '============================';

-- -------------------------------------------------------
-- 4A. FactPurchaseOrders
-- Key derived columns:
--   DelayDays      = actual - promised (negative=early, positive=late)
--   IsLateDelivery = 1 if late, 0 if on-time or early
-- -------------------------------------------------------
INSERT INTO FactPurchaseOrders (
    PurchaseOrderID,
    OrderDateKey,
    SKUKey,
    SupplierKey,
    Quantity,
    PromisedDate,
    ActualDate,
    DelayDays,
    IsLateDelivery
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
        WHEN DATEDIFF(DAY, po.promised_delivery_date,
                          po.actual_delivery_date) > 0 THEN 1
        ELSE 0
    END AS IsLateDelivery
FROM Staging_PurchaseOrders po
INNER JOIN DimDate     dd  ON po.order_date  = dd.Date
INNER JOIN DimSKU      sk  ON po.sku         = sk.SKU
INNER JOIN DimSupplier sup ON po.supplier_id = sup.SupplierID;

PRINT '4A Done: FactPurchaseOrders loaded — ' + CAST(@@ROWCOUNT AS VARCHAR) + ' rows.';
GO

-- -------------------------------------------------------
-- 4B. FactShipments
-- -------------------------------------------------------
INSERT INTO FactShipments (
    ShipmentID,
    PurchaseOrderID,
    TransportModeKey,
    ShipmentCost,
    TransitDelayDays
)
SELECT
    sh.shipment_id,
    sh.purchase_order_id,
    tm.TransportModeKey,
    sh.shipment_cost,
    sh.transit_delay_days
FROM Staging_Logistics sh
INNER JOIN DimTransportMode tm ON sh.transport_mode = tm.TransportMode;

PRINT '4B Done: FactShipments loaded — ' + CAST(@@ROWCOUNT AS VARCHAR) + ' rows.';
GO

-- -------------------------------------------------------
-- 4C. FactInventory
-- Key derived column:
--   StockStatus = Critical / Low / Adequate
-- -------------------------------------------------------
INSERT INTO FactInventory (
    SKUKey,
    WarehouseKey,
    SupplierKey,
    CurrentStock,
    ReorderLevel,
    StockStatus
)
SELECT
    sk.SKUKey,
    wh.WarehouseKey,
    sup.SupplierKey,
    inv.current_stock,
    inv.reorder_level,
    CASE
        WHEN inv.current_stock = 0                          THEN 'Critical'
        WHEN inv.current_stock <= inv.reorder_level         THEN 'Low'
        ELSE                                                     'Adequate'
    END AS StockStatus
FROM Staging_Inventory inv
INNER JOIN DimSKU       sk  ON inv.sku          = sk.SKU
INNER JOIN DimWarehouse wh  ON inv.warehouse_id = wh.WarehouseID
INNER JOIN DimSupplier  sup ON inv.supplier_id  = sup.SupplierID;

PRINT '4C Done: FactInventory loaded — ' + CAST(@@ROWCOUNT AS VARCHAR) + ' rows.';
GO

-- -------------------------------------------------------
-- 4D. FactProduction
-- LEFT JOIN on DimDowntimeReason so records with
-- no downtime are still included
-- -------------------------------------------------------
INSERT INTO FactProduction (
    ProductionID,
    ProductionDateKey,
    SKUKey,
    OutputQuantity,
    DowntimeHours,
    ReasonKey
)
SELECT
    pr.production_id,
    dd.DateKey,
    sk.SKUKey,
    pr.output_quantity,
    pr.downtime_hours,
    dr.ReasonKey
FROM Staging_Production pr
INNER JOIN DimDate            dd ON pr.date            = dd.Date
INNER JOIN DimSKU             sk ON pr.sku             = sk.SKU
LEFT  JOIN DimDowntimeReason  dr ON pr.downtime_reason = dr.DowntimeReason;

PRINT '4D Done: FactProduction loaded — ' + CAST(@@ROWCOUNT AS VARCHAR) + ' rows.';
GO

-- -------------------------------------------------------
-- 4E. FactSalesForecast
-- Key derived column:
--   ForecastVariance = Forecasted - Historical
--   Positive = over-forecast | Negative = under-forecast
-- -------------------------------------------------------
INSERT INTO FactSalesForecast (
    ForecastDateKey,
    SKUKey,
    HistoricalDemand,
    ForecastedDemand,
    ForecastVariance
)
SELECT
    dd.DateKey,
    sk.SKUKey,
    sf.historical_demand,
    sf.forecasted_demand,
    (sf.forecasted_demand - sf.historical_demand) AS ForecastVariance
FROM Staging_SalesForecast sf
INNER JOIN DimDate dd ON sf.date = dd.Date
INNER JOIN DimSKU  sk ON sf.sku  = sk.SKU;

PRINT '4E Done: FactSalesForecast loaded — ' + CAST(@@ROWCOUNT AS VARCHAR) + ' rows.';
GO

PRINT 'STEP 4 Complete: All fact tables loaded.';
GO


-- ============================================================
-- STEP 5: KPI VIEWS
-- 6 core supply chain KPIs as reusable SQL views
-- These feed directly into Phase 4 Power BI dashboards
-- ============================================================

PRINT '============================';
PRINT 'STEP 5: KPI Views';
PRINT '============================';

-- -------------------------------------------------------
-- KPI 1: SUPPLIER ON-TIME DELIVERY %
-- Formula : (On-Time Orders / Total Orders) x 100
-- Good    : >= 85%   |   Our data: ~27% (critical issue)
-- -------------------------------------------------------
CREATE OR ALTER VIEW vw_KPI_OnTimeDelivery AS
SELECT
    s.SupplierID,
    s.SupplierName,
    s.Location,
    s.Rating                                                            AS SupplierRating,
    COUNT(po.POKey)                                                     AS TotalOrders,
    SUM(CASE WHEN po.IsLateDelivery = 0 THEN 1 ELSE 0 END)             AS OnTimeOrders,
    SUM(CASE WHEN po.IsLateDelivery = 1 THEN 1 ELSE 0 END)             AS LateOrders,
    CAST(
        SUM(CASE WHEN po.IsLateDelivery = 0 THEN 1 ELSE 0 END) * 100.0
        / COUNT(po.POKey)
    AS DECIMAL(5,2))                                                    AS OnTimeDeliveryPct,
    AVG(CAST(po.DelayDays AS DECIMAL(6,2)))                             AS AvgDelayDays
FROM FactPurchaseOrders po
INNER JOIN DimSupplier s ON po.SupplierKey = s.SupplierKey
GROUP BY s.SupplierID, s.SupplierName, s.Location, s.Rating;
GO
SELECT * FROM vw_KPI_OnTimeDelivery ORDER BY OnTimeDeliveryPct ASC;
GO


-- -------------------------------------------------------
-- KPI 2: ORDER FILL RATE
-- Formula : (Qty Delivered On-Time / Total Qty Ordered) x 100
-- Measures: How well supply meets demand volume
-- -------------------------------------------------------
CREATE OR ALTER VIEW vw_KPI_OrderFillRate AS
SELECT
    s.SupplierID,
    s.SupplierName,
    COUNT(po.POKey)                                                     AS TotalOrders,
    SUM(po.Quantity)                                                    AS TotalQtyOrdered,
    SUM(CASE WHEN po.IsLateDelivery = 0 THEN po.Quantity ELSE 0 END)   AS QtyFilledOnTime,
    CAST(
        SUM(CASE WHEN po.IsLateDelivery = 0 THEN po.Quantity ELSE 0 END) * 100.0
        / NULLIF(SUM(po.Quantity), 0)
    AS DECIMAL(5,2))                                                    AS OrderFillRatePct
FROM FactPurchaseOrders po
INNER JOIN DimSupplier s ON po.SupplierKey = s.SupplierKey
GROUP BY s.SupplierID, s.SupplierName;
GO
SELECT * FROM vw_KPI_OrderFillRate ORDER BY OrderFillRatePct ASC;
GO


-- -------------------------------------------------------
-- KPI 3: INVENTORY TURNOVER RATIO
-- Formula : Total Forecasted Demand / Avg Current Stock
-- Higher  : Better inventory utilization
-- DaysOfSupply = Avg Stock / Avg Daily Demand
-- -------------------------------------------------------
CREATE OR ALTER VIEW vw_KPI_InventoryTurnover AS
SELECT
    sk.SKU,
    SUM(inv.CurrentStock)                                               AS TotalCurrentStock,
    AVG(CAST(inv.CurrentStock AS DECIMAL(10,2)))                        AS AvgStockPerWarehouse,
    inv.ReorderLevel,
    inv.StockStatus,
    COALESCE(sf.TotalForecastedDemand, 0)                               AS TotalForecastedDemand,
    CASE
        WHEN AVG(CAST(inv.CurrentStock AS DECIMAL(10,2))) > 0
        THEN CAST(
            COALESCE(sf.TotalForecastedDemand, 0) * 1.0
            / AVG(CAST(inv.CurrentStock AS DECIMAL(10,2)))
        AS DECIMAL(8,2))
        ELSE NULL
    END                                                                 AS InventoryTurnoverRatio,
    CASE
        WHEN COALESCE(sf.AvgForecastedDemand, 0) > 0
        THEN CAST(
            AVG(CAST(inv.CurrentStock AS DECIMAL(10,2)))
            / sf.AvgForecastedDemand
        AS DECIMAL(8,2))
        ELSE NULL
    END                                                                 AS DaysOfSupply
FROM FactInventory inv
INNER JOIN DimSKU sk ON inv.SKUKey = sk.SKUKey
LEFT JOIN (
    SELECT SKUKey,
           SUM(ForecastedDemand)            AS TotalForecastedDemand,
           AVG(CAST(ForecastedDemand AS DECIMAL(10,2))) AS AvgForecastedDemand
    FROM FactSalesForecast
    GROUP BY SKUKey
) sf ON inv.SKUKey = sf.SKUKey
GROUP BY sk.SKU, inv.ReorderLevel, inv.StockStatus,
         sf.TotalForecastedDemand, sf.AvgForecastedDemand;
GO
SELECT TOP 10 * FROM vw_KPI_InventoryTurnover ORDER BY DaysOfSupply DESC;
GO


-- -------------------------------------------------------
-- KPI 4: LOGISTICS COST PERCENTAGE
-- Formula : (Cost per Mode / Grand Total Cost) x 100
-- Shows   : Which transport mode drives most spend
-- -------------------------------------------------------
CREATE OR ALTER VIEW vw_KPI_LogisticsCostPct AS
SELECT
    tm.TransportMode,
    COUNT(fs.ShipmentKey)                                               AS TotalShipments,
    SUM(fs.ShipmentCost)                                                AS TotalCost,
    AVG(fs.ShipmentCost)                                                AS AvgCostPerShipment,
    MIN(fs.ShipmentCost)                                                AS MinCost,
    MAX(fs.ShipmentCost)                                                AS MaxCost,
    AVG(CAST(fs.TransitDelayDays AS DECIMAL(6,2)))                      AS AvgTransitDelayDays,
    CAST(
        SUM(fs.ShipmentCost) * 100.0
        / (SELECT SUM(ShipmentCost) FROM FactShipments)
    AS DECIMAL(5,2))                                                    AS CostSharePct
FROM FactShipments fs
INNER JOIN DimTransportMode tm ON fs.TransportModeKey = tm.TransportModeKey
GROUP BY tm.TransportMode;
GO
SELECT * FROM vw_KPI_LogisticsCostPct ORDER BY TotalCost DESC;
GO


-- -------------------------------------------------------
-- KPI 5: PRODUCTION DOWNTIME RATIO
-- Formula : (Total Downtime Hours / Total Shift Hours) x 100
-- Assumed : 8-hour shift per production record
-- Lower   : Better operational efficiency
-- -------------------------------------------------------
CREATE OR ALTER VIEW vw_KPI_ProductionDowntime AS
SELECT
    dr.DowntimeReason,
    COUNT(fp.ProductionKey)                                             AS Incidents,
    SUM(fp.DowntimeHours)                                               AS TotalDowntimeHours,
    AVG(fp.DowntimeHours)                                               AS AvgDowntimeHours,
    SUM(fp.OutputQuantity)                                              AS TotalOutputQty,
    CAST(
        SUM(fp.DowntimeHours) * 100.0
        / (COUNT(fp.ProductionKey) * 8.0)
    AS DECIMAL(5,2))                                                    AS DowntimeRatioPct
FROM FactProduction fp
LEFT JOIN DimDowntimeReason dr ON fp.ReasonKey = dr.ReasonKey
GROUP BY dr.DowntimeReason;
GO
SELECT * FROM vw_KPI_ProductionDowntime ORDER BY TotalDowntimeHours DESC;
GO


-- -------------------------------------------------------
-- KPI 6: LEAD TIME VARIABILITY
-- Formula : STDEV of actual lead time per supplier
-- Lower   : More predictable / reliable supplier
-- -------------------------------------------------------
CREATE OR ALTER VIEW vw_KPI_LeadTimeVariability AS
SELECT
    s.SupplierID,
    s.SupplierName,

    COUNT(po.POKey) AS TotalOrders,

    AVG(CAST(DATEDIFF(DAY, d.Date, po.ActualDate) AS DECIMAL(8,2))) AS AvgLeadTimeDays,

    STDEV(DATEDIFF(DAY, d.Date, po.ActualDate)) AS LeadTimeStdDev,

    MIN(DATEDIFF(DAY, d.Date, po.ActualDate)) AS MinLeadTime,

    MAX(DATEDIFF(DAY, d.Date, po.ActualDate)) AS MaxLeadTime

FROM FactPurchaseOrders po

INNER JOIN DimSupplier s 
    ON po.SupplierKey = s.SupplierKey

INNER JOIN DimDate d 
    ON po.OrderDateKey = d.DateKey  

GROUP BY 
    s.SupplierID, 
    s.SupplierName;
GO
SELECT * FROM vw_KPI_LeadTimeVariability ORDER BY LeadTimeStdDev DESC;
GO

PRINT 'STEP 5 Complete: All 6 KPI views created.';
GO


-- ============================================================
-- STEP 6: VALIDATION & ROW COUNT RECONCILIATION
-- Confirm staging rows = fact rows (no data lost in ETL)
-- ============================================================

PRINT '============================';
PRINT 'STEP 6: Validation';
PRINT '============================';

-- 6A. Row count reconciliation — Staging vs Fact
SELECT
    'FactPurchaseOrders' AS FactTable,
    (SELECT COUNT(*) FROM Staging_PurchaseOrders) AS StagingRows,
    (SELECT COUNT(*) FROM FactPurchaseOrders)     AS FactRows,
    CASE
        WHEN (SELECT COUNT(*) FROM Staging_PurchaseOrders)
           = (SELECT COUNT(*) FROM FactPurchaseOrders)
        THEN 'MATCH' ELSE 'MISMATCH !'
    END AS Status
UNION ALL
SELECT 'FactShipments',
    (SELECT COUNT(*) FROM Staging_Logistics),
    (SELECT COUNT(*) FROM FactShipments),
    CASE WHEN (SELECT COUNT(*) FROM Staging_Logistics)
              = (SELECT COUNT(*) FROM FactShipments)
         THEN 'MATCH' ELSE 'MISMATCH !' END
UNION ALL
SELECT 'FactInventory',
    (SELECT COUNT(*) FROM Staging_Inventory),
    (SELECT COUNT(*) FROM FactInventory),
    CASE WHEN (SELECT COUNT(*) FROM Staging_Inventory)
              = (SELECT COUNT(*) FROM FactInventory)
         THEN 'MATCH' ELSE 'MISMATCH !' END
UNION ALL
SELECT 'FactProduction',
    (SELECT COUNT(*) FROM Staging_Production),
    (SELECT COUNT(*) FROM FactProduction),
    CASE WHEN (SELECT COUNT(*) FROM Staging_Production)
              = (SELECT COUNT(*) FROM FactProduction)
         THEN 'MATCH' ELSE 'MISMATCH !' END
UNION ALL
SELECT 'FactSalesForecast',
    (SELECT COUNT(*) FROM Staging_SalesForecast),
    (SELECT COUNT(*) FROM FactSalesForecast),
    CASE WHEN (SELECT COUNT(*) FROM Staging_SalesForecast)
              = (SELECT COUNT(*) FROM FactSalesForecast)
         THEN 'MATCH' ELSE 'MISMATCH !' END;

-- 6B. KPI Summary — executive snapshot
SELECT 'Overall On-Time Delivery %'              AS KPI_Name,
    CAST(SUM(CASE WHEN IsLateDelivery = 0 THEN 1 ELSE 0 END) * 100.0
         / COUNT(*) AS DECIMAL(5,2))             AS KPI_Value
FROM FactPurchaseOrders
UNION ALL
SELECT 'Avg Supplier Delay (days)',
    CAST(AVG(CAST(DelayDays AS DECIMAL(6,2))) AS DECIMAL(5,2))
FROM FactPurchaseOrders
UNION ALL
SELECT 'Total Logistics Cost ($)',
    CAST(SUM(ShipmentCost) AS DECIMAL(12,2))
FROM FactShipments
UNION ALL
SELECT 'SKU-Warehouse Combos Below Reorder Level',
    COUNT(*)
FROM FactInventory
WHERE StockStatus IN ('Low', 'Critical')
UNION ALL
SELECT 'Total Production Downtime Hours',
    CAST(SUM(DowntimeHours) AS DECIMAL(10,2))
FROM FactProduction;

-- 6C. Inventory stock status distribution
SELECT
    StockStatus,
    COUNT(*)                                        AS SKU_Warehouse_Count,
    CAST(COUNT(*) * 100.0 / SUM(COUNT(*)) OVER()
    AS DECIMAL(5,2))                                AS Percentage
FROM FactInventory
GROUP BY StockStatus
ORDER BY SKU_Warehouse_Count DESC;

-- 6D. Top 5 highest-risk SKUs (below reorder level)
SELECT TOP 5
    sk.SKU,
    wh.WarehouseID,
    fi.CurrentStock,
    fi.ReorderLevel,
    fi.StockStatus,
    (fi.ReorderLevel - fi.CurrentStock) AS StockShortfall
FROM FactInventory fi
INNER JOIN DimSKU       sk ON fi.SKUKey        = sk.SKUKey
INNER JOIN DimWarehouse wh ON fi.WarehouseKey = wh.WarehouseKey
WHERE fi.StockStatus IN ('Low', 'Critical')
ORDER BY StockShortfall DESC;

GO
PRINT '========================================';
PRINT 'Phase 2 : ETL & Data Transformation    ';
PRINT 'Status  : COMPLETED SUCCESSFULLY       ';
PRINT '========================================';
GO
