/* =====================================================================
   S03 | Phase 3 | Script 02 : load the CSV into staging (raw, as text)
   BEFORE RUNNING: copy hotel_bookings.csv to a folder that the SQL Server
   SERVICE ACCOUNT can read, and edit @CsvPath below.
   (Phase 5 will replace this step with an SSIS Data Flow.)
   ===================================================================== */
USE HotelBI_S03;
GO
SET NOCOUNT ON;

TRUNCATE TABLE stg.hotel_bookings_raw;      -- full reload, also resets SourceRowID to 1

DECLARE @CsvPath NVARCHAR(260) = N'C:\BI\data\hotel_bookings.csv';   -- <== EDIT
DECLARE @sql NVARCHAR(MAX) = N'
BULK INSERT stg.v_hotel_bookings_raw_load
FROM ''' + @CsvPath + N'''
WITH (
    FIRSTROW        = 2,            -- skip the header line
    FIELDTERMINATOR = '','',
    ROWTERMINATOR   = ''0x0a'',     -- the file uses LF line endings
    CODEPAGE        = ''65001'',    -- UTF-8
    TABLOCK
);';
EXEC sys.sp_executesql @sql;

/* Quick checks (expected: 119390 rows, SourceRowID 1..119390) */
SELECT COUNT(*)            AS StagingRows,
       MIN(SourceRowID)    AS MinSourceRowID,
       MAX(SourceRowID)    AS MaxSourceRowID,
       COUNT(DISTINCT SourceRowID) AS DistinctSourceRowID
FROM stg.hotel_bookings_raw;

/* Row 1 must be: Resort Hotel | 0 | 342 | 2015 | July | ... | 2015-07-01
   Last row must be: City Hotel | 0 | 205 | 2017 | August | 29 | ... | 151.2 | 2017-09-07 */
SELECT TOP (1) SourceRowID, hotel, is_canceled, lead_time, arrival_date_year,
       arrival_date_month, arrival_date_day_of_month, adr, reservation_status_date
FROM stg.hotel_bookings_raw ORDER BY SourceRowID ASC;
SELECT TOP (1) SourceRowID, hotel, is_canceled, lead_time, arrival_date_year,
       arrival_date_month, arrival_date_day_of_month, adr, reservation_status_date
FROM stg.hotel_bookings_raw ORDER BY SourceRowID DESC;

/* Last column must not end with a carriage return (CRLF problem): expected 0 */
SELECT COUNT(*) AS RowsWithTrailingCR
FROM stg.hotel_bookings_raw
WHERE reservation_status_date LIKE '%' + CHAR(13) + '%';
