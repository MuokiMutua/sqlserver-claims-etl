# One-command runner for the simplified Claims T-SQL ETL project
$ErrorActionPreference = "Stop"
$Password = if ($env:MSSQL_SA_PASSWORD) { $env:MSSQL_SA_PASSWORD } else { "ClaimsEtl!2026" }

function Run-Sql($file) {
    Write-Host "`n=== Running $file ===" -ForegroundColor Cyan
    docker exec claims-sqlserver /opt/mssql-tools18/bin/sqlcmd -C -S localhost -U sa -P $Password -b -i "/sql/$file"
    if ($LASTEXITCODE -ne 0) { throw "Failed running $file" }
}

Write-Host "1. Starting SQL Server in Docker..." -ForegroundColor Green
docker compose up -d

Write-Host "2. Waiting for SQL Server to be ready..." -ForegroundColor Green
while ((docker inspect --format '{{.State.Health.Status}}' claims-sqlserver 2>$null) -ne "healthy") {
    Start-Sleep -Seconds 3
}

Write-Host "3. Waiting for SQL Server Agent to finish starting..." -ForegroundColor Green
while ($true) {
    docker exec claims-sqlserver /opt/mssql-tools18/bin/sqlcmd -C -S localhost -U sa -P $Password -b -Q "EXEC msdb.dbo.sp_is_sqlagent_starting;" 2>&1 | Out-Null
    if ($LASTEXITCODE -eq 0) { break }
    Start-Sleep -Seconds 2
}

# Run our 4 simple SQL files in order
Run-Sql "1_setup.sql"
Run-Sql "2_etl_procedure.sql"
Run-Sql "3_schedule_job.sql"
Run-Sql "4_demo.sql"

Write-Host "`nDone! Everything ran cleanly." -ForegroundColor Green
