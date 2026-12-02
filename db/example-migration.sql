-- Example of the migration style used by the project (generic, not a real migration).
--   * idempotent: safe to run twice
--   * additive: never drops tables or deletes rows
--   * self-checking: shows state before and prints what it changed
-- Target: Azure SQL / SQL Server.

-- 1) Show the state BEFORE the change.
SELECT
    CASE WHEN COL_LENGTH(N'dbo.message_log', N'opportunity_id') IS NULL THEN N'missing' ELSE N'ok' END AS column_opportunity_id;

-- 2) Add the column only if it is missing.
IF OBJECT_ID(N'dbo.message_log', N'U') IS NULL
BEGIN
    PRINT N'Table dbo.message_log does not exist yet. Nothing to do.';
END
ELSE IF COL_LENGTH(N'dbo.message_log', N'opportunity_id') IS NULL
BEGIN
    ALTER TABLE dbo.message_log ADD opportunity_id INT NULL;
    PRINT N'Added dbo.message_log.opportunity_id.';
END
ELSE
BEGIN
    PRINT N'dbo.message_log.opportunity_id already exists.';
END;
GO

-- 3) Index only if missing.
IF NOT EXISTS (SELECT 1 FROM sys.indexes WHERE name = N'ix_message_log_opportunity_id' AND object_id = OBJECT_ID(N'dbo.message_log'))
   AND COL_LENGTH(N'dbo.message_log', N'opportunity_id') IS NOT NULL
BEGIN
    CREATE INDEX ix_message_log_opportunity_id ON dbo.message_log (opportunity_id);
    PRINT N'Created index ix_message_log_opportunity_id.';
END;
GO
