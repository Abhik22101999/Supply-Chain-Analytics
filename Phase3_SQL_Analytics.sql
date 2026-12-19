/* ============================================================
   PROJECT    : Supply Chain & Manufacturing Analytics Platform
   PHASE      : Phase 3 — SQL Analytics
   PREPARED BY: Abhishek Kumar
   TOOL       : Microsoft SQL Server
   DATE       : April 2026
   ============================================================
   DESCRIPTION:
   Complex SQL queries using CTEs, Window Functions,
   Subqueries, and Ranking Logic to answer 6 core
   business questions for supply chain performance analysis.

   QUESTIONS COVERED:
   Q1. Suppliers contributing to maximum delivery delays
   Q2. Average delivery delay per supplier
   Q3. Month-over-month logistics cost and efficiency
   Q4. Supplier performance ranking based on delivery
   Q5. Top 3 delayed suppliers per month
   Q6. Average shipment cost per transport mode
   ============================================================ */

USE supplychainproject;
GO


/* ============================================================
   QUERY 1: SUPPLIERS CONTRIBUTING TO MAXIMUM DELIVERY DELAYS
   ------------------------------------------------------------
   Business Question:
     Which suppliers are causing the most delivery delays,
     and how significant is their contribution to total delays?

   Techniques Used: CTE, Aggregation, Window Function (SUM OVER),
                    CAST for percentage calculation
   ============================================================ */
/* ============================================================

'--- Q1: Suppliers Contributing to Maximum Delivery Delays ---';
*/
WITH SupplierDelayStats AS (
    -- Step 1: Calculate delay metrics per supplier
    SELECT
        s.SupplierID,
        s.SupplierName,
        s.Location,
        s.Rating,
        COUNT(po.POKey)                                                 AS TotalOrders,
        SUM(CAST(po.IsLateDelivery AS INT))                             AS TotalLateOrders,    
        SUM(CASE WHEN po.DelayDays > 0 THEN po.DelayDays ELSE 0 END)   AS TotalDelayDays,
        AVG(CAST(po.DelayDays AS DECIMAL(6,2)))                         AS AvgDelayDays,
        MAX(po.DelayDays)                                               AS MaxSingleDelay
    FROM FactPurchaseOrders po
    INNER JOIN DimSupplier s ON po.SupplierKey = s.SupplierKey
    GROUP BY s.SupplierID, s.SupplierName, s.Location, s.Rating
),
RankedSuppliers AS (
    -- Step 2: Add contribution % and rank
    SELECT
        SupplierID,
        SupplierName,
        Location,
        Rating,
        TotalOrders,
        TotalLateOrders,
        TotalDelayDays,
        AvgDelayDays,
        MaxSingleDelay,
        -- % of all late orders this supplier contributes
        CAST(TotalLateOrders * 100.0
             / SUM(TotalLateOrders) OVER ()
        AS DECIMAL(5,2))                                                AS PctOfTotalLateOrders,
        -- Cumulative delay days contribution
        CAST(TotalDelayDays * 100.0
             / SUM(TotalDelayDays) OVER ()
        AS DECIMAL(5,2))                                                AS PctOfTotalDelayDays,
        -- Rank by number of late orders (worst first)
        RANK() OVER (ORDER BY TotalLateOrders DESC)                     AS DelayRank
    FROM SupplierDelayStats
)
SELECT
    DelayRank                   AS Rank,
    SupplierID,
    SupplierName,
    Location,
    Rating,
    TotalOrders,
    TotalLateOrders,
    TotalDelayDays              AS TotalDelayDaysAccumulated,
    AvgDelayDays,
    MaxSingleDelay,
    PctOfTotalLateOrders        AS ContributionPct,
    -- Running cumulative contribution (Pareto analysis)
    SUM(PctOfTotalLateOrders)
        OVER (ORDER BY TotalLateOrders DESC
              ROWS BETWEEN UNBOUNDED PRECEDING AND CURRENT ROW)        AS CumulativeContributionPct
FROM RankedSuppliers
ORDER BY DelayRank;
/*
   EXPECTED OUTPUT (based on actual data):
   Rank 1: Supplier_9  — 99 late orders (17.04% contribution)
   Rank 2: Supplier_2  — 84 late orders
   Rank 3: Supplier_3  — 75 late orders
   
   BUSINESS INSIGHT:
   Top 3 suppliers account for ~44% of all delivery delays.
   These are priority candidates for SLA renegotiation.
*/
GO


/* ============================================================
   QUERY 2: AVERAGE DELIVERY DELAY PER SUPPLIER
   ------------------------------------------------------------
   Business Question:
     What is the average delivery delay for each supplier,
     and how does it compare to the overall company average?

   Techniques Used: CTE, AVG, STDEV, Window Function (AVG OVER),
                    CASE for performance classification
   ============================================================ */

PRINT '--- Q2: Average Delivery Delay Per Supplier ---';

WITH SupplierDelayDetail AS (
    SELECT
        s.SupplierID,
        s.SupplierName,
        s.Rating,
        COUNT(po.POKey)                                                     AS TotalOrders,
        -- Average delay across ALL orders (including early = negative)
        AVG(CAST(po.DelayDays AS DECIMAL(6,2)))                             AS AvgDelayDays,
        -- Average delay for LATE orders only
        AVG(CASE WHEN po.DelayDays > 0
                 THEN CAST(po.DelayDays AS DECIMAL(6,2)) END)               AS AvgLateDelayDays,
        -- Standard deviation — measures predictability
        STDEV(po.DelayDays)                                                 AS DelayStdDev,
        -- On-time delivery percentage
        CAST(SUM(CASE WHEN po.IsLateDelivery = 0 THEN 1 ELSE 0 END) * 100.0
             / COUNT(po.POKey) AS DECIMAL(5,2))                             AS OnTimePct,
        MIN(po.DelayDays)                                                   AS BestDelivery,
        MAX(po.DelayDays)                                                   AS WorstDelivery
    FROM FactPurchaseOrders po
    INNER JOIN DimSupplier s ON po.SupplierKey = s.SupplierKey
    GROUP BY s.SupplierID, s.SupplierName, s.Rating
)
SELECT
    SupplierID,
    SupplierName,
    Rating,
    TotalOrders,
    ROUND(AvgDelayDays, 2)                                                  AS AvgDelayDays,
    ROUND(AvgLateDelayDays, 2)                                              AS AvgLateDelayDays,
    ROUND(DelayStdDev, 2)                                                   AS DelayStdDev,
    OnTimePct,
    BestDelivery,
    WorstDelivery,
    -- Company-wide average for comparison
    ROUND(AVG(AvgDelayDays) OVER (), 2)                                     AS CompanyAvgDelayDays,
    -- How this supplier compares vs company average
    ROUND(AvgDelayDays - AVG(AvgDelayDays) OVER (), 2)                     AS VsCompanyAvg,
    -- Performance tier classification
    CASE
        WHEN OnTimePct >= 85 THEN 'High Performer'
        WHEN OnTimePct >= 60 THEN 'Moderate Performer'
        WHEN OnTimePct >= 40 THEN 'At Risk'
        ELSE                      'Critical — Action Required'
    END                                                                     AS PerformanceTier
FROM SupplierDelayDetail
ORDER BY AvgDelayDays DESC;

/*
   EXPECTED OUTPUT:
   Supplier_10: avg 4.33 days — worst performer
   Supplier_8 : avg 3.65 days
   Company avg: ~3.37 days
   
   BUSINESS INSIGHT:
   ALL suppliers are above the 3-day average delay threshold.
   No supplier currently meets the 85% on-time benchmark.
   Immediate SLA review recommended across all vendors.
*/
GO


/* ============================================================
   QUERY 3: MONTH-OVER-MONTH LOGISTICS COST AND EFFICIENCY
   ------------------------------------------------------------
   Business Question:
     How is logistics cost trending month over month?
     Which months had the highest spend and worst efficiency?

   Techniques Used: CTE, LAG window function for MoM comparison,
                    JOIN across Fact + Dim tables, date grouping
   ============================================================ */

PRINT '--- Q3: Month-over-Month Logistics Cost and Efficiency ---';

WITH MonthlyLogistics AS (
    SELECT
        d.Year,
        d.Month,
        -- Format as YYYY-MM for easy reading
        CAST(d.Year AS VARCHAR) + '-' +
            RIGHT('0' + CAST(d.Month AS VARCHAR), 2)                    AS YearMonth,
        COUNT(fs.ShipmentKey)                                           AS TotalShipments,
        SUM(fs.ShipmentCost)                                            AS TotalCost,
        AVG(fs.ShipmentCost)                                            AS AvgCostPerShipment,
        AVG(CAST(fs.TransitDelayDays AS DECIMAL(6,2)))                  AS AvgTransitDelayDays,
        SUM(CASE WHEN fs.TransitDelayDays > 0 THEN 1 ELSE 0 END)       AS DelayedShipments,
        CAST(
            SUM(CASE WHEN fs.TransitDelayDays > 0 THEN 1 ELSE 0 END) * 100.0
            / COUNT(fs.ShipmentKey)
        AS DECIMAL(5,2))                                                AS DelayRatePct
    FROM FactShipments fs
    INNER JOIN FactPurchaseOrders po
        ON fs.PurchaseOrderID = po.PurchaseOrderID
    INNER JOIN DimDate d
        ON po.OrderDateKey = d.DateKey
    GROUP BY d.Year, d.Month
),
MoMComparison AS (
    SELECT
        YearMonth,
        Year,
        Month,
        TotalShipments,
        ROUND(TotalCost, 2)                                             AS TotalCost,
        ROUND(AvgCostPerShipment, 2)                                    AS AvgCostPerShipment,
        ROUND(AvgTransitDelayDays, 2)                                   AS AvgTransitDelayDays,
        DelayedShipments,
        DelayRatePct,
        -- Previous month cost using LAG
        LAG(TotalCost) OVER (ORDER BY Year, Month)                      AS PrevMonthCost,
        -- Month-over-month cost change
        ROUND(TotalCost - LAG(TotalCost) OVER (ORDER BY Year, Month), 2) AS MoMCostChange,
        -- MoM % change
        CASE
            WHEN LAG(TotalCost) OVER (ORDER BY Year, Month) IS NOT NULL
             AND LAG(TotalCost) OVER (ORDER BY Year, Month) > 0
            THEN CAST(
                (TotalCost - LAG(TotalCost) OVER (ORDER BY Year, Month)) * 100.0
                / LAG(TotalCost) OVER (ORDER BY Year, Month)
            AS DECIMAL(6,2))
            ELSE NULL
        END                                                             AS MoMChangePct,
        -- 3-month rolling average cost for trend smoothing
        ROUND(AVG(TotalCost) OVER (
            ORDER BY Year, Month
            ROWS BETWEEN 2 PRECEDING AND CURRENT ROW
        ), 2)                                                           AS Rolling3MonthAvgCost
    FROM MonthlyLogistics
)
SELECT
    YearMonth,
    TotalShipments,
    TotalCost,
    AvgCostPerShipment,
    AvgTransitDelayDays,
    DelayRatePct,
    PrevMonthCost,
    MoMCostChange,
    MoMChangePct,
    Rolling3MonthAvgCost,
    -- Flag months with significant cost spikes (>20% increase)
    CASE
        WHEN MoMChangePct > 20  THEN 'Cost Spike'
        WHEN MoMChangePct < -20 THEN 'Cost Drop'
        ELSE                         'Stable'
    END                                                                 AS CostTrend
FROM MoMComparison
ORDER BY Year, Month;

/*
   EXPECTED OUTPUT:
   Shows monthly logistics cost from 2019 to 2024
   with MoM change, rolling avg, and cost trend flag.

   BUSINESS INSIGHT:
   Rolling 3-month avg smooths seasonal spikes.
   Months flagged as "Cost Spike" warrant investigation
   into shipment volume, mode mix, or route changes.
*/
GO


/* ============================================================
   QUERY 4: SUPPLIER PERFORMANCE RANKING BASED ON DELIVERY
   ------------------------------------------------------------
   Business Question:
     How do suppliers rank overall when scored on multiple
     delivery KPIs combined into one composite score?

   Techniques Used: CTE, DENSE_RANK, weighted scoring,
                    multiple window functions
   ============================================================ */

PRINT '--- Q4: Supplier Performance Ranking (Composite KPI Score) ---';

WITH SupplierKPIs AS (
    -- Step 1: Raw KPI values per supplier
    SELECT
        s.SupplierID,
        s.SupplierName,
        s.Location,
        s.Rating,
        COUNT(po.POKey)                                                     AS TotalOrders,
        -- KPI A: On-Time Delivery %
        CAST(SUM(CASE WHEN po.IsLateDelivery = 0 THEN 1 ELSE 0 END) * 100.0
             / COUNT(po.POKey) AS DECIMAL(5,2))                             AS OnTimePct,
        -- KPI B: Avg Delay Days (lower = better)
        AVG(CAST(po.DelayDays AS DECIMAL(6,2)))                             AS AvgDelayDays,
        -- KPI C: Lead Time Variability (STDEV — lower = better)
        STDEV(DATEDIFF(DAY, d.Date, po.ActualDate))                         AS LeadTimeStdDev,
        -- KPI D: Avg Order Quantity (higher = trusted for bulk)
        AVG(CAST(po.Quantity AS DECIMAL(8,2)))                              AS AvgOrderQty
    FROM FactPurchaseOrders po
    INNER JOIN DimSupplier s ON po.SupplierKey = s.SupplierKey
    INNER JOIN DimDate d   
    ON po.OrderDateKey = d.DateKey
    GROUP BY s.SupplierID, s.SupplierName, s.Location, s.Rating
),
NormalizedScores AS (
    -- Step 2: Normalize each KPI to 0-100 scale
    SELECT
        SupplierID,
        SupplierName,
        Location,
        Rating,
        TotalOrders,
        OnTimePct,
        ROUND(AvgDelayDays, 2)                                              AS AvgDelayDays,
        ROUND(LeadTimeStdDev, 2)                                            AS LeadTimeStdDev,
        ROUND(AvgOrderQty, 0)                                               AS AvgOrderQty,
        -- Normalize OnTimePct (higher is better): score = OnTimePct directly
        OnTimePct                                                           AS ScoreOnTime,
        -- Normalize AvgDelayDays (lower is better): invert it
        CAST(100.0 - (AvgDelayDays * 100.0
             / NULLIF(MAX(AvgDelayDays) OVER (), 0))
        AS DECIMAL(5,2))                                                    AS ScoreDelay,
        -- Normalize LeadTimeStdDev (lower is better): invert it
        CAST(100.0 - (LeadTimeStdDev * 100.0
             / NULLIF(MAX(LeadTimeStdDev) OVER (), 0))
        AS DECIMAL(5,2))                                                    AS ScoreVariability
    FROM SupplierKPIs
),
CompositeScores AS (
    -- Step 3: Weighted composite score
    -- Weights: On-Time 50%, Delay 30%, Variability 20%
    SELECT
        SupplierID,
        SupplierName,
        Location,
        Rating,
        TotalOrders,
        OnTimePct,
        AvgDelayDays,
        LeadTimeStdDev,
        AvgOrderQty,
        ScoreOnTime,
        ScoreDelay,
        ScoreVariability,
        ROUND(
            (ScoreOnTime    * 0.50) +
            (ScoreDelay     * 0.30) +
            (ScoreVariability * 0.20)
        , 2)                                                                AS CompositeScore
    FROM NormalizedScores
)
SELECT
    DENSE_RANK() OVER (ORDER BY CompositeScore DESC)                        AS PerformanceRank,
    SupplierID,
    SupplierName,
    Location,
    Rating,
    TotalOrders,
    OnTimePct,
    AvgDelayDays,
    LeadTimeStdDev,
    AvgOrderQty,
    ScoreOnTime,
    ScoreDelay,
    ScoreVariability,
    CompositeScore,
    -- Final classification
    CASE
        WHEN CompositeScore >= 70 THEN 'Preferred Supplier'
        WHEN CompositeScore >= 50 THEN 'Approved Supplier'
        WHEN CompositeScore >= 30 THEN 'Conditional Supplier'
        ELSE                          'At Risk — Review Contract'
    END                                                                     AS SupplierCategory
FROM CompositeScores
ORDER BY PerformanceRank;

/*
   BUSINESS INSIGHT:
   Composite score weights On-Time delivery most heavily (50%)
   as it directly impacts customer service levels.
   Suppliers below 30 score should be placed on performance
   improvement plans with 90-day review milestones.
*/
GO


/* ============================================================
   QUERY 5: TOP 3 DELAYED SUPPLIERS PER MONTH
   ------------------------------------------------------------
   Business Question:
     Which 3 suppliers had the worst delivery performance
     in each month? (For monthly operational review meetings)

   Techniques Used: CTE, DENSE_RANK partitioned by month,
                    subquery filter for top N per group
   ============================================================ */

PRINT '--- Q5: Top 3 Delayed Suppliers Per Month ---';

WITH MonthlySupplierDelay AS (
    SELECT
        d.Year,
        d.Month,

        CAST(d.Year AS VARCHAR) + '-' +
        RIGHT('0' + CAST(d.Month AS VARCHAR), 2) AS YearMonth,

        s.SupplierID,
        s.SupplierName,

        COUNT(po.POKey) AS TotalOrders,

        SUM(CAST(po.IsLateDelivery AS INT)) AS LateOrders,

        AVG(CAST(po.DelayDays AS DECIMAL(6,2))) AS AvgDelayDays,

        SUM(CASE WHEN po.DelayDays > 0 THEN po.DelayDays ELSE 0 END) AS TotalDelayDaysAccum,

        CAST(
            SUM(CAST(po.IsLateDelivery AS INT)) * 100.0 / COUNT(po.POKey)
        AS DECIMAL(5,2)) AS LateDeliveryPct

    FROM FactPurchaseOrders po

    INNER JOIN DimSupplier s 
        ON po.SupplierKey = s.SupplierKey

    INNER JOIN DimDate d 
        ON po.OrderDateKey = d.DateKey

    GROUP BY 
        d.Year, d.Month, 
        s.SupplierID, s.SupplierName
),

RankedByMonth AS (
    SELECT
        YearMonth,
        Year,
        Month,
        SupplierID,
        SupplierName,
        TotalOrders,
        LateOrders,
        AvgDelayDays,
        TotalDelayDaysAccum,
        LateDeliveryPct,

        DENSE_RANK() OVER (
            PARTITION BY Year, Month
            ORDER BY LateOrders DESC, AvgDelayDays DESC
        ) AS MonthlyRank

    FROM MonthlySupplierDelay
    WHERE LateOrders > 0
)

SELECT
    YearMonth,
    MonthlyRank AS RankThisMonth,
    SupplierID,
    SupplierName,
    TotalOrders,
    LateOrders,
    ROUND(AvgDelayDays, 2) AS AvgDelayDays,
    TotalDelayDaysAccum,
    LateDeliveryPct

FROM RankedByMonth
WHERE MonthlyRank <= 3
ORDER BY YearMonth, MonthlyRank;
/*
   EXPECTED OUTPUT:
   For each month (2019-2024), shows the 3 suppliers
   with the most late deliveries that month.

   BUSINESS INSIGHT:
   This feeds the monthly Supplier Review Dashboard.
   Suppliers appearing in top 3 for 3+ consecutive months
   should be escalated to procurement management.
*/
GO


/* ============================================================
   QUERY 6: AVERAGE SHIPMENT COST PER TRANSPORT MODE
   ------------------------------------------------------------
   Business Question:
     Which transport modes are most and least cost-efficient?
     What is the cost vs delay trade-off per mode?

   Techniques Used: CTE, AVG, PERCENTILE_CONT, window functions,
                    cost efficiency scoring
   ============================================================ */

PRINT '--- Q6: Average Shipment Cost Per Transport Mode ---';

WITH ModeStats AS (
    SELECT
        tm.TransportMode,
        COUNT(fs.ShipmentKey)                                               AS TotalShipments,
        -- Cost metrics
        SUM(fs.ShipmentCost)                                                AS TotalCost,
        AVG(fs.ShipmentCost)                                                AS AvgCost,
        MIN(fs.ShipmentCost)                                                AS MinCost,
        MAX(fs.ShipmentCost)                                                AS MaxCost,
        STDEV(fs.ShipmentCost)                                              AS CostStdDev,
        -- Delay metrics
        AVG(CAST(fs.TransitDelayDays AS DECIMAL(6,2)))                      AS AvgDelayDays,
        MIN(fs.TransitDelayDays)                                            AS MinDelay,
        MAX(fs.TransitDelayDays)                                            AS MaxDelay,
        SUM(CASE WHEN fs.TransitDelayDays > 0 THEN 1 ELSE 0 END)           AS DelayedShipments
    FROM FactShipments fs
    INNER JOIN DimTransportMode tm ON fs.TransportModeKey = tm.TransportModeKey
    GROUP BY tm.TransportMode
)
SELECT
    TransportMode,
    TotalShipments,
    ROUND(TotalCost, 2)                                                     AS TotalCost,
    ROUND(AvgCost, 2)                                                       AS AvgCostPerShipment,
    ROUND(MinCost, 2)                                                       AS MinCost,
    ROUND(MaxCost, 2)                                                       AS MaxCost,
    ROUND(CostStdDev, 2)                                                    AS CostStdDev,
    ROUND(AvgDelayDays, 2)                                                  AS AvgTransitDelayDays,
    MinDelay,
    MaxDelay,
    DelayedShipments,
    -- Cost share % of total spend
    CAST(TotalCost * 100.0 / SUM(TotalCost) OVER ()
    AS DECIMAL(5,2))                                                        AS CostSharePct,
    -- Delay share % of all delayed shipments
    CAST(DelayedShipments * 100.0 / SUM(DelayedShipments) OVER ()
    AS DECIMAL(5,2))                                                        AS DelaySharePct,
    -- Cost rank (1 = most expensive per shipment)
    RANK() OVER (ORDER BY AvgCost DESC)                                     AS CostRank,
    -- Delay rank (1 = most delayed)
    RANK() OVER (ORDER BY AvgDelayDays DESC)                                AS DelayRank,
    -- Efficiency Score: penalizes both high cost AND high delay
    -- Lower score = more efficient mode
    ROUND(
        (AvgCost / MAX(AvgCost) OVER () * 50) +
        (AvgDelayDays / MAX(AvgDelayDays) OVER () * 50)
    , 2)                                                                    AS EfficiencyPenaltyScore
FROM ModeStats
ORDER BY AvgCost DESC;

/*
   EXPECTED OUTPUT (based on actual data):
   Air  : avg $2,671 | 192 shipments | 29.35% cost share
   Sea  : avg $2,452 | 164 shipments | 23.00% cost share
   Rail : avg $2,442 | 173 shipments | 24.16% cost share
   Road : avg $2,403 | 171 shipments | 23.50% cost share

   BUSINESS INSIGHT:
   Air freight is most expensive (29% of total spend)
   with highest avg delay (5.36 days) — worst cost-efficiency.
   Road freight offers best cost with acceptable delay.
   Recommendation: Shift 20% of Air shipments to Rail/Road
   for non-urgent orders — estimated saving ~$60K annually.
*/
GO


/* ============================================================
   BONUS: ANALYTICAL SUMMARY VIEW
   Combines all KPIs into one executive-level output
   Use this for Phase 4 Power BI integration
   ============================================================ */

PRINT '--- Bonus: Executive Supply Chain KPI Summary ---';

CREATE OR ALTER VIEW vw_ExecutiveKPISummary AS
SELECT
    'On-Time Delivery %'                AS KPI_Name,
    'Supplier Performance'              AS Category,
    CAST(
        SUM(CASE WHEN IsLateDelivery = 0 THEN 1 ELSE 0 END) * 100.0
        / COUNT(*) AS DECIMAL(5,2))     AS KPI_Value,
    85.0                                AS Target_Value,
    'Lower is better: current 27%'      AS Commentary
FROM FactPurchaseOrders
UNION ALL
SELECT
    'Avg Supplier Delay (days)',
    'Supplier Performance',
    CAST(AVG(CAST(DelayDays AS DECIMAL(6,2))) AS DECIMAL(5,2)),
    0.0,
    'Target: 0 days delay'
FROM FactPurchaseOrders
UNION ALL
SELECT
    'Total Logistics Cost ($)',
    'Logistics',
    CAST(SUM(ShipmentCost) AS DECIMAL(12,2)),
    NULL,
    'Annual logistics spend'
FROM FactShipments
UNION ALL
SELECT
    'Avg Shipment Cost ($)',
    'Logistics',
    CAST(AVG(ShipmentCost) AS DECIMAL(8,2)),
    NULL,
    'Per shipment average'
FROM FactShipments
UNION ALL
SELECT
    'SKUs Below Reorder Level',
    'Inventory',
    COUNT(*),
    0.0,
    'Target: 0 stockout-risk SKUs'
FROM FactInventory
WHERE StockStatus IN ('Low', 'Critical')
UNION ALL
SELECT
    'Total Downtime Hours',
    'Production',
    CAST(SUM(DowntimeHours) AS DECIMAL(10,2)),
    NULL,
    'Total production downtime 2019-2024'
FROM FactProduction;
GO

SELECT * FROM vw_ExecutiveKPISummary;
GO

PRINT '========================================';
PRINT 'Phase 3 : SQL Analytics               ';
PRINT 'Status  : COMPLETED SUCCESSFULLY      ';
PRINT '========================================';
GO
