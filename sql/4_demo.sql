/*==============================================================================
  4_demo.sql
  Walks through Day 1 and Day 2 so you can see incremental loading in action!
==============================================================================*/

--------------------------------------------------------------------------------
-- DAY 1: Insert 4 sample claims (3 valid + 1 bad claim with negative amount)
--------------------------------------------------------------------------------
USE ClaimsOLTP;
GO

IF NOT EXISTS (SELECT 1 FROM dbo.Claims)
BEGIN
    DECLARE @Day1 DATETIME2(3) = DATEADD(DAY, -1, SYSUTCDATETIME());

    INSERT INTO dbo.Claims (MemberName, PlanType, ClaimStatus, BilledAmount, PaidAmount, LastUpdated)
    VALUES
        (N'Elena Rostova',  'PPO',  'Paid',      250.00, 180.00, @Day1),
        (N'Marcus Vance',   'HMO',  'Submitted', 500.00,   0.00, @Day1),
        (N'Priya Natarajan','HDHP', 'Paid',      800.00, 600.00, @Day1),
        (N'Bad Claim Row',  'PPO',  'Submitted', -99.00,   0.00, @Day1); -- Invalid!
END
GO

PRINT '--- DAY 1: Running ETL for the first time ---';
EXEC ClaimsReporting.dbo.usp_LoadClaims;
GO

--------------------------------------------------------------------------------
-- DAY 2: 1 existing claim gets Paid + 1 brand-new claim arrives
--------------------------------------------------------------------------------
USE ClaimsOLTP;
GO

DECLARE @Day2 DATETIME2(3) = SYSUTCDATETIME();

-- Update Marcus's claim from Submitted -> Paid (bumps LastUpdated!)
UPDATE dbo.Claims
SET ClaimStatus = 'Paid',
    PaidAmount  = 400.00,
    LastUpdated = @Day2
WHERE MemberName = N'Marcus Vance';

-- Insert 1 new claim
IF NOT EXISTS (SELECT 1 FROM dbo.Claims WHERE MemberName = N'David Kim')
BEGIN
    INSERT INTO dbo.Claims (MemberName, PlanType, ClaimStatus, BilledAmount, PaidAmount, LastUpdated)
    VALUES (N'David Kim', 'PPO', 'Paid', 320.00, 250.00, @Day2);
END
GO

PRINT '--- DAY 2: Running ETL again (ONLY the 2 changed/new rows are processed!) ---';
EXEC ClaimsReporting.dbo.usp_LoadClaims;
GO

--------------------------------------------------------------------------------
-- CHECK RESULTS
--------------------------------------------------------------------------------
USE ClaimsReporting;
GO

PRINT '=== 1. REPORTING TABLE (dbo.ClaimsReport) ===';
SELECT ClaimID, MemberName, PlanType, ClaimStatus, BilledAmount, PaidAmount
FROM dbo.ClaimsReport
ORDER BY ClaimID;

PRINT '=== 2. WATERMARK BOOKMARK (dbo.Watermark) ===';
SELECT TableName, LastLoadedAt FROM dbo.Watermark;

PRINT '=== 3. ERROR LOG (dbo.ErrorLog) ===';
SELECT ErrorID, ClaimID, ErrorType, ErrorMessage FROM dbo.ErrorLog;

PRINT '=== 4. SQL SERVER AGENT JOB ===';
SELECT name AS JobName, enabled AS IsEnabled
FROM msdb.dbo.sysjobs
WHERE name = N'Nightly_Claims_Load';
GO
