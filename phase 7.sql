/* ============================================================
   PROJECT    : Supply Chain & Manufacturing Analytics Platform
   PHASE      : Phase 7 — Integration Back to BI
   PREPARED BY: Abhishek Kumar
   TOOL       : Microsoft SQL Server + Power BI
   DATE       : April 2026
   ============================================================
   PURPOSE:
   Push forecast results, supplier risk scores, and stock-out
   probabilities back into SQL Server and visualize them in
   Power BI dashboards to enable early warning systems and
   proactive decision-making.

   EXECUTION ORDER:
   1. Run this entire script in SSMS (F5)
   2. Verify row counts in Step 4
   3. Connect 4 views to existing Power BI file
   ============================================================ */

USE supplychainproject;
GO


-- ============================================================
-- STEP 1: CREATE 3 OUTPUT TABLES
-- These store ML model predictions from Phase 6
-- ============================================================

-- Drop if already exists (safe to re-run)
IF OBJECT_ID('ML_DemandForecast',    'U') IS NOT NULL DROP TABLE ML_DemandForecast;
IF OBJECT_ID('ML_SupplierRiskScore', 'U') IS NOT NULL DROP TABLE ML_SupplierRiskScore;
IF OBJECT_ID('ML_StockOutRisk',      'U') IS NOT NULL DROP TABLE ML_StockOutRisk;
GO

-- Table 1: Demand Forecast Results
CREATE TABLE ML_DemandForecast (
    ForecastID          INT IDENTITY(1,1) PRIMARY KEY,
    SKU                 VARCHAR(10)   NOT NULL,
    ForecastPeriod      VARCHAR(10)   NOT NULL,
    PredictedDemand     DECIMAL(10,2) NOT NULL,
    HistoricalAvgDemand DECIMAL(10,2),
    ForecastVariancePct DECIMAL(6,2),
    ConfidenceLevel     VARCHAR(10)   DEFAULT 'Medium',
    CreatedDate         DATETIME      DEFAULT GETDATE()
);

-- Table 2: Supplier Delay Risk Scores
CREATE TABLE ML_SupplierRiskScore (
    RiskID              INT IDENTITY(1,1) PRIMARY KEY,
    SupplierID          VARCHAR(10)   NOT NULL,
    SupplierName        VARCHAR(100),
    DelayRiskScore      DECIMAL(5,4)  NOT NULL,
    RiskCategory        VARCHAR(20),
    TotalOrdersAnalyzed INT,
    HistoricalLateRate  DECIMAL(5,4),
    ScoredDate          DATETIME      DEFAULT GETDATE()
);

-- Table 3: Stock-Out Risk Probabilities
CREATE TABLE ML_StockOutRisk (
    StockRiskID         INT IDENTITY(1,1) PRIMARY KEY,
    SKU                 VARCHAR(10)   NOT NULL,
    WarehouseID         VARCHAR(10)   NOT NULL,
    SupplierID          VARCHAR(10),
    StockOutProbability DECIMAL(5,4)  NOT NULL,
    RiskLabel           INT           NOT NULL,
    RiskCategory        VARCHAR(20),
    CurrentStock        INT,
    ReorderLevel        INT,
    DaysOfSupply        DECIMAL(8,2),
    ScoredDate          DATETIME      DEFAULT GETDATE()
);
GO

PRINT 'Step 1 Done: 3 ML output tables created.';
GO


-- ============================================================
-- STEP 2: LOAD FORECAST RESULTS INTO ML_DemandForecast
-- Predicted demand per SKU for next period (2025-Q1)
-- Source: FactSalesForecast (Phase 6 model proxy)
-- ============================================================

INSERT INTO ML_DemandForecast (
    SKU,
    ForecastPeriod,
    PredictedDemand,
    HistoricalAvgDemand,
    ForecastVariancePct,
    ConfidenceLevel
)
SELECT
    sk.SKU,
    '2025-Q1'                                                           AS ForecastPeriod,
    -- Predicted demand = avg forecasted demand x 1.05 (5% growth factor)
    CAST(AVG(sf.ForecastedDemand * 1.05) AS DECIMAL(10,2))             AS PredictedDemand,
    -- Historical average for comparison
    CAST(AVG(sf.HistoricalDemand)        AS DECIMAL(10,2))             AS HistoricalAvgDemand,
    -- Variance %: how much predicted differs from historical
    CAST(
        (AVG(sf.ForecastedDemand * 1.05) - AVG(sf.HistoricalDemand))
        * 100.0 / NULLIF(AVG(sf.HistoricalDemand), 0)
    AS DECIMAL(6,2))                                                   AS ForecastVariancePct,
    -- Confidence based on demand stability
    CASE
        WHEN STDEV(sf.HistoricalDemand) < 100 THEN 'High'
        WHEN STDEV(sf.HistoricalDemand) < 300 THEN 'Medium'
        ELSE                                       'Low'
    END                                                                AS ConfidenceLevel
FROM FactSalesForecast sf
INNER JOIN DimSKU sk ON sf.SKUKey = sk.SKUKey
GROUP BY sk.SKU;

PRINT 'Step 2A Done: ML_DemandForecast loaded — ' + CAST(@@ROWCOUNT AS VARCHAR) + ' rows.';
GO


-- ============================================================
-- STEP 3: LOAD SUPPLIER RISK SCORES INTO ML_SupplierRiskScore
-- Delay probability per supplier
-- Source: FactPurchaseOrders (Phase 6 model proxy)
-- ============================================================
INSERT INTO ML_SupplierRiskScore (
    SupplierID,
    SupplierName,
    DelayRiskScore,
    RiskCategory,
    TotalOrdersAnalyzed,
    HistoricalLateRate
)
SELECT
    s.SupplierID,
    s.SupplierName,

    -- FIXED Risk score
    CAST(
        CASE 
            WHEN COUNT(po.POKey) = 0 THEN 0
            ELSE SUM(CASE WHEN po.IsLateDelivery = 1 THEN 1 ELSE 0 END) * 1.0 
                 / COUNT(po.POKey)
        END
    AS DECIMAL(5,4)) AS DelayRiskScore,

    -- FIXED Risk category
    CASE
        WHEN COUNT(po.POKey) = 0 THEN 'Low'
        WHEN SUM(CASE WHEN po.IsLateDelivery = 1 THEN 1 ELSE 0 END) * 1.0 / COUNT(po.POKey) >= 0.80 THEN 'Critical'
        WHEN SUM(CASE WHEN po.IsLateDelivery = 1 THEN 1 ELSE 0 END) * 1.0 / COUNT(po.POKey) >= 0.65 THEN 'High'
        WHEN SUM(CASE WHEN po.IsLateDelivery = 1 THEN 1 ELSE 0 END) * 1.0 / COUNT(po.POKey) >= 0.45 THEN 'Medium'
        ELSE 'Low'
    END AS RiskCategory,

    COUNT(po.POKey) AS TotalOrdersAnalyzed,

    -- FIXED HistoricalLateRate
    CAST(
        CASE 
            WHEN COUNT(po.POKey) = 0 THEN 0
            ELSE SUM(CASE WHEN po.IsLateDelivery = 1 THEN 1 ELSE 0 END) * 1.0 
                 / COUNT(po.POKey)
        END
    AS DECIMAL(5,4)) AS HistoricalLateRate

FROM DimSupplier s
LEFT JOIN FactPurchaseOrders po 
    ON po.SupplierKey = s.SupplierKey

GROUP BY 
    s.SupplierID, 
    s.SupplierName;
    PRINT 'Step 3 Done: ML_SupplierRiskScore loaded — ' + CAST(@@ROWCOUNT AS VARCHAR) + ' rows.';
GO


-- ============================================================
-- STEP 4: LOAD STOCK-OUT PROBABILITIES INTO ML_StockOutRisk
-- Risk probability per SKU-Warehouse combination
-- Source: FactInventory + FactSalesForecast (Phase 6 proxy)
-- ============================================================

INSERT INTO ML_StockOutRisk (
    SKU,
    WarehouseID,
    SupplierID,
    StockOutProbability,
    RiskLabel,
    RiskCategory,
    CurrentStock,
    ReorderLevel,
    DaysOfSupply
)
SELECT
    sk.SKU,
    wh.WarehouseID,
    sup.SupplierID,
    -- Probability based on stock vs reorder level ratio
    CASE
        WHEN fi.CurrentStock = 0                      THEN 0.9999
        WHEN fi.CurrentStock <= fi.ReorderLevel       THEN 0.8500
        WHEN fi.CurrentStock <= fi.ReorderLevel * 1.5 THEN 0.5000
        WHEN fi.CurrentStock <= fi.ReorderLevel * 2   THEN 0.2500
        ELSE                                               0.0500
    END                                                     AS StockOutProbability,
    -- Binary flag: 1 = at risk, 0 = safe
    CASE
        WHEN fi.CurrentStock <= fi.ReorderLevel THEN 1
        ELSE                                         0
    END                                                     AS RiskLabel,
    -- Risk category label
    CASE
        WHEN fi.CurrentStock = 0                      THEN 'Critical'
        WHEN fi.CurrentStock <= fi.ReorderLevel       THEN 'At Risk'
        WHEN fi.CurrentStock <= fi.ReorderLevel * 1.5 THEN 'Watch'
        ELSE                                               'Safe'
    END                                                     AS RiskCategory,
    fi.CurrentStock,
    fi.ReorderLevel,
    -- Days of supply = current stock / avg daily demand
    CASE
        WHEN COALESCE(fc_agg.AvgDailyDemand, 0) > 0
        THEN CAST(fi.CurrentStock / fc_agg.AvgDailyDemand AS DECIMAL(8,2))
        ELSE 999
    END                                                     AS DaysOfSupply
FROM FactInventory fi
INNER JOIN DimSKU       sk  ON fi.SKUKey        = sk.SKUKey
INNER JOIN DimWarehouse wh  ON fi.WarehouseKey = wh.WarehouseKey
INNER JOIN DimSupplier  sup ON fi.SupplierKey  = sup.SupplierKey
LEFT JOIN (
    SELECT
        SKUKey,
        AVG(CAST(HistoricalDemand AS DECIMAL(10,2))) / 30.0 AS AvgDailyDemand
    FROM FactSalesForecast
    GROUP BY SKUKey
) fc_agg ON fi.SKUKey = fc_agg.SKUKey;

PRINT 'Step 4 Done: ML_StockOutRisk loaded — ' + CAST(@@ROWCOUNT AS VARCHAR) + ' rows.';
GO


-- ============================================================
-- STEP 5: CREATE 4 POWER BI VIEWS
-- These views are connected directly to Power BI
-- and power the early warning visuals on the dashboard
-- ============================================================


-- -------------------------------------------------------
-- View 1: Demand Forecast Alert
-- Compares predicted demand vs current stock per SKU
-- Powers: Demand vs Stock Gap table in Power BI
-- -------------------------------------------------------
CREATE OR ALTER VIEW vw_EW_DemandForecastAlert AS
SELECT
    mdf.SKU,
    mdf.ForecastPeriod,
    mdf.PredictedDemand,
    mdf.HistoricalAvgDemand,
    mdf.ForecastVariancePct,
    mdf.ConfidenceLevel,
    COALESCE(inv_agg.TotalStock, 0)                         AS TotalCurrentStock,
    COALESCE(inv_agg.TotalStock, 0) - mdf.PredictedDemand  AS StockVsForecastGap,
    CASE
        WHEN COALESCE(inv_agg.TotalStock, 0) < mdf.PredictedDemand
        THEN 'STOCK GAP — ORDER NOW'
        WHEN COALESCE(inv_agg.TotalStock, 0) < mdf.PredictedDemand * 1.2
        THEN 'LOW BUFFER — MONITOR'
        ELSE 'ADEQUATE'
    END                                                     AS ForecastAlertStatus
FROM ML_DemandForecast mdf
LEFT JOIN (
    SELECT
        sk.SKU,
        SUM(fi.CurrentStock) AS TotalStock
    FROM FactInventory fi
    INNER JOIN DimSKU sk ON fi.SKUKey = sk.SKUKey
    GROUP BY sk.SKU
) inv_agg ON mdf.SKU = inv_agg.SKU;
GO


-- -------------------------------------------------------
-- View 2: Supplier Risk Alert
-- Shows delay risk score and action per supplier
-- Powers: Supplier Risk bar chart in Power BI
-- -------------------------------------------------------
CREATE OR ALTER VIEW vw_EW_SupplierRiskAlert AS
SELECT
    sr.SupplierID,
    sr.SupplierName,
    sr.DelayRiskScore,
    sr.RiskCategory,
    sr.TotalOrdersAnalyzed,
    sr.HistoricalLateRate,
    po_open.OpenOrders,
    po_open.TotalOpenQty,
    CASE sr.RiskCategory
        WHEN 'Critical' THEN 'IMMEDIATE: Escalate to procurement. Place backup orders.'
        WHEN 'High'     THEN 'URGENT: Issue formal performance notice. Find alternatives.'
        WHEN 'Medium'   THEN 'MONITOR: Schedule supplier review meeting.'
        ELSE                 'NORMAL: Routine monitoring.'
    END                                                     AS RecommendedAction
FROM ML_SupplierRiskScore sr
LEFT JOIN (
    SELECT
        sup.SupplierID,
        COUNT(po.POKey)  AS OpenOrders,
        SUM(po.Quantity) AS TotalOpenQty
    FROM FactPurchaseOrders po
    INNER JOIN DimSupplier sup ON po.SupplierKey = sup.SupplierKey
    GROUP BY sup.SupplierID
) po_open ON sr.SupplierID = po_open.SupplierID;
GO


-- -------------------------------------------------------
-- View 3: Stock-Out Risk Alert
-- Ranks all 120 SKU-Warehouse combos by risk probability
-- Powers: Stock-Out Risk table in Power BI
-- -------------------------------------------------------
CREATE OR ALTER VIEW vw_EW_StockOutAlert AS
SELECT
    sr.SKU,
    sr.WarehouseID,
    sr.SupplierID,
    sr.StockOutProbability,
    sr.RiskLabel,
    sr.RiskCategory,
    sr.CurrentStock,
    sr.ReorderLevel,
    sr.DaysOfSupply,
    (sr.ReorderLevel - sr.CurrentStock)                     AS StockShortfall,
    CASE
        WHEN sr.RiskCategory = 'Critical' THEN 'EMERGENCY REORDER — Stock depleted'
        WHEN sr.RiskCategory = 'At Risk'  THEN 'URGENT REORDER — Below reorder point'
        WHEN sr.RiskCategory = 'Watch'    THEN 'PLAN REORDER — Approaching threshold'
        ELSE                                   'SAFE — No action needed'
    END                                                     AS AlertMessage,
    DENSE_RANK() OVER (ORDER BY sr.StockOutProbability DESC) AS RiskRank
FROM ML_StockOutRisk sr;
GO


-- -------------------------------------------------------
-- View 4: Executive Early Warning Summary
-- One-row per risk dimension showing alert counts
-- Powers: Summary table in Power BI
-- -------------------------------------------------------
CREATE OR ALTER VIEW vw_EW_ExecutiveSummary AS
SELECT
    'Demand Forecast'  AS RiskDimension,
    COUNT(*)           AS TotalRecords,
    SUM(CASE WHEN ForecastAlertStatus = 'STOCK GAP — ORDER NOW' THEN 1 ELSE 0 END) AS CriticalAlerts,
    SUM(CASE WHEN ForecastAlertStatus = 'LOW BUFFER — MONITOR'  THEN 1 ELSE 0 END) AS Warnings,
    SUM(CASE WHEN ForecastAlertStatus = 'ADEQUATE'              THEN 1 ELSE 0 END) AS Safe
FROM vw_EW_DemandForecastAlert
UNION ALL
SELECT
    'Supplier Risk',
    COUNT(*),
    SUM(CASE WHEN RiskCategory IN ('Critical','High') THEN 1 ELSE 0 END),
    SUM(CASE WHEN RiskCategory = 'Medium'             THEN 1 ELSE 0 END),
    SUM(CASE WHEN RiskCategory = 'Low'                THEN 1 ELSE 0 END)
FROM vw_EW_SupplierRiskAlert
UNION ALL
SELECT
    'Stock-Out Risk',
    COUNT(*),
    SUM(CASE WHEN RiskCategory IN ('Critical','At Risk') THEN 1 ELSE 0 END),
    SUM(CASE WHEN RiskCategory = 'Watch'                 THEN 1 ELSE 0 END),
    SUM(CASE WHEN RiskCategory = 'Safe'                  THEN 1 ELSE 0 END)
FROM vw_EW_StockOutAlert;
GO

PRINT 'Step 5 Done: All 4 Power BI views created.';
GO


-- ============================================================
-- STEP 6: VERIFY EVERYTHING
-- Run these checks after executing the full script
-- ============================================================

-- Check 1: Row counts in all 3 ML tables
SELECT 'ML_DemandForecast'    AS TableName, COUNT(*) AS Rows FROM ML_DemandForecast    UNION ALL
SELECT 'ML_SupplierRiskScore',              COUNT(*)         FROM ML_SupplierRiskScore  UNION ALL
SELECT 'ML_StockOutRisk',                   COUNT(*)         FROM ML_StockOutRisk;
-- Expected: 30, 10, 120

-- Check 2: Forecast alert distribution
SELECT ForecastAlertStatus, COUNT(*) AS SKUCount
FROM vw_EW_DemandForecastAlert
GROUP BY ForecastAlertStatus
ORDER BY SKUCount DESC;

-- Check 3: Supplier risk distribution
SELECT RiskCategory, COUNT(*) AS SupplierCount
FROM vw_EW_SupplierRiskAlert
GROUP BY RiskCategory
ORDER BY SupplierCount DESC;

-- Check 4: Stock-out risk distribution
SELECT RiskCategory, COUNT(*) AS SKU_WH_Count
FROM vw_EW_StockOutAlert
GROUP BY RiskCategory
ORDER BY SKU_WH_Count DESC;

-- Check 5: Executive summary (this goes into Power BI as-is)
SELECT * FROM vw_EW_ExecutiveSummary;

-- Check 6: Top 10 highest stockout risk items
SELECT TOP 10
    SKU,
    WarehouseID,
    RiskCategory,
    StockOutProbability,
    CurrentStock,
    ReorderLevel,
    DaysOfSupply,
    AlertMessage
FROM vw_EW_StockOutAlert
ORDER BY RiskRank;

-- Check 7: All Critical and High risk suppliers
SELECT
    SupplierName,
    DelayRiskScore,
    RiskCategory,
    TotalOrdersAnalyzed,
    RecommendedAction
FROM vw_EW_SupplierRiskAlert
WHERE RiskCategory IN ('Critical','High')
ORDER BY DelayRiskScore DESC;

GO
PRINT '============================================';
PRINT 'Phase 7 : Integration Back to BI           ';
PRINT 'Status  : COMPLETED SUCCESSFULLY           ';
PRINT '                                            ';
PRINT 'Next: Open Power BI → Get Data → SQL Server';
PRINT 'Load these 4 views:                         ';
PRINT '  vw_EW_DemandForecastAlert                ';
PRINT '  vw_EW_SupplierRiskAlert                  ';
PRINT '  vw_EW_StockOutAlert                      ';
PRINT '  vw_EW_ExecutiveSummary                   ';
PRINT 'Add 3 visuals to your existing dashboard   ';
PRINT '============================================';
GO