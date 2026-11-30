# Insurance Claims T-SQL ETL (SQL Server + Docker)

A clean, beginner-friendly **T-SQL incremental ETL pipeline** running on **Microsoft SQL Server 2022 in Docker** with **SQL Server Agent** enabled.

It simulates a healthcare insurer's nightly load from a live claims system (`ClaimsOLTP`) into a separate reporting database (`ClaimsReporting`) using **watermark-based incremental loading**, **stored procedures (`MERGE`)**, **error logging**, and a **scheduled SQL Server Agent job**.

---

## Architecture (Mermaid)

```mermaid
flowchart LR
    %% ==========================================
    %% 1. LIVE SOURCE DATABASE
    %% ==========================================
    subgraph OLTP ["ClaimsOLTP (Live System)"]
        direction TB
        SRC[("dbo.Claims<br/>(indexed LastUpdated)")]
    end

    %% ==========================================
    %% 2. NIGHTLY T-SQL ETL & REPORTING
    %% ==========================================
    subgraph ETL ["ClaimsReporting (Nightly T-SQL ETL)"]
        direction LR
        AGENT(["SQL Server Agent<br/>Nightly_Claims_Load<br/>(Daily 2:00 AM)"])
        PROC[["dbo.usp_LoadClaims<br/>(Stored Procedure)"]]
        WM[("dbo.Watermark<br/>(1-Row Bookmark)")]
        ERR[("dbo.ErrorLog<br/>(Bad Data & SQL Errors)")]
        TGT[("dbo.ClaimsReport<br/>(Clean Reporting Table)")]
    end

    %% ==========================================
    %% CONNECTIONS & FLOW HIERARCHY
    %% ==========================================
    %% Control & Watermark State (Dashed Arrows)
    AGENT -.->|"Triggers nightly"| PROC
    WM -.->|"1. Read LastLoadedAt"| PROC
    PROC -.->|"5. Advance bookmark<br/>(atomic transaction)"| WM

    %% Primary Data Path (Thick Arrows)
    SRC ==>|"2. Extract WHERE<br/>LastUpdated > LastLoadedAt"| PROC
    PROC ==>|"4. MERGE valid rows<br/>(Insert new, Update changed)"| TGT

    %% Error Quarantine Path (Standard Arrow)
    PROC -->|"3. Isolate invalid rows<br/>(negative / Paid > Billed)"| ERR

    %% ==========================================
    %% SEMANTIC STYLING (HIGH CONTRAST)
    %% ==========================================
    classDef source fill:#E0F2FE,stroke:#0284C7,stroke-width:2px,color:#0C4A6E
    classDef trigger fill:#EEF2FF,stroke:#4338CA,stroke-width:2px,color:#1E1B4B
    classDef proc fill:#F3E8FF,stroke:#7E22CE,stroke-width:2px,color:#3B0764
    classDef state fill:#FEF3C7,stroke:#D97706,stroke-width:2px,color:#78350F
    classDef target fill:#DCFCE7,stroke:#15803D,stroke-width:2px,color:#14532D
    classDef error fill:#FEE2E2,stroke:#DC2626,stroke-width:2px,color:#7F1D1D

    class SRC source
    class AGENT trigger
    class PROC proc
    class WM state
    class TGT target
    class ERR error
```

---

## How Incremental Watermark Loading Works

Instead of copying the entire `Claims` table every night, `dbo.Watermark` acts as a **bookmark** that remembers the newest `LastUpdated` timestamp already copied.

```mermaid
sequenceDiagram
    autonumber

    %% ==========================================
    %% PARTICIPANT BOUNDARIES
    %% ==========================================
    box rgb(224, 242, 254) Live Source System
        participant OLTP as ClaimsOLTP.dbo.Claims
    end

    box rgb(243, 232, 255) ClaimsReporting (Nightly ETL)
        participant PROC as dbo.usp_LoadClaims
        participant WM as dbo.Watermark
        participant ERR as dbo.ErrorLog
        participant RPT as dbo.ClaimsReport
    end

    %% ==========================================
    %% DAY 1: INITIAL LOAD & QUARANTINE
    %% ==========================================
    rect rgba(254, 243, 199, 0.35)
        Note over OLTP,RPT: Day 1 — Initial Load (4 claims: 3 valid, 1 negative)
        activate PROC
        PROC->>WM: Read bookmark (1900-01-01)
        PROC->>OLTP: SELECT WHERE LastUpdated > 1900-01-01 (4 rows)
        PROC->>ERR: Log Claim #4 (-$99.00)
        PROC->>RPT: MERGE 3 valid claims (3 Inserted)
        PROC->>WM: Save bookmark = Day 1 timestamp
        deactivate PROC
    end

    %% ==========================================
    %% DAY 2: INCREMENTAL DELTA LOAD
    %% ==========================================
    rect rgba(220, 252, 231, 0.35)
        Note over OLTP,RPT: Day 2 — Incremental Delta (1 updated, 1 new)
        activate PROC
        PROC->>WM: Read bookmark (Day 1 timestamp)
        PROC->>OLTP: SELECT WHERE LastUpdated > Day 1 (ONLY 2 rows!)
        PROC->>RPT: MERGE 2 rows (1 Updated, 1 Inserted)
        PROC->>WM: Save bookmark = Day 2 timestamp
        deactivate PROC
    end
```

---

## Data Model (4 Tables Total)

```mermaid
erDiagram
    direction LR

    %% ==========================================
    %% 1. LIVE SOURCE TABLE (BLUE)
    %% ==========================================
    CLAIMS_OLTP {
        int ClaimID PK
        nvarchar MemberName
        varchar PlanType
        varchar ClaimStatus
        decimal BilledAmount
        decimal PaidAmount
        datetime2 LastUpdated "Watermark column"
    }

    %% ==========================================
    %% 2. CLEAN REPORTING TARGET (GREEN)
    %% ==========================================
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

    %% ==========================================
    %% 3. ERROR QUARANTINE TABLE (RED)
    %% ==========================================
    ERROR_LOG {
        int ErrorID PK
        int ClaimID
        varchar ErrorType
        nvarchar ErrorMessage
        datetime2 LoggedAt
    }

    %% ==========================================
    %% 4. ETL CONTROL STATE (AMBER)
    %% ==========================================
    WATERMARK {
        varchar TableName PK
        datetime2 LastLoadedAt
    }

    %% ==========================================
    %% RELATIONSHIPS
    %% ==========================================
    CLAIMS_OLTP ||--o| CLAIMS_REPORT : "valid rows MERGEd"
    CLAIMS_OLTP ||--o{ ERROR_LOG     : "bad rows logged"

    %% ==========================================
    %% SEMANTIC STYLING (HIGH CONTRAST)
    %% ==========================================
    classDef source fill:#E0F2FE,stroke:#0284C7,stroke-width:2px,color:#0C4A6E
    classDef target fill:#DCFCE7,stroke:#15803D,stroke-width:2px,color:#14532D
    classDef error fill:#FEE2E2,stroke:#DC2626,stroke-width:2px,color:#7F1D1D
    classDef state fill:#FEF3C7,stroke:#D97706,stroke-width:2px,color:#78350F

    class CLAIMS_OLTP source
    class CLAIMS_REPORT target
    class ERROR_LOG error
    class WATERMARK state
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
