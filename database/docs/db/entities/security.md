# Seguridad de usuarios, perfiles y permisos

## Acceso y autorización

- Cada persona puede tener una sola [cuenta global](../../../tables/07-create-table-app-user.sql). El correo de acceso es obligatorio, único y se guarda en minúsculas. [user_company](../../../tables/07-create-table-user-company.sql) vincula la cuenta con cada empresa autorizada y mantiene el estado y bloqueo locales.
- El [perfil](../../../tables/08-create-table-profile.sql) pertenece a una empresa y su nombre es único dentro de ella sin distinguir mayúsculas. Las claves compuestas de [user_profile](../../../tables/11-create-table-user-profile.sql) exigen que la vinculación y el perfil correspondan a la misma empresa.
- La sesión elige una empresa y un perfil activos. [has_effective_permission](../../../postgresql/01-authorization.sql) verifica los estados, los bloqueos y el permiso del perfil elegido. Consulta las [reglas de bloqueo y acceso](../../../postgresql/corporate.md#estado-de-la-cuenta).
- El backend identifica cada [permiso](../../../tables/09-create-table-permission.sql) por su código estable, por ejemplo `user.create`. El módulo coincide con el prefijo del código. [profile_permission](../../../tables/10-create-table-profile-permission.sql) admite una sola asignación por cada par de perfil y permiso.

## Autenticación

El usuario confirma su correo mediante un enlace antes del primer acceso. Después de cinco intentos fallidos consecutivos, el bloqueo dura 15 minutos. La tabla [account_token](../../../tables/19-create-table-account-token.sql) distingue la confirmación del correo, la selección de perfil, el cambio de contraseña y la recuperación. Cada comprobante se consume una vez.

La tabla [user_session](../../../tables/18-create-table-user-session.sql) admite una sola sesión sin revocar por cuenta en todas las empresas. El backend comprueba la contraseña y obtiene el contexto desde la sesión según la [guía de autenticación](../../../postgresql/authentication.md).

## Asignación y auditoría

- `user_profile` conserva una fila por usuario y perfil. Asignar un perfil crea la fila (`ASSIGN`) o reactiva la existente (`REACTIVATE`). Revocar una asignación la deja inactiva (`REVOKE`). Repetir una operación sin cambios devuelve `NOOP` y no genera un evento.
- La revocación de acceso a una empresa desactiva todos los perfiles de la cuenta en esa empresa. El bloqueo temporal conserva las asignaciones.
- [user_profile_audit](../../../tables/12-create-table-user-profile-audit.sql) guarda la empresa, usuario, perfil, actor, login de PostgreSQL y fecha de cada cambio efectivo en la misma transacción.
- Los [triggers de auditoría](../../../postgresql/08-audit.sql) registran también las altas y cambios de permisos y accesos por empresa, así como los eventos de cuenta, sesiones y recuperación. Los cinco historiales, incluido el corporativo, rechazan `UPDATE`, `DELETE` y `TRUNCATE`. Los [grupos de servicio](../../../security/README.md) carecen de acceso directo a las tablas.

La [guía de PostgreSQL](../../../postgresql/README.md) describe las operaciones disponibles y sus pruebas.
