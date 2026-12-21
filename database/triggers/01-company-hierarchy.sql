/* Serialize hierarchy writes and check every inserted row against its ancestors. */
SET ANSI_NULLS ON;
GO
SET QUOTED_IDENTIFIER ON;
GO
CREATE TRIGGER dbo.TR_Company_AcyclicHierarchy ON dbo.Company
AFTER INSERT, UPDATE
AS
BEGIN
    SET NOCOUNT ON;
    IF NOT UPDATE(ParentCompanyId) RETURN;

    DECLARE @LockResult int;
    EXEC @LockResult = sys.sp_getapplock
        @Resource = N'dbo.Company.ParentHierarchy', @LockMode = 'Exclusive',
        @LockOwner = 'Transaction', @LockTimeout = 30000;
    IF @LockResult < 0
        THROW 51420, 'Unable to acquire the company hierarchy lock.', 1;

    DECLARE @Cycle bit = 0;
    ;WITH Ancestors AS
    (
        SELECT i.CompanyId AS OriginId, i.ParentCompanyId AS AncestorId,
               CAST(N'|' + CONVERT(nvarchar(36), i.CompanyId) + N'|' AS nvarchar(max)) AS Visited
        FROM inserted AS i WHERE i.ParentCompanyId IS NOT NULL
        UNION ALL
        SELECT a.OriginId, c.ParentCompanyId,
               CAST(a.Visited + CONVERT(nvarchar(36), c.CompanyId) + N'|' AS nvarchar(max))
        FROM Ancestors AS a
        JOIN dbo.Company AS c WITH (READCOMMITTEDLOCK) ON c.CompanyId = a.AncestorId
        WHERE c.ParentCompanyId IS NOT NULL
          AND CHARINDEX(N'|' + CONVERT(nvarchar(36), c.CompanyId) + N'|', a.Visited) = 0
    )
    SELECT TOP (1) @Cycle = 1 FROM Ancestors
    WHERE CHARINDEX(N'|' + CONVERT(nvarchar(36), AncestorId) + N'|', Visited) > 0
    OPTION (MAXRECURSION 0);
    IF @Cycle = 1
        THROW 51421, 'Company parent assignment creates a hierarchy cycle.', 1;
END;
GO
