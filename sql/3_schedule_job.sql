/*==============================================================================
  3_schedule_job.sql
  Creates a SQL Server Agent job named 'Nightly_Claims_Load' that runs
  EXEC ClaimsReporting.dbo.usp_LoadClaims every night at 2:00 AM.
==============================================================================*/
USE msdb;
GO

-- Clean up old job/schedule if re-running this script
IF EXISTS (SELECT 1 FROM msdb.dbo.sysjobs WHERE name = N'Nightly_Claims_Load')
    EXEC msdb.dbo.sp_delete_job @job_name = N'Nightly_Claims_Load', @delete_unused_schedule = 1;

DECLARE @OldSched INT;
WHILE EXISTS (SELECT 1 FROM msdb.dbo.sysschedules WHERE name = N'Every_Night_2AM')
BEGIN
    SELECT TOP 1 @OldSched = schedule_id FROM msdb.dbo.sysschedules WHERE name = N'Every_Night_2AM';
    EXEC msdb.dbo.sp_delete_schedule @schedule_id = @OldSched, @force_delete = 1;
END
GO

DECLARE @JobId BINARY(16);
DECLARE @ScheduleId INT;

-- 1. Create the job
EXEC msdb.dbo.sp_add_job
    @job_name    = N'Nightly_Claims_Load',
    @enabled     = 1,
    @description = N'Copies new/updated claims from ClaimsOLTP to ClaimsReporting nightly.',
    @job_id      = @JobId OUTPUT;

-- 2. Tell the job what SQL command to run
EXEC msdb.dbo.sp_add_jobstep
    @job_id        = @JobId,
    @step_name     = N'Run usp_LoadClaims',
    @subsystem     = N'TSQL',
    @database_name = N'ClaimsReporting',
    @command       = N'EXEC dbo.usp_LoadClaims;';

-- 3. Schedule it daily at 02:00:00 AM
EXEC msdb.dbo.sp_add_schedule
    @schedule_name     = N'Every_Night_2AM',
    @freq_type         = 4,      -- Daily
    @freq_interval     = 1,      -- Every 1 day
    @active_start_time = 20000,  -- 02:00:00
    @schedule_id       = @ScheduleId OUTPUT;

-- 4. Attach the schedule to the job and target this server
EXEC msdb.dbo.sp_attach_schedule @job_id = @JobId, @schedule_id = @ScheduleId;
EXEC msdb.dbo.sp_add_jobserver   @job_id = @JobId, @server_name = N'(local)';

PRINT 'SQL Agent job Nightly_Claims_Load scheduled for 2:00 AM daily.';
GO
