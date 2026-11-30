/*==============================================================================
  1_setup.sql
  Creates 2 databases and 4 simple tables:
    1. ClaimsOLTP.dbo.Claims          (Source: live claims)
    2. ClaimsReporting.dbo.ClaimsReport (Target: clean reporting copy)
    3. ClaimsReporting.dbo.Watermark    (1-row bookmark of last loaded time)
    4. ClaimsReporting.dbo.ErrorLog     (Logs bad rows or SQL errors)
==============================================================================*/
USE master;
GO

IF DB_ID('ClaimsOLTP') IS NULL      CREATE DATABASE ClaimsOLTP;
IF DB_ID('ClaimsReporting') IS NULL CREATE DATABASE ClaimsReporting;
GO

-- 1. SOURCE TABLE (Live claims system)
USE ClaimsOLTP;
GO

IF OBJECT_ID('dbo.Claims', 'U') IS NULL
BEGIN
    CREATE TABLE dbo.Claims (
        ClaimID      INT IDENTITY(1,1) PRIMARY KEY,
        MemberName   NVARCHAR(100) NOT NULL,
        PlanType     VARCHAR(20)   NOT NULL,  -- PPO, HMO, HDHP
        ClaimStatus  VARCHAR(20)   NOT NULL,  -- Submitted, Paid, Denied
        BilledAmount DECIMAL(10,2) NOT NULL,
        PaidAmount   DECIMAL(10,2) NOT NULL,
        LastUpdated  DATETIME2(3)  NOT NULL DEFAULT SYSUTCDATETIME() -- Watermark column!
    );

    -- Index on LastUpdated so incremental queries are fast
    CREATE INDEX IX_Claims_LastUpdated ON dbo.Claims (LastUpdated);
END
GO

-- 2. TARGET REPORTING TABLE + CONTROL TABLES
USE ClaimsReporting;
GO

IF OBJECT_ID('dbo.ClaimsReport', 'U') IS NULL
BEGIN
    CREATE TABLE dbo.ClaimsReport (
        ClaimID      INT PRIMARY KEY,
        MemberName   NVARCHAR(100) NOT NULL,
        PlanType     VARCHAR(20)   NOT NULL,
        ClaimStatus  VARCHAR(20)   NOT NULL,
        BilledAmount DECIMAL(10,2) NOT NULL,
        PaidAmount   DECIMAL(10,2) NOT NULL,
        LastUpdated  DATETIME2(3)  NOT NULL,
        LoadedAt     DATETIME2(3)  NOT NULL DEFAULT SYSUTCDATETIME()
    );
END
GO

-- 3. WATERMARK TABLE (Our "bookmark" — remembers where the last load stopped)
IF OBJECT_ID('dbo.Watermark', 'U') IS NULL
BEGIN
    CREATE TABLE dbo.Watermark (
        TableName    VARCHAR(50)  PRIMARY KEY,
        LastLoadedAt DATETIME2(3) NOT NULL
    );

    -- Start at 1900-01-01 so the very first run loads everything
    INSERT INTO dbo.Watermark (TableName, LastLoadedAt)
    VALUES ('Claims', '1900-01-01');
END
GO

-- 4. ERROR LOG TABLE (Stores bad data or unexpected SQL errors)
IF OBJECT_ID('dbo.ErrorLog', 'U') IS NULL
BEGIN
    CREATE TABLE dbo.ErrorLog (
        ErrorID      INT IDENTITY(1,1) PRIMARY KEY,
        ClaimID      INT           NULL,
        ErrorType    VARCHAR(30)   NOT NULL, -- 'BadData' or 'SQLError'
        ErrorMessage NVARCHAR(500) NOT NULL,
        LoggedAt     DATETIME2(3)  NOT NULL DEFAULT SYSUTCDATETIME()
    );
END
GO

PRINT 'Setup complete: 2 databases and 4 tables ready.';
GO
