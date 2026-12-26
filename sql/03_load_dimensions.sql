/* =====================================================================
   S03 | Phase 3 | Script 03 : load the four dimensions
   Idempotent: members are inserted only if they do not exist yet.
   Key -1 = "Unknown" member (used when a source value cannot be mapped).
   ===================================================================== */
USE HotelBI_S03;
GO
SET NOCOUNT ON;

/* ---------- DIM_HOTEL ---------- */
SET IDENTITY_INSERT dw.DIM_HOTEL ON;
INSERT INTO dw.DIM_HOTEL (HotelKey, HotelName, HotelTypeFR)
SELECT v.HotelKey, v.HotelName, v.HotelTypeFR
FROM (VALUES (-1, 'Unknown',      N'Inconnu'),
             ( 1, 'City Hotel',   N'Hôtel urbain'),
             ( 2, 'Resort Hotel', N'Hôtel de villégiature')
     ) AS v (HotelKey, HotelName, HotelTypeFR)
WHERE NOT EXISTS (SELECT 1 FROM dw.DIM_HOTEL h WHERE h.HotelKey = v.HotelKey);
SET IDENTITY_INSERT dw.DIM_HOTEL OFF;

/* ---------- DIM_DEPOSIT ---------- */
SET IDENTITY_INSERT dw.DIM_DEPOSIT ON;
INSERT INTO dw.DIM_DEPOSIT (DepositKey, DepositType, DepositTypeFR, IsDepositRequired, IsRefundable)
SELECT v.DepositKey, v.DepositType, v.DepositTypeFR, v.IsDepositRequired, v.IsRefundable
FROM (VALUES (-1, 'Unknown',    N'Inconnu',                  CAST(NULL AS BIT), CAST(NULL AS BIT)),
             ( 1, 'No Deposit', N'Sans dépôt',               CAST(0 AS BIT),    CAST(NULL AS BIT)),
             ( 2, 'Non Refund', N'Dépôt non remboursable',   CAST(1 AS BIT),    CAST(0 AS BIT)),
             ( 3, 'Refundable', N'Dépôt remboursable',       CAST(1 AS BIT),    CAST(1 AS BIT))
     ) AS v (DepositKey, DepositType, DepositTypeFR, IsDepositRequired, IsRefundable)
WHERE NOT EXISTS (SELECT 1 FROM dw.DIM_DEPOSIT d WHERE d.DepositKey = v.DepositKey);
SET IDENTITY_INSERT dw.DIM_DEPOSIT OFF;

/* ---------- DIM_RESERVATION_STATUS ---------- */
SET IDENTITY_INSERT dw.DIM_RESERVATION_STATUS ON;
INSERT INTO dw.DIM_RESERVATION_STATUS (StatusKey, ReservationStatus, StatusLabelFR, OutcomeGroupFR)
SELECT v.StatusKey, v.ReservationStatus, v.StatusLabelFR, v.OutcomeGroupFR
FROM (VALUES (-1, 'Unknown',   N'Inconnu',             N'Inconnu'),
             ( 1, 'Check-Out', N'Séjour réalisé',      N'Séjour réalisé'),
             ( 2, 'Canceled',  N'Annulation',          N'Réservation non honorée'),
             ( 3, 'No-Show',   N'No-show',             N'Réservation non honorée')
     ) AS v (StatusKey, ReservationStatus, StatusLabelFR, OutcomeGroupFR)
WHERE NOT EXISTS (SELECT 1 FROM dw.DIM_RESERVATION_STATUS s WHERE s.StatusKey = v.StatusKey);
SET IDENTITY_INSERT dw.DIM_RESERVATION_STATUS OFF;

/* ---------- DIM_DATE : unknown member ---------- */
INSERT INTO dw.DIM_DATE
    (DateKey, FullDate, DayOfMonth, MonthNumber, MonthNameFR, QuarterNumber, YearNumber,
     YearMonth, YearMonthKey, WeekdayNumber, WeekdayNameFR, IsWeekend, YearCoverage, IsCommonPeriodAllYears)
SELECT -1, NULL, NULL, NULL, N'Inconnu', NULL, NULL,
       'Unknown', -1, NULL, N'Inconnu', NULL, N'Inconnu', 0
WHERE NOT EXISTS (SELECT 1 FROM dw.DIM_DATE WHERE DateKey = -1);

/* ---------- DIM_DATE : calendar 2015-01-01 .. 2017-12-31 (1096 days, 2016 is a leap year) ---------- */
;WITH d AS
(
    SELECT CAST('2015-01-01' AS DATE) AS dt
    UNION ALL
    SELECT DATEADD(DAY, 1, dt) FROM d WHERE dt < '2017-12-31'
)
INSERT INTO dw.DIM_DATE
    (DateKey, FullDate, DayOfMonth, MonthNumber, MonthNameFR, QuarterNumber, YearNumber,
     YearMonth, YearMonthKey, WeekdayNumber, WeekdayNameFR, IsWeekend, YearCoverage, IsCommonPeriodAllYears)
SELECT
    CONVERT(INT, CONVERT(CHAR(8), d.dt, 112)),
    d.dt,
    DAY(d.dt),
    MONTH(d.dt),
    CHOOSE(MONTH(d.dt), N'Janvier', N'Février', N'Mars', N'Avril', N'Mai', N'Juin',
                        N'Juillet', N'Août', N'Septembre', N'Octobre', N'Novembre', N'Décembre'),
    DATEPART(QUARTER, d.dt),
    YEAR(d.dt),
    CONVERT(CHAR(7), d.dt, 120),
    YEAR(d.dt) * 100 + MONTH(d.dt),
    w.wk,
    CHOOSE(w.wk, N'Lundi', N'Mardi', N'Mercredi', N'Jeudi', N'Vendredi', N'Samedi', N'Dimanche'),
    CASE WHEN w.wk >= 6 THEN 1 ELSE 0 END,
    CASE YEAR(d.dt) WHEN 2015 THEN N'Partielle (juil.-déc.)'
                    WHEN 2016 THEN N'Complète'
                    WHEN 2017 THEN N'Partielle (janv.-août)' END,
    CASE WHEN MONTH(d.dt) IN (7, 8) THEN 1 ELSE 0 END
FROM d
CROSS APPLY (VALUES ((DATEDIFF(DAY, '19000101', d.dt) % 7) + 1)) AS w (wk)   -- 1900-01-01 was a Monday
WHERE NOT EXISTS (SELECT 1 FROM dw.DIM_DATE x WHERE x.DateKey = CONVERT(INT, CONVERT(CHAR(8), d.dt, 112)))
OPTION (MAXRECURSION 1200);

SELECT 'DIM_DATE' AS DimensionName, COUNT(*) AS Members, 1097 AS Expected FROM dw.DIM_DATE
UNION ALL SELECT 'DIM_HOTEL', COUNT(*), 3 FROM dw.DIM_HOTEL
UNION ALL SELECT 'DIM_DEPOSIT', COUNT(*), 4 FROM dw.DIM_DEPOSIT
UNION ALL SELECT 'DIM_RESERVATION_STATUS', COUNT(*), 4 FROM dw.DIM_RESERVATION_STATUS;
