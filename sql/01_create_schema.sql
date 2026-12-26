/* =====================================================================
   S03 - Profil d'annulation par depot | Phase 3 | Script 01
   Creates the database, the schemas (stg, dw) and all tables.
   Safe to re-run: it DROPS and recreates the tables (data is lost).
   Target: SQL Server 2017+ (run in SSMS, connected to your instance).
   ===================================================================== */
/* The folder C:\BI\db must exist BEFORE running this script. */
IF DB_ID(N'HotelBI_S03') IS NULL
    CREATE DATABASE HotelBI_S03
    ON PRIMARY (NAME = N'HotelBI_S03',     FILENAME = N'C:\BI\db\HotelBI_S03.mdf')
    LOG ON     (NAME = N'HotelBI_S03_log', FILENAME = N'C:\BI\db\HotelBI_S03_log.ldf');
GO
USE HotelBI_S03;
GO
/* Safety guard: if USE failed, the rest of the script is NOT executed
   (otherwise the tables would be created in the wrong database, e.g. master). */
IF DB_NAME() <> N'HotelBI_S03'
BEGIN
    RAISERROR(N'Database HotelBI_S03 is not selected: nothing will be created. Fix the errors above.', 16, 1);
    SET NOEXEC ON;
END
GO
IF SCHEMA_ID(N'stg') IS NULL EXEC(N'CREATE SCHEMA stg');
IF SCHEMA_ID(N'dw')  IS NULL EXEC(N'CREATE SCHEMA dw');
GO

/* ---------- 1. Clean-up (reverse dependency order) ---------- */
DROP TABLE IF EXISTS dw.FACT_BOOKING;
DROP TABLE IF EXISTS dw.DIM_DATE;
DROP TABLE IF EXISTS dw.DIM_HOTEL;
DROP TABLE IF EXISTS dw.DIM_DEPOSIT;
DROP TABLE IF EXISTS dw.DIM_RESERVATION_STATUS;
DROP VIEW  IF EXISTS stg.v_hotel_bookings_raw_load;
DROP TABLE IF EXISTS stg.hotel_bookings_raw;
GO

/* ---------- 2. STAGING: raw copy of the CSV, everything as text ----------
   SourceRowID = position of the line in the CSV (1..119390).
   It is a TECHNICAL lineage reference, NOT a reservation identifier.   */
CREATE TABLE stg.hotel_bookings_raw
(
    SourceRowID                    INT IDENTITY(1,1) NOT NULL,
    hotel                          VARCHAR(50) NULL,
    is_canceled                    VARCHAR(50) NULL,
    lead_time                      VARCHAR(50) NULL,
    arrival_date_year              VARCHAR(50) NULL,
    arrival_date_month             VARCHAR(50) NULL,
    arrival_date_week_number       VARCHAR(50) NULL,
    arrival_date_day_of_month      VARCHAR(50) NULL,
    stays_in_weekend_nights        VARCHAR(50) NULL,
    stays_in_week_nights           VARCHAR(50) NULL,
    adults                         VARCHAR(50) NULL,
    children                       VARCHAR(50) NULL,
    babies                         VARCHAR(50) NULL,
    meal                           VARCHAR(50) NULL,
    country                        VARCHAR(50) NULL,
    market_segment                 VARCHAR(50) NULL,
    distribution_channel           VARCHAR(50) NULL,
    is_repeated_guest              VARCHAR(50) NULL,
    previous_cancellations         VARCHAR(50) NULL,
    previous_bookings_not_canceled VARCHAR(50) NULL,
    reserved_room_type             VARCHAR(50) NULL,
    assigned_room_type             VARCHAR(50) NULL,
    booking_changes                VARCHAR(50) NULL,
    deposit_type                   VARCHAR(50) NULL,
    agent                          VARCHAR(50) NULL,
    company                        VARCHAR(50) NULL,
    days_in_waiting_list           VARCHAR(50) NULL,
    customer_type                  VARCHAR(50) NULL,
    adr                            VARCHAR(50) NULL,
    required_car_parking_spaces    VARCHAR(50) NULL,
    total_of_special_requests      VARCHAR(50) NULL,
    reservation_status             VARCHAR(50) NULL,
    reservation_status_date        VARCHAR(50) NULL,
    LoadedAt                       DATETIME2(0) NOT NULL
        CONSTRAINT DF_stg_hotel_bookings_raw_LoadedAt DEFAULT SYSDATETIME(),
    CONSTRAINT PK_stg_hotel_bookings_raw PRIMARY KEY CLUSTERED (SourceRowID)
);
GO

/* View with the 32 CSV columns only: BULK INSERT needs it because the
   table has an extra identity column that the file does not contain.   */
CREATE VIEW stg.v_hotel_bookings_raw_load
AS
SELECT hotel, is_canceled, lead_time, arrival_date_year, arrival_date_month,
       arrival_date_week_number, arrival_date_day_of_month,
       stays_in_weekend_nights, stays_in_week_nights, adults, children, babies,
       meal, country, market_segment, distribution_channel, is_repeated_guest,
       previous_cancellations, previous_bookings_not_canceled,
       reserved_room_type, assigned_room_type, booking_changes, deposit_type,
       agent, company, days_in_waiting_list, customer_type, adr,
       required_car_parking_spaces, total_of_special_requests,
       reservation_status, reservation_status_date
FROM stg.hotel_bookings_raw;
GO

/* ---------- 3. DIMENSIONS ---------- */
CREATE TABLE dw.DIM_DATE            -- arrival date, one row per calendar day
(
    DateKey                 INT           NOT NULL,   -- yyyymmdd ; -1 = Unknown
    FullDate                DATE          NULL,
    DayOfMonth              TINYINT       NULL,
    MonthNumber             TINYINT       NULL,
    MonthNameFR             NVARCHAR(12)  NOT NULL,
    QuarterNumber           TINYINT       NULL,
    YearNumber              SMALLINT      NULL,
    YearMonth               CHAR(7)       NOT NULL,   -- 'YYYY-MM'
    YearMonthKey            INT           NOT NULL,   -- yyyymm, for sorting
    WeekdayNumber           TINYINT       NULL,       -- 1 = Monday ... 7 = Sunday
    WeekdayNameFR           NVARCHAR(10)  NOT NULL,
    IsWeekend               BIT           NULL,
    YearCoverage            NVARCHAR(30)  NOT NULL,   -- partial / full year of data
    IsCommonPeriodAllYears  BIT           NOT NULL,   -- July-August (in all 3 years)
    CONSTRAINT PK_DIM_DATE PRIMARY KEY CLUSTERED (DateKey),
    CONSTRAINT UQ_DIM_DATE_FullDate UNIQUE (FullDate)
);

CREATE TABLE dw.DIM_HOTEL
(
    HotelKey     SMALLINT IDENTITY(1,1) NOT NULL,
    HotelName    VARCHAR(20)   NOT NULL,              -- source value
    HotelTypeFR  NVARCHAR(40)  NOT NULL,
    CONSTRAINT PK_DIM_HOTEL PRIMARY KEY CLUSTERED (HotelKey),
    CONSTRAINT UQ_DIM_HOTEL_HotelName UNIQUE (HotelName)
);

CREATE TABLE dw.DIM_DEPOSIT
(
    DepositKey         SMALLINT IDENTITY(1,1) NOT NULL,
    DepositType        VARCHAR(20)   NOT NULL,        -- source value
    DepositTypeFR      NVARCHAR(40)  NOT NULL,
    IsDepositRequired  BIT           NULL,
    IsRefundable       BIT           NULL,            -- NULL when no deposit / unknown
    CONSTRAINT PK_DIM_DEPOSIT PRIMARY KEY CLUSTERED (DepositKey),
    CONSTRAINT UQ_DIM_DEPOSIT_DepositType UNIQUE (DepositType)
);

CREATE TABLE dw.DIM_RESERVATION_STATUS
(
    StatusKey          SMALLINT IDENTITY(1,1) NOT NULL,
    ReservationStatus  VARCHAR(20)   NOT NULL,        -- source value
    StatusLabelFR      NVARCHAR(40)  NOT NULL,
    OutcomeGroupFR     NVARCHAR(40)  NOT NULL,
    CONSTRAINT PK_DIM_RESERVATION_STATUS PRIMARY KEY CLUSTERED (StatusKey),
    CONSTRAINT UQ_DIM_RESERVATION_STATUS UNIQUE (ReservationStatus)
);
GO

/* ---------- 4. FACT TABLE (grain: one row per source CSV record) ---------- */
CREATE TABLE dw.FACT_BOOKING
(
    BookingFactKey         INT IDENTITY(1,1) NOT NULL,
    SourceRowID            INT           NOT NULL,   -- lineage to stg / CSV line
    DateKey                INT           NOT NULL,   -- arrival date
    HotelKey               SMALLINT      NOT NULL,
    DepositKey             SMALLINT      NOT NULL,
    StatusKey              SMALLINT      NOT NULL,
    ReservationStatusDate  DATE          NULL,       -- date of the last status
    -- flags
    IsSourceCanceled       BIT           NOT NULL,   -- source is_canceled (cancel + no-show)
    IsStrictCanceled       BIT           NOT NULL,   -- reservation_status = 'Canceled'
    IsNoShow               BIT           NOT NULL,   -- reservation_status = 'No-Show'
    -- measures
    ADR                    DECIMAL(10,2) NOT NULL,
    LeadTime               SMALLINT      NOT NULL,
    TotalNights            SMALLINT      NOT NULL,
    Adults                 SMALLINT      NOT NULL,
    Children               SMALLINT      NOT NULL,
    Babies                 SMALLINT      NOT NULL,
    TotalGuests            SMALLINT      NOT NULL,
    EstimatedStayValue     DECIMAL(14,2) NOT NULL,   -- ADR x TotalNights (estimate, not revenue)
    -- data-quality flags (rows are flagged, never deleted)
    DQ_ZeroNights          BIT           NOT NULL,
    DQ_NoGuests            BIT           NOT NULL,
    DQ_ADRSuspect          BIT           NOT NULL,   -- ADR <= 0 or ADR > 1000
    DQ_ChildrenImputed     BIT           NOT NULL,   -- source 'NA' replaced by 0
    DQ_RepeatedSourceRow   BIT           NOT NULL,   -- identical to an earlier CSV row
    LoadedAt               DATETIME2(0)  NOT NULL
        CONSTRAINT DF_FACT_BOOKING_LoadedAt DEFAULT SYSDATETIME(),

    CONSTRAINT PK_FACT_BOOKING PRIMARY KEY CLUSTERED (BookingFactKey),
    CONSTRAINT UQ_FACT_BOOKING_SourceRowID UNIQUE (SourceRowID),
    CONSTRAINT FK_FACT_BOOKING_DATE    FOREIGN KEY (DateKey)    REFERENCES dw.DIM_DATE (DateKey),
    CONSTRAINT FK_FACT_BOOKING_HOTEL   FOREIGN KEY (HotelKey)   REFERENCES dw.DIM_HOTEL (HotelKey),
    CONSTRAINT FK_FACT_BOOKING_DEPOSIT FOREIGN KEY (DepositKey) REFERENCES dw.DIM_DEPOSIT (DepositKey),
    CONSTRAINT FK_FACT_BOOKING_STATUS  FOREIGN KEY (StatusKey)  REFERENCES dw.DIM_RESERVATION_STATUS (StatusKey),
    CONSTRAINT CK_FACT_BOOKING_Exclusive CHECK (NOT (IsStrictCanceled = 1 AND IsNoShow = 1)),
    CONSTRAINT CK_FACT_BOOKING_SourceFlag CHECK
        (IsSourceCanceled = CASE WHEN IsStrictCanceled = 1 OR IsNoShow = 1 THEN 1 ELSE 0 END),
    CONSTRAINT CK_FACT_BOOKING_NonNegative CHECK
        (LeadTime >= 0 AND TotalNights >= 0 AND Adults >= 0 AND Children >= 0 AND Babies >= 0)
);

CREATE NONCLUSTERED INDEX IX_FACT_BOOKING_DateKey    ON dw.FACT_BOOKING (DateKey);
CREATE NONCLUSTERED INDEX IX_FACT_BOOKING_HotelKey   ON dw.FACT_BOOKING (HotelKey);
CREATE NONCLUSTERED INDEX IX_FACT_BOOKING_DepositKey ON dw.FACT_BOOKING (DepositKey);
CREATE NONCLUSTERED INDEX IX_FACT_BOOKING_StatusKey  ON dw.FACT_BOOKING (StatusKey);
GO

PRINT 'Script 01 finished: schemas and tables created.';   -- skipped if the guard fired
SET NOEXEC OFF;
