/* ============================================================
   PROJECT    : Supply Chain & Manufacturing Analytics Platform
   PHASE      : Phase 4 — Power BI Dashboards
   PREPARED BY: Abhishek Kumar
   TOOL       : Power BI Desktop + SQL Server
   DATE       : April 2026
   ============================================================
   CONTENTS:
   PART A — SQL Server Views (run in SSMS before opening Power BI)
   PART B — All DAX Measures (paste in Power BI DAX editor)
   ============================================================ */

USE supplychainproject;
GO

-- ============================================================
-- PART A: SQL VIEWS FOR POWER BI
-- Create these views in SQL Server FIRST.
-- Then connect Power BI to these views (not raw tables).
-- This keeps Power BI clean and fast.
-- ============================================================

-- -------------------------------------------------------
-- VIEW 1: Supplier Delivery Performance
-- Used by: Dashboard Q1, Q5, Q7, Q8, Q9
-- -------------------------------------------------------
CREATE OR ALTER VIEW vw_PBI_SupplierDelivery AS
SELECT
    s.SupplierID,
    s.SupplierName,
    s.Location,
    s.Rating,
    po.PurchaseOrderID,
    po.Quantity,
    po.DelayDays,
    po.IsLateDelivery,
    po.PromisedDate,
    po.ActualDate,
    sk.SKU,
    d.Date        AS OrderDate,
    d.Year,
    d.Month,
    d.Quarter,
    CAST(d.Year AS VARCHAR) + '-' +
        RIGHT('0' + CAST(d.Month AS VARCHAR), 2)   AS YearMonth
FROM FactPurchaseOrders po
INNER JOIN DimSupplier s  ON po.SupplierKey  = s.SupplierKey
INNER JOIN DimSKU      sk ON po.SKUKey        = sk.SKUKey
INNER JOIN DimDate     d  ON po.OrderDateKey = d.DateKey;
GO

-- -------------------------------------------------------
-- VIEW 2: Inventory with Forecast
-- Used by: Dashboard Q2, Q6, Q9
-- -------------------------------------------------------
CREATE OR ALTER VIEW vw_PBI_InventoryForecast AS
SELECT
    sk.SKU,
    wh.WarehouseID,
    s.SupplierID,
    s.SupplierName,
    inv.CurrentStock,
    inv.ReorderLevel,
    inv.StockStatus,
    (inv.CurrentStock - inv.ReorderLevel)           AS StockBuffer,
    COALESCE(sf_agg.TotalHistoricalDemand, 0)       AS TotalHistoricalDemand,
    COALESCE(sf_agg.TotalForecastedDemand, 0)       AS TotalForecastedDemand,
    COALESCE(sf_agg.AvgHistoricalDemand, 0)         AS AvgHistoricalDemand,
    COALESCE(sf_agg.AvgForecastedDemand, 0)         AS AvgForecastedDemand,
    -- Inventory imbalance: excess stock vs forecast
    (inv.CurrentStock - COALESCE(sf_agg.AvgForecastedDemand, 0))
                                                    AS InventoryImbalance
FROM FactInventory inv
INNER JOIN DimSKU       sk ON inv.SKUKey        = sk.SKUKey
INNER JOIN DimWarehouse wh ON inv.WarehouseKey = wh.WarehouseKey
INNER JOIN DimSupplier  s  ON inv.SupplierKey  = s.SupplierKey
LEFT JOIN (
    SELECT
        SKUKey,
        SUM(HistoricalDemand)                       AS TotalHistoricalDemand,
        SUM(ForecastedDemand)                       AS TotalForecastedDemand,
        AVG(CAST(HistoricalDemand AS DECIMAL(10,2)))AS AvgHistoricalDemand,
        AVG(CAST(ForecastedDemand AS DECIMAL(10,2)))AS AvgForecastedDemand
    FROM FactSalesForecast
    GROUP BY SKUKey
) sf_agg ON inv.SKUKey = sf_agg.SKUKey;
GO

-- -------------------------------------------------------
-- VIEW 3: Monthly Shipment Costs
-- Used by: Dashboard Q3, Q8
-- -------------------------------------------------------
CREATE OR ALTER VIEW vw_PBI_ShipmentCosts AS
SELECT
    fs.ShipmentID,
    fs.PurchaseOrderID,
    fs.ShipmentCost,
    fs.TransitDelayDays,
    tm.TransportMode,
    d.Date        AS OrderDate,
    d.Year,
    d.Month,
    d.Quarter,
    CAST(d.Year AS VARCHAR) + '-' +
        RIGHT('0' + CAST(d.Month AS VARCHAR), 2)   AS YearMonth,
    -- Flag for delayed shipment
    CASE WHEN fs.TransitDelayDays > 0 THEN 1 ELSE 0 END AS IsDelayed
FROM FactShipments fs
INNER JOIN DimTransportMode tm ON fs.TransportModeKey  = tm.TransportModeKey
INNER JOIN FactPurchaseOrders po ON fs.PurchaseOrderID = po.PurchaseOrderID
INNER JOIN DimDate d ON po.OrderDateKey = d.DateKey;
GO

-- -------------------------------------------------------
-- VIEW 4: Production with Downtime
-- Used by: Dashboard Q8
-- -------------------------------------------------------
CREATE OR ALTER VIEW vw_PBI_Production AS
SELECT
    fp.ProductionID,
    fp.OutputQuantity,
    fp.DowntimeHours,
    dr.DowntimeReason,
    sk.SKU,
    d.Date        AS ProductionDate,
    d.Year,
    d.Month,
    d.Quarter,
    CAST(d.Year AS VARCHAR) + '-' +
        RIGHT('0' + CAST(d.Month AS VARCHAR), 2)   AS YearMonth,
    -- Downtime ratio per record (vs 8-hr shift)
    CAST(fp.DowntimeHours * 100.0 / 8.0 AS DECIMAL(5,2)) AS DowntimeRatioPct
FROM FactProduction fp
INNER JOIN DimSKU            sk ON fp.SKUKey      = sk.SKUKey
INNER JOIN DimDate            d ON fp.ProductionDateKey = d.DateKey
LEFT  JOIN DimDowntimeReason dr ON fp.ReasonKey  = dr.ReasonKey;
GO

-- -------------------------------------------------------
-- VIEW 5: Sales Forecast Trend
-- Used by: Dashboard Q2
-- -------------------------------------------------------
CREATE OR ALTER VIEW vw_PBI_SalesForecast AS
SELECT
    sk.SKU,
    sf.HistoricalDemand,
    sf.ForecastedDemand,
    sf.ForecastVariance,
    d.Date        AS ForecastDate,
    d.Year,
    d.Month,
    d.Quarter,
    CAST(d.Year AS VARCHAR) + '-' +
        RIGHT('0' + CAST(d.Month AS VARCHAR), 2)   AS YearMonth
FROM FactSalesForecast sf
INNER JOIN DimSKU  sk ON sf.SKUKey          = sk.SKUKey
INNER JOIN DimDate d  ON sf.ForecastDateKey = d.DateKey;
GO

PRINT 'All Power BI views created. Now connect Power BI to these views.';
GO
