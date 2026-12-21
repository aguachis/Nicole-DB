# Seguridad de usuarios, perfiles y permisos

## Acceso y autorización

- `AppUser` vincula la identidad de acceso con `Person` y una sola `Company`. El correo de acceso es obligatorio y único. `Username` es un alias opcional cuya unicidad se puede habilitar por separado. [DDL de AppUser](../../../tables/07-create-table-app-user.sql) · [Índice optativo](../../../tables/indexes/01-app-user-unique-username-filtered.sql)
- `Profile` pertenece a una empresa y su nombre es único dentro de ella. Las claves foráneas compuestas de `UserProfile` garantizan que el usuario y el perfil asignado pertenezcan a la misma empresa. [DDL de Profile](../../../tables/08-create-table-profile.sql) · [DDL de UserProfile](../../../tables/11-create-table-user-profile.sql)
- La sesión elige un solo perfil activo. `fn_HasEffectivePermission` comprueba el permiso para el `UserId`, `CompanyId` y `ProfileId` seleccionados. Requiere un usuario activo y desbloqueado, una empresa, un perfil y un permiso activos, y asignaciones activas entre usuario y perfil y entre perfil y permiso. [Función de autorización](../../../procedures/registry-client/20260905_006_registry_client_authorization_helpers.sql)
- El backend identifica cada permiso por su `Permission.Code` estable, por ejemplo `user.create`. `ModuleCode` agrupa los permisos por módulo. `ProfilePermission` admite una sola asignación por cada par de perfil y permiso. [DDL de Permission](../../../tables/09-create-table-permission.sql) · [DDL de ProfilePermission](../../../tables/10-create-table-profile-permission.sql)

## Asignación y auditoría

- `UserProfile` conserva una sola fila por usuario y perfil. Asignar un perfil crea la fila (`ASSIGN`) o reactiva la existente (`REACTIVATE`). Revocar una asignación la deja inactiva (`REVOKE`). Repetir una operación sin cambios devuelve `NOOP` y no genera un evento.
- Se rechaza revocar el último perfil activo de un usuario activo. También se rechaza desactivar un perfil si el cambio dejaría a un usuario activo sin otro perfil activo.
- `UserProfileAudit` guarda la empresa, usuario, perfil, actor y fecha UTC de cada cambio efectivo. La asignación y el evento se escriben en la misma transacción. El trigger rechaza `UPDATE` y `DELETE`, las claves foráneas carecen de borrado en cascada y el rol de aplicación tiene denegada la escritura directa. [DDL de auditoría](../../../tables/12-create-table-user-profile-audit.sql) · [Permisos del rol](../../../security/20260905_001_centralizar_registro_global_clientes_grants.sql)

Los procedimientos y sus resultados se documentan en los contratos de [mantenimiento de usuarios y asignaciones](../integrations/INTEGRACION_API_USER_SECURITY_MAINTENANCE.md) y [administración de perfiles](../integrations/INTEGRACION_API_PROFILES.md).
