# Insurance Claims T-SQL ETL (SQL Server + Docker)

A clean, beginner-friendly **T-SQL incremental ETL pipeline** running on **Microsoft SQL Server 2022 in Docker** with **SQL Server Agent** enabled.

It simulates a healthcare insurer's nightly load from a live claims system (`ClaimsOLTP`) into a separate reporting database (`ClaimsReporting`) using **watermark-based incremental loading**, **stored procedures (`MERGE`)**, **error logging**, and a **scheduled SQL Server Agent job**.

---

## Architecture (Mermaid)

```mermaid
flowchart LR
    subgraph OLTP["ClaimsOLTP (Live System)"]
        SRC["dbo.Claims\n(indexed LastUpdated)"]
    end

    subgraph ETL["ClaimsReporting (Nightly T-SQL ETL)"]
        AGENT["SQL Server Agent\nNightly_Claims_Load\n(Daily 2:00 AM)"]
        PROC["dbo.usp_LoadClaims\n(Stored Procedure)"]
        WM[("dbo.Watermark\n(1-Row Bookmark)")]
        ERR[("dbo.ErrorLog\n(Bad Data & SQL Errors)")]
        TGT[("dbo.ClaimsReport\n(Clean Reporting Table)")]
    end

    AGENT -->|"Triggers nightly"| PROC
    WM -.->|"1. Read LastLoadedAt"| PROC
    SRC -->|"2. Extract WHERE\nLastUpdated > LastLoadedAt"| PROC
    PROC -->|"3. Isolate invalid rows\n(negative / Paid > Billed)"| ERR
    PROC -->|"4. MERGE valid rows\n(Insert new, Update changed)"| TGT
    PROC -->|"5. Advance bookmark\n(atomic transaction)"| WM
```

---

## How Incremental Watermark Loading Works

Instead of copying the entire `Claims` table every night, `dbo.Watermark` acts as a **bookmark** that remembers the newest `LastUpdated` timestamp already copied.

```mermaid
sequenceDiagram
    autonumber
    participant OLTP as ClaimsOLTP.dbo.Claims
    participant PROC as dbo.usp_LoadClaims
    participant WM as dbo.Watermark
    participant ERR as dbo.ErrorLog
    participant RPT as dbo.ClaimsReport

    Note over OLTP,RPT: Day 1 — Initial Load (4 claims: 3 valid, 1 negative)
    PROC->>WM: Read bookmark (1900-01-01)
    PROC->>OLTP: SELECT WHERE LastUpdated > 1900-01-01 (4 rows)
    PROC->>ERR: Log Claim #4 (-$99.00)
    PROC->>RPT: MERGE 3 valid claims (3 Inserted)
    PROC->>WM: Save bookmark = Day 1 timestamp

    Note over OLTP,RPT: Day 2 — Incremental Delta (1 updated, 1 new)
    PROC->>WM: Read bookmark (Day 1 timestamp)
    PROC->>OLTP: SELECT WHERE LastUpdated > Day 1 (ONLY 2 rows!)
    PROC->>RPT: MERGE 2 rows (1 Updated, 1 Inserted)
    PROC->>WM: Save bookmark = Day 2 timestamp
```

---

## Data Model (4 Tables Total)

```mermaid
erDiagram
    CLAIMS_OLTP {
        int ClaimID PK
        nvarchar MemberName
        varchar PlanType
        varchar ClaimStatus
        decimal BilledAmount
        decimal PaidAmount
        datetime2 LastUpdated "Watermark column"
    }

    CLAIMS_REPORT {
        int ClaimID PK
        nvarchar MemberName
        varchar PlanType
        varchar ClaimStatus
        decimal BilledAmount
        decimal PaidAmount
        datetime2 LastUpdated
        datetime2 LoadedAt
    }

    WATERMARK {
        varchar TableName PK
        datetime2 LastLoadedAt
    }

    ERROR_LOG {
        int ErrorID PK
        int ClaimID
        varchar ErrorType
        nvarchar ErrorMessage
        datetime2 LoggedAt
    }

    CLAIMS_OLTP ||--o| CLAIMS_REPORT : "valid rows MERGEd"
    CLAIMS_OLTP ||--o{ ERROR_LOG : "bad rows logged"
```

---

## Project Structure

```text
.
├── docker-compose.yml       # SQL Server 2022 Developer + SQL Server Agent
├── run.ps1                  # One-command setup & Day 1 / Day 2 demo
└── sql/
    ├── 1_setup.sql          # Creates ClaimsOLTP, ClaimsReporting, and the 4 tables
    ├── 2_etl_procedure.sql  # Creates dbo.usp_LoadClaims (watermark + MERGE + TRY/CATCH)
    ├── 3_schedule_job.sql   # Creates SQL Server Agent job Nightly_Claims_Load (2:00 AM)
    └── 4_demo.sql           # Runs Day 1 + Day 2 incremental demo & prints results
```

---

## Quick Start

### Prerequisites
- [Docker Desktop](https://www.docker.com/products/docker-desktop/) running locally

### Run Everything in One Command (Windows PowerShell)
```powershell
.\run.ps1
```

### Expected Output
```text
--- DAY 1: Running ETL for the first time ---
ETL Succeeded! Loaded/Updated = 3 | Bad rows logged = 1

--- DAY 2: Running ETL again (ONLY the 2 changed/new rows are processed!) ---
ETL Succeeded! Loaded/Updated = 2 | Bad rows logged = 0
```

### Trigger the Nightly SQL Agent Job Manually
```powershell
docker exec claims-sqlserver /opt/mssql-tools18/bin/sqlcmd -C -S localhost -U sa -P "ClaimsEtl!2026" -Q "EXEC msdb.dbo.sp_start_job @job_name = N'Nightly_Claims_Load';"
```

### Tear Down
```powershell
docker compose down -v
```

---

## Technologies Used

| Technology | Role in This Project |
|---|---|
| **Docker & Docker Compose** | Runs SQL Server 2022 + SQL Agent in an isolated container with zero local DB installation. |
| **SQL Server 2022** | Hosts both the source transactional DB (`ClaimsOLTP`) and target reporting DB (`ClaimsReporting`). |
| **T-SQL** | Implements the stored procedure (`usp_LoadClaims`), temp tables, `MERGE` upserts, transactions, and `TRY/CATCH` error handling. |
| **Watermark Pattern** | Indexed `LastUpdated` column + `dbo.Watermark` bookmark so nightly loads only extract new/modified rows. |
| **SQL Server Agent (`msdb`)** | Native scheduler running `Nightly_Claims_Load` daily at `02:00 AM`. |
| **`sqlcmd` + PowerShell** | Automates container startup, readiness checks, and SQL script deployment (`run.ps1`). |
