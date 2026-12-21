/*
Script: 02-recommended-indexes.sql
Objetivo:
    Inventario canonico e idempotente de indices secundarios para relaciones,
    jerarquia, autenticacion, pertenencia tenant y permisos efectivos.

Notas:
    - No cambia reglas de negocio.
    - Ejecutar despues de crear todas las tablas core.
*/

SET NOCOUNT ON;
GO

/* Usuarios por persona y comprobacion de FK. */
IF NOT EXISTS (
    SELECT 1 FROM sys.indexes
    WHERE object_id = OBJECT_ID(N'dbo.AppUser')
      AND name = N'IX_AppUser_PersonId'
)
BEGIN
    CREATE NONCLUSTERED INDEX IX_AppUser_PersonId
    ON dbo.AppUser (PersonId)
    INCLUDE (UserId, Email, CompanyId, Status);
END;
GO

/* Usuarios activos por empresa. */
IF NOT EXISTS (
    SELECT 1 FROM sys.indexes
    WHERE object_id = OBJECT_ID(N'dbo.AppUser')
      AND name = N'IX_AppUser_Company_Status'
)
BEGIN
    CREATE NONCLUSTERED INDEX IX_AppUser_Company_Status
    ON dbo.AppUser (CompanyId, Status)
    INCLUDE (UserId, PersonId, Email);
END;
GO

/* Perfiles de un usuario por empresa y estado. */
IF NOT EXISTS (
    SELECT 1 FROM sys.indexes
    WHERE object_id = OBJECT_ID(N'dbo.UserProfile')
      AND name = N'IX_UserProfile_User_Company_Status'
)
BEGIN
    CREATE NONCLUSTERED INDEX IX_UserProfile_User_Company_Status
    ON dbo.UserProfile (UserId, CompanyId, Status)
    INCLUDE (ProfileId);
END;
GO

/* Asignaciones por perfil, empresa y estado. */
IF NOT EXISTS (
    SELECT 1 FROM sys.indexes
    WHERE object_id = OBJECT_ID(N'dbo.UserProfile')
      AND name = N'IX_UserProfile_Profile_Company_Status'
)
BEGIN
    CREATE NONCLUSTERED INDEX IX_UserProfile_Profile_Company_Status
    ON dbo.UserProfile (ProfileId, CompanyId, Status)
    INCLUDE (UserId);
END;
GO

/* Permisos activos de un perfil. */
IF NOT EXISTS (
    SELECT 1 FROM sys.indexes
    WHERE object_id = OBJECT_ID(N'dbo.ProfilePermission')
      AND name = N'IX_ProfilePermission_Profile_Status'
)
BEGIN
    CREATE NONCLUSTERED INDEX IX_ProfilePermission_Profile_Status
    ON dbo.ProfilePermission (ProfileId, Status)
    INCLUDE (PermissionId);
END;
GO

/* Catalogo de permisos por modulo y estado. */
IF NOT EXISTS (
    SELECT 1 FROM sys.indexes
    WHERE object_id = OBJECT_ID(N'dbo.Permission')
      AND name = N'IX_Permission_Module_Status'
)
BEGIN
    CREATE NONCLUSTERED INDEX IX_Permission_Module_Status
    ON dbo.Permission (ModuleCode, Status)
    INCLUDE (PermissionId, Code, Name);
END;
GO

/* Sucursales por empresa y estado. */
IF NOT EXISTS (
    SELECT 1 FROM sys.indexes
    WHERE object_id = OBJECT_ID(N'dbo.CompanyBranch')
      AND name = N'IX_CompanyBranch_Company_Status'
)
BEGIN
    CREATE NONCLUSTERED INDEX IX_CompanyBranch_Company_Status
    ON dbo.CompanyBranch (CompanyId, Status)
    INCLUDE (CompanyBranchId, EstablishmentCode, BranchName);
END;
GO

/* Puntos de emision por sucursal y estado. */
IF NOT EXISTS (
    SELECT 1 FROM sys.indexes
    WHERE object_id = OBJECT_ID(N'dbo.CompanyEmissionPoint')
      AND name = N'IX_CompanyEmissionPoint_Branch_Status'
)
BEGIN
    CREATE NONCLUSTERED INDEX IX_CompanyEmissionPoint_Branch_Status
    ON dbo.CompanyEmissionPoint (CompanyBranchId, Status)
    INCLUDE (CompanyEmissionPointId, EmissionPointCode, Name);
END;
GO

/* Clientes por empresa y estado. */
IF NOT EXISTS (
    SELECT 1 FROM sys.indexes
    WHERE object_id = OBJECT_ID(N'dbo.Client')
      AND name = N'IX_Client_Company_Status'
)
BEGIN
    CREATE NONCLUSTERED INDEX IX_Client_Company_Status
    ON dbo.Client (CompanyId, Status)
    INCLUDE (PersonId, DefaultBillingIdentificationId, CreditLimit, PaymentTermDays);
END;
GO

/* Hijos por padre. */
IF NOT EXISTS (SELECT 1 FROM sys.indexes WHERE object_id = OBJECT_ID(N'dbo.Company') AND name = N'IX_Company_ParentCompanyId')
    CREATE NONCLUSTERED INDEX IX_Company_ParentCompanyId ON dbo.Company (ParentCompanyId) WHERE ParentCompanyId IS NOT NULL;
GO

/* Identificaciones por persona y FK. */
IF NOT EXISTS (SELECT 1 FROM sys.indexes WHERE object_id = OBJECT_ID(N'dbo.PersonIdentification') AND name = N'IX_PersonIdentification_PersonId')
    CREATE NONCLUSTERED INDEX IX_PersonIdentification_PersonId ON dbo.PersonIdentification (PersonId);
GO

/* Referencias inversas a permisos. */
IF NOT EXISTS (SELECT 1 FROM sys.indexes WHERE object_id = OBJECT_ID(N'dbo.ProfilePermission') AND name = N'IX_ProfilePermission_PermissionId')
    CREATE NONCLUSTERED INDEX IX_ProfilePermission_PermissionId ON dbo.ProfilePermission (PermissionId);
GO

/* Clientes por persona y FK. */
IF NOT EXISTS (SELECT 1 FROM sys.indexes WHERE object_id = OBJECT_ID(N'dbo.Client') AND name = N'IX_Client_PersonId')
    CREATE NONCLUSTERED INDEX IX_Client_PersonId ON dbo.Client (PersonId);
GO

/* Historial de asignaciones por usuario, empresa y perfil, ordenado por fecha. */
IF NOT EXISTS (SELECT 1 FROM sys.indexes WHERE object_id = OBJECT_ID(N'dbo.UserProfileAudit') AND name = N'IX_UserProfileAudit_User_Company_Profile_OccurredAt')
    CREATE NONCLUSTERED INDEX IX_UserProfileAudit_User_Company_Profile_OccurredAt ON dbo.UserProfileAudit (UserId, CompanyId, ProfileId, OccurredAt DESC);
GO
