/* =====================================================================
   S03 | Phase 3 | Script 05 : reconcile the warehouse with the CSV
   Expected values were computed independently from hotel_bookings.csv
   (Python, all 119,390 rows). Every line must show PASS.
   ===================================================================== */
USE HotelBI_S03;
GO
SET NOCOUNT ON;

/* ---------- Section 1 : global reconciliation ---------- */
IF OBJECT_ID('tempdb..#checks') IS NOT NULL DROP TABLE #checks;

;WITH c (CheckName, Expected, Actual) AS
(
    SELECT N'01 Staging rows',                       CAST(119390 AS DECIMAL(18,2)), CAST((SELECT COUNT(*) FROM stg.hotel_bookings_raw) AS DECIMAL(18,2))
    UNION ALL SELECT N'02 FACT_BOOKING rows',        119390, (SELECT COUNT(*) FROM dw.FACT_BOOKING)
    UNION ALL SELECT N'03 Distinct SourceRowID',     119390, (SELECT COUNT(DISTINCT SourceRowID) FROM dw.FACT_BOOKING)
    UNION ALL SELECT N'04 Max SourceRowID',          119390, (SELECT MAX(SourceRowID) FROM dw.FACT_BOOKING)
    UNION ALL SELECT N'05 Source cancel indicator (is_canceled = 1)', 44224, (SELECT SUM(CAST(IsSourceCanceled AS INT)) FROM dw.FACT_BOOKING)
    UNION ALL SELECT N'06 Strict cancellations',     43017, (SELECT SUM(CAST(IsStrictCanceled AS INT)) FROM dw.FACT_BOOKING)
    UNION ALL SELECT N'07 No-shows',                 1207,  (SELECT SUM(CAST(IsNoShow AS INT)) FROM dw.FACT_BOOKING)
    UNION ALL SELECT N'08 Strict cancellation rate (%)', 36.03, (SELECT ROUND(100.0 * SUM(CAST(IsStrictCanceled AS INT)) / COUNT(*), 2) FROM dw.FACT_BOOKING)
    UNION ALL SELECT N'09 Source indicator - (strict + no-show)', 0, (SELECT SUM(CAST(IsSourceCanceled AS INT)) - SUM(CAST(IsStrictCanceled AS INT)) - SUM(CAST(IsNoShow AS INT)) FROM dw.FACT_BOOKING)
    UNION ALL SELECT N'10 Estimated value of strictly cancelled stays', 16277756.11, (SELECT SUM(CASE WHEN IsStrictCanceled = 1 THEN EstimatedStayValue END) FROM dw.FACT_BOOKING)
    UNION ALL SELECT N'11 Checksum SUM(LeadTime)',   12417923, (SELECT SUM(CAST(LeadTime AS BIGINT)) FROM dw.FACT_BOOKING)
    UNION ALL SELECT N'12 Checksum SUM(TotalNights)',409257,   (SELECT SUM(CAST(TotalNights AS BIGINT)) FROM dw.FACT_BOOKING)
    UNION ALL SELECT N'13 Checksum SUM(Adults)',     221636,   (SELECT SUM(CAST(Adults AS BIGINT)) FROM dw.FACT_BOOKING)
    UNION ALL SELECT N'14 Checksum SUM(Children)',   12403,    (SELECT SUM(CAST(Children AS BIGINT)) FROM dw.FACT_BOOKING)
    UNION ALL SELECT N'15 Checksum SUM(Babies)',     949,      (SELECT SUM(CAST(Babies AS BIGINT)) FROM dw.FACT_BOOKING)
    UNION ALL SELECT N'16 Checksum SUM(ADR)',        12157617.60, (SELECT SUM(ADR) FROM dw.FACT_BOOKING)
    UNION ALL SELECT N'17 Checksum SUM(EstimatedStayValue), all rows', 42723497.53, (SELECT SUM(EstimatedStayValue) FROM dw.FACT_BOOKING)
    UNION ALL SELECT N'18 DQ: zero nights',          715,   (SELECT SUM(CAST(DQ_ZeroNights AS INT)) FROM dw.FACT_BOOKING)
    UNION ALL SELECT N'19 DQ: no guests',            180,   (SELECT SUM(CAST(DQ_NoGuests AS INT)) FROM dw.FACT_BOOKING)
    UNION ALL SELECT N'20 DQ: ADR <= 0 or > 1000',   1961,  (SELECT SUM(CAST(DQ_ADRSuspect AS INT)) FROM dw.FACT_BOOKING)
    UNION ALL SELECT N'21 DQ: children imputed (NA -> 0)', 4, (SELECT SUM(CAST(DQ_ChildrenImputed AS INT)) FROM dw.FACT_BOOKING)
    UNION ALL SELECT N'22 DQ: rows repeated from an earlier row', 31994, (SELECT SUM(CAST(DQ_RepeatedSourceRow AS INT)) FROM dw.FACT_BOOKING)
    UNION ALL SELECT N'23 Fact rows with Unknown date',    0, (SELECT COUNT(*) FROM dw.FACT_BOOKING WHERE DateKey = -1)
    UNION ALL SELECT N'24 Fact rows with Unknown hotel',   0, (SELECT COUNT(*) FROM dw.FACT_BOOKING WHERE HotelKey = -1)
    UNION ALL SELECT N'25 Fact rows with Unknown deposit', 0, (SELECT COUNT(*) FROM dw.FACT_BOOKING WHERE DepositKey = -1)
    UNION ALL SELECT N'26 Fact rows with Unknown status',  0, (SELECT COUNT(*) FROM dw.FACT_BOOKING WHERE StatusKey = -1)
    UNION ALL SELECT N'27 DIM_DATE members (1096 days + Unknown)', 1097, (SELECT COUNT(*) FROM dw.DIM_DATE)
    UNION ALL SELECT N'28 Lineage: CSV line 1 (Resort, lead 342, 2015-07-01, ADR 0)', 1,
          (SELECT COUNT(*) FROM dw.FACT_BOOKING f JOIN dw.DIM_HOTEL h ON h.HotelKey = f.HotelKey
           WHERE f.SourceRowID = 1 AND h.HotelName = 'Resort Hotel' AND f.LeadTime = 342
             AND f.DateKey = 20150701 AND f.ADR = 0)
    UNION ALL SELECT N'29 Lineage: last CSV line (City, lead 205, 2017-08-29, ADR 151.20, 9 nights)', 1,
          (SELECT COUNT(*) FROM dw.FACT_BOOKING f JOIN dw.DIM_HOTEL h ON h.HotelKey = f.HotelKey
           WHERE f.SourceRowID = 119390 AND h.HotelName = 'City Hotel' AND f.LeadTime = 205
             AND f.DateKey = 20170829 AND f.ADR = 151.20 AND f.TotalNights = 9)
)
SELECT CheckName, Expected, Actual,
       CASE WHEN ABS(Expected - Actual) < 0.01 THEN 'PASS' ELSE 'FAIL' END AS Result
INTO #checks
FROM c;

SELECT * FROM #checks ORDER BY CheckName;
SELECT SUM(CASE WHEN Result = 'PASS' THEN 1 ELSE 0 END) AS Passed,
       SUM(CASE WHEN Result = 'FAIL' THEN 1 ELSE 0 END) AS Failed
FROM #checks;

/* ---------- Section 2 : reconciliation grid by hotel, deposit, year, hotel x deposit ---------- */
;WITH expd AS
(
    SELECT * FROM (VALUES
        (N'Hotel',         N'City Hotel',                    79330, 32186),
        (N'Hotel',         N'Resort Hotel',                  40060, 10831),
        (N'Deposit',       N'No Deposit',                   104641, 28522),
        (N'Deposit',       N'Non Refund',                    14587, 14460),
        (N'Deposit',       N'Refundable',                      162,    35),
        (N'Year',          N'2015',                          21996,  7951),
        (N'Year',          N'2016',                          56707, 19669),
        (N'Year',          N'2017',                          40687, 15397),
        (N'HotelxDeposit', N'City Hotel | No Deposit',       66442, 19344),
        (N'HotelxDeposit', N'City Hotel | Non Refund',       12868, 12828),
        (N'HotelxDeposit', N'City Hotel | Refundable',          20,    14),
        (N'HotelxDeposit', N'Resort Hotel | No Deposit',     38199,  9178),
        (N'HotelxDeposit', N'Resort Hotel | Non Refund',      1719,  1632),
        (N'HotelxDeposit', N'Resort Hotel | Refundable',       142,    21)
    ) AS v (Axis, Member, ExpBookings, ExpStrict)
),
act AS
(
    SELECT N'Hotel' AS Axis, CAST(h.HotelName AS NVARCHAR(60)) AS Member,
           COUNT(*) AS ActBookings, SUM(CAST(f.IsStrictCanceled AS INT)) AS ActStrict
    FROM dw.FACT_BOOKING f JOIN dw.DIM_HOTEL h ON h.HotelKey = f.HotelKey
    GROUP BY h.HotelName
    UNION ALL
    SELECT N'Deposit', CAST(d.DepositType AS NVARCHAR(60)), COUNT(*), SUM(CAST(f.IsStrictCanceled AS INT))
    FROM dw.FACT_BOOKING f JOIN dw.DIM_DEPOSIT d ON d.DepositKey = f.DepositKey
    GROUP BY d.DepositType
    UNION ALL
    SELECT N'Year', CAST(dt.YearNumber AS NVARCHAR(60)), COUNT(*), SUM(CAST(f.IsStrictCanceled AS INT))
    FROM dw.FACT_BOOKING f JOIN dw.DIM_DATE dt ON dt.DateKey = f.DateKey
    GROUP BY dt.YearNumber
    UNION ALL
    SELECT N'HotelxDeposit', CAST(h.HotelName + ' | ' + d.DepositType AS NVARCHAR(60)), COUNT(*), SUM(CAST(f.IsStrictCanceled AS INT))
    FROM dw.FACT_BOOKING f
    JOIN dw.DIM_HOTEL h   ON h.HotelKey = f.HotelKey
    JOIN dw.DIM_DEPOSIT d ON d.DepositKey = f.DepositKey
    GROUP BY h.HotelName, d.DepositType
)
SELECT e.Axis, e.Member, e.ExpBookings, a.ActBookings, e.ExpStrict, a.ActStrict,
       CAST(ROUND(100.0 * a.ActStrict / NULLIF(a.ActBookings, 0), 2) AS DECIMAL(5,2)) AS StrictRatePct,
       CASE WHEN a.ActBookings = e.ExpBookings AND a.ActStrict = e.ExpStrict THEN 'PASS' ELSE 'FAIL' END AS Result
FROM expd e
LEFT JOIN act a ON a.Axis = e.Axis AND a.Member = e.Member
ORDER BY e.Axis, e.Member;
