/* =====================================================================
   S03 | Phase 3 | Script 04 : staging -> FACT_BOOKING
   Full reload (TRUNCATE + INSERT) inside one transaction.
   All 119,390 source records are kept: bad rows are FLAGGED, not deleted.
   ===================================================================== */
USE HotelBI_S03;
GO
SET NOCOUNT ON;
SET XACT_ABORT ON;

/* ---------- Pre-flight checks: stop before loading if the data cannot be typed ---------- */
IF NOT EXISTS (SELECT 1 FROM stg.hotel_bookings_raw)
    THROW 50001, 'Staging is empty: run script 02 first.', 1;

IF EXISTS (SELECT 1 FROM stg.hotel_bookings_raw
           WHERE TRY_CAST(is_canceled AS TINYINT) IS NULL
              OR TRY_CAST(lead_time AS SMALLINT) IS NULL
              OR TRY_CAST(arrival_date_year AS SMALLINT) IS NULL
              OR TRY_CAST(arrival_date_day_of_month AS TINYINT) IS NULL
              OR TRY_CAST(stays_in_weekend_nights AS SMALLINT) IS NULL
              OR TRY_CAST(stays_in_week_nights AS SMALLINT) IS NULL
              OR TRY_CAST(adults AS SMALLINT) IS NULL
              OR TRY_CAST(babies AS SMALLINT) IS NULL
              OR TRY_CAST(adr AS DECIMAL(10,2)) IS NULL
              OR (children NOT IN ('NA', 'NULL', '') AND TRY_CAST(children AS SMALLINT) IS NULL))
    THROW 50002, 'Some staging values cannot be converted to numbers: inspect them before loading.', 1;

BEGIN TRANSACTION;

TRUNCATE TABLE dw.FACT_BOOKING;

;WITH typed AS
(
    SELECT
        s.SourceRowID,
        s.hotel,
        s.deposit_type,
        s.reservation_status,
        CASE WHEN CAST(s.is_canceled AS TINYINT) = 1 THEN 1 ELSE 0 END      AS IsSourceCanceled,
        CAST(s.lead_time AS SMALLINT)                                       AS LeadTime,
        CAST(s.stays_in_weekend_nights AS SMALLINT)
          + CAST(s.stays_in_week_nights AS SMALLINT)                        AS TotalNights,
        CAST(s.adults AS SMALLINT)                                          AS Adults,
        CASE WHEN s.children IN ('NA', 'NULL', '') THEN CAST(0 AS SMALLINT)
             ELSE CAST(s.children AS SMALLINT) END                          AS Children,
        CASE WHEN s.children IN ('NA', 'NULL', '') THEN 1 ELSE 0 END        AS ChildrenImputed,
        CAST(s.babies AS SMALLINT)                                          AS Babies,
        CAST(s.adr AS DECIMAL(10,2))                                        AS ADR,
        TRY_CONVERT(DATE, s.reservation_status_date, 23)                    AS ReservationStatusDate,
        TRY_CONVERT(DATE,
            CONCAT(s.arrival_date_year, '-',
                   RIGHT('0' + CAST(mn.MonthNumber AS VARCHAR(2)), 2), '-',
                   RIGHT('0' + s.arrival_date_day_of_month, 2)), 23)        AS ArrivalDate
    FROM stg.hotel_bookings_raw AS s
    CROSS APPLY (VALUES (CASE s.arrival_date_month
                            WHEN 'January'   THEN 1  WHEN 'February' THEN 2
                            WHEN 'March'     THEN 3  WHEN 'April'    THEN 4
                            WHEN 'May'       THEN 5  WHEN 'June'     THEN 6
                            WHEN 'July'      THEN 7  WHEN 'August'   THEN 8
                            WHEN 'September' THEN 9  WHEN 'October'  THEN 10
                            WHEN 'November'  THEN 11 WHEN 'December' THEN 12 END)
                ) AS mn (MonthNumber)
),
dup AS
(   -- 1 = the row is identical (all 32 columns) to an EARLIER row of the file
    SELECT SourceRowID,
           CASE WHEN ROW_NUMBER() OVER (
                    PARTITION BY hotel, is_canceled, lead_time, arrival_date_year, arrival_date_month,
                                 arrival_date_week_number, arrival_date_day_of_month,
                                 stays_in_weekend_nights, stays_in_week_nights, adults, children, babies,
                                 meal, country, market_segment, distribution_channel, is_repeated_guest,
                                 previous_cancellations, previous_bookings_not_canceled,
                                 reserved_room_type, assigned_room_type, booking_changes, deposit_type,
                                 agent, company, days_in_waiting_list, customer_type, adr,
                                 required_car_parking_spaces, total_of_special_requests,
                                 reservation_status, reservation_status_date
                    ORDER BY SourceRowID) > 1
                THEN 1 ELSE 0 END AS IsRepeated
    FROM stg.hotel_bookings_raw
)
INSERT INTO dw.FACT_BOOKING
    (SourceRowID, DateKey, HotelKey, DepositKey, StatusKey, ReservationStatusDate,
     IsSourceCanceled, IsStrictCanceled, IsNoShow,
     ADR, LeadTime, TotalNights, Adults, Children, Babies, TotalGuests, EstimatedStayValue,
     DQ_ZeroNights, DQ_NoGuests, DQ_ADRSuspect, DQ_ChildrenImputed, DQ_RepeatedSourceRow)
SELECT
    t.SourceRowID,
    ISNULL(dd.DateKey, -1),
    ISNULL(h.HotelKey, -1),
    ISNULL(dp.DepositKey, -1),
    ISNULL(rs.StatusKey, -1),
    t.ReservationStatusDate,
    t.IsSourceCanceled,
    CASE WHEN t.reservation_status = 'Canceled' THEN 1 ELSE 0 END,
    CASE WHEN t.reservation_status = 'No-Show'  THEN 1 ELSE 0 END,
    t.ADR,
    t.LeadTime,
    t.TotalNights,
    t.Adults,
    t.Children,
    t.Babies,
    t.Adults + t.Children + t.Babies,
    CAST(t.ADR * t.TotalNights AS DECIMAL(14,2)),
    CASE WHEN t.TotalNights = 0 THEN 1 ELSE 0 END,
    CASE WHEN t.Adults + t.Children + t.Babies = 0 THEN 1 ELSE 0 END,
    CASE WHEN t.ADR <= 0 OR t.ADR > 1000 THEN 1 ELSE 0 END,
    t.ChildrenImputed,
    d.IsRepeated
FROM typed AS t
JOIN dup AS d                          ON d.SourceRowID = t.SourceRowID
LEFT JOIN dw.DIM_DATE AS dd            ON dd.FullDate = t.ArrivalDate
LEFT JOIN dw.DIM_HOTEL AS h            ON h.HotelName = t.hotel
LEFT JOIN dw.DIM_DEPOSIT AS dp         ON dp.DepositType = t.deposit_type
LEFT JOIN dw.DIM_RESERVATION_STATUS AS rs ON rs.ReservationStatus = t.reservation_status;

COMMIT TRANSACTION;

SELECT COUNT(*) AS FactRows FROM dw.FACT_BOOKING;   -- expected 119390
