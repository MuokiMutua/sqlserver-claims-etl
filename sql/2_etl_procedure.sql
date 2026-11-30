/*==============================================================================
  2_etl_procedure.sql
  Creates ONE simple stored procedure: dbo.usp_LoadClaims

  What it does every time it runs:
    Step 1: Read our bookmark (LastLoadedAt) from dbo.Watermark
    Step 2: Find new/changed claims (LastUpdated > LastLoadedAt)
    Step 3: Log any bad claims (negative amounts or Paid > Billed) to dbo.ErrorLog
    Step 4: MERGE valid claims into dbo.ClaimsReport (Insert new, Update existing)
    Step 5: Move the bookmark (dbo.Watermark) forward to the newest LastUpdated
==============================================================================*/
USE ClaimsReporting;
GO

CREATE OR ALTER PROCEDURE dbo.usp_LoadClaims
AS
BEGIN
    SET NOCOUNT ON;

    DECLARE @LastLoadedAt DATETIME2(3);
    DECLARE @NewWatermark DATETIME2(3);
    DECLARE @BadRows      INT = 0;
    DECLARE @MergedRows   INT = 0;

    BEGIN TRY
        -- STEP 1: Read our bookmark
        SELECT @LastLoadedAt = LastLoadedAt
        FROM dbo.Watermark
        WHERE TableName = 'Claims';

        -- STEP 2: Grab only rows that changed since the bookmark into a temp table
        SELECT ClaimID, MemberName, PlanType, ClaimStatus, BilledAmount, PaidAmount, LastUpdated
        INTO #ChangedClaims
        FROM ClaimsOLTP.dbo.Claims
        WHERE LastUpdated > @LastLoadedAt;

        -- If nothing changed, we're done!
        IF NOT EXISTS (SELECT 1 FROM #ChangedClaims)
        BEGIN
            PRINT 'No new or updated claims since ' + CONVERT(VARCHAR(23), @LastLoadedAt, 121);
            RETURN;
        END

        SELECT @NewWatermark = MAX(LastUpdated) FROM #ChangedClaims;

        BEGIN TRANSACTION;

            -- STEP 3: Log bad claims into ErrorLog instead of crashing the job
            INSERT INTO dbo.ErrorLog (ClaimID, ErrorType, ErrorMessage)
            SELECT
                ClaimID,
                'BadData',
                CASE
                    WHEN BilledAmount < 0 OR PaidAmount < 0 THEN 'Negative dollar amount'
                    WHEN PaidAmount > BilledAmount          THEN 'PaidAmount is greater than BilledAmount'
                END
            FROM #ChangedClaims
            WHERE BilledAmount < 0
               OR PaidAmount   < 0
               OR PaidAmount   > BilledAmount;

            SET @BadRows = @@ROWCOUNT;

            -- STEP 4: MERGE valid claims into ClaimsReport (Insert new, Update changed)
            MERGE dbo.ClaimsReport AS target
            USING (
                SELECT *
                FROM #ChangedClaims
                WHERE BilledAmount >= 0
                  AND PaidAmount   >= 0
                  AND PaidAmount   <= BilledAmount
            ) AS source
            ON target.ClaimID = source.ClaimID

            WHEN MATCHED THEN
                UPDATE SET
                    target.MemberName   = source.MemberName,
                    target.PlanType     = source.PlanType,
                    target.ClaimStatus  = source.ClaimStatus,
                    target.BilledAmount = source.BilledAmount,
                    target.PaidAmount   = source.PaidAmount,
                    target.LastUpdated  = source.LastUpdated,
                    target.LoadedAt     = SYSUTCDATETIME()

            WHEN NOT MATCHED THEN
                INSERT (ClaimID, MemberName, PlanType, ClaimStatus, BilledAmount, PaidAmount, LastUpdated)
                VALUES (source.ClaimID, source.MemberName, source.PlanType, source.ClaimStatus,
                        source.BilledAmount, source.PaidAmount, source.LastUpdated);

            SET @MergedRows = @@ROWCOUNT;

            -- STEP 5: Advance our bookmark so we never re-process these rows again
            UPDATE dbo.Watermark
            SET LastLoadedAt = @NewWatermark
            WHERE TableName = 'Claims';

        COMMIT TRANSACTION;

        PRINT CONCAT('ETL Succeeded! Loaded/Updated = ', @MergedRows, ' | Bad rows logged = ', @BadRows);
    END TRY
    BEGIN CATCH
        -- If anything unexpected breaks, roll back and record the SQL error
        IF @@TRANCOUNT > 0 ROLLBACK TRANSACTION;

        INSERT INTO dbo.ErrorLog (ErrorType, ErrorMessage)
        VALUES ('SQLError', ERROR_MESSAGE());

        THROW; -- Re-throw so SQL Server Agent knows the job failed
    END CATCH
END
GO

PRINT 'Stored procedure dbo.usp_LoadClaims created.';
GO
