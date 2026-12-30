# Seguridad de usuarios, perfiles y permisos

## Acceso y autorización

- Cada usuario inicia sesión con una [cuenta global](../../../tables/07-create-table-app-user.sql). El correo de acceso es obligatorio, único y se guarda en minúsculas. [user_company](../../../tables/07-create-table-user-company.sql) vincula la cuenta con cada empresa autorizada y mantiene el estado y bloqueo locales. Su `person_id` referencia una persona de esa empresa. Solo un vínculo activo puede ocupar la ficha, incluso si está bloqueado. La cuenta conserva sus propios nombres con independencia de las fichas locales.
- El [perfil](../../../tables/08-create-table-profile.sql) pertenece a una empresa y su nombre es único dentro de ella sin distinguir mayúsculas. Las claves compuestas de [user_profile](../../../tables/11-create-table-user-profile.sql) exigen que la vinculación y el perfil correspondan a la misma empresa.
- La sesión `PERSONAL` carece de empresa y perfil. En `COMPANY`, [has_effective_permission](../../../postgresql/01-authorization.sql) exige la sesión y el par vigentes, la confirmación personal y el permiso activo. Consulta las [reglas de bloqueo y acceso](../../../postgresql/corporate.md#estado-de-la-cuenta).
- El backend identifica cada [permiso](../../../tables/09-create-table-permission.sql) por su código estable, por ejemplo `user.create`. El módulo coincide con el prefijo del código. [profile_permission](../../../tables/10-create-table-profile-permission.sql) admite una sola asignación por cada par de perfil y permiso.

## Autenticación

El teléfono de la cuenta (`app_user.phone`) es opcional y admite hasta 50 caracteres. Se guarda como `NULL` cuando se omite y rechaza valores vacíos o compuestos solo por espacios. Es independiente de los teléfonos de clientes y sucursales. El acceso y la recuperación siguen usando el correo.

El usuario confirma su correo mediante un enlace antes del primer acceso. Después de cinco intentos fallidos consecutivos, el bloqueo dura 15 minutos. La tabla [account_token](../../../tables/19-create-table-account-token.sql) distingue la confirmación del correo, la selección de perfil, el cambio de contraseña y la recuperación. Cada comprobante se consume una vez.

La tabla [user_session](../../../tables/18-create-table-user-session.sql) admite una sola sesión sin revocar por cuenta en todas las empresas. El backend comprueba la contraseña y obtiene el contexto desde la sesión según la [guía de autenticación](../../../postgresql/authentication.md).

## Asignación y auditoría

- El representante legal es el único `ADMIN` inicial. Tras la aprobación y configuración se puede [asignar ese perfil](../../../postgresql/corporate.md#vincular-una-cuenta-existente) a otros usuarios de la empresa mediante delegación explícita. Las [funciones de perfiles](../../../postgresql/17-profiles.sql) mantienen protegidos su nombre, estado y permisos.
- `user_profile` conserva una fila por usuario y perfil. Asignar un perfil crea la fila (`ASSIGN`) o reactiva la existente (`REACTIVATE`). Revocar una asignación la deja inactiva (`REVOKE`). Repetir una operación sin cambios devuelve `NOOP` y no genera un evento.
- La revocación de acceso a una empresa desactiva todos los perfiles de la cuenta en esa empresa. El bloqueo temporal conserva las asignaciones.
- [user_profile_audit](../../../tables/12-create-table-user-profile-audit.sql) guarda la empresa, usuario, perfil, actor, login de PostgreSQL y fecha de cada cambio efectivo en la misma transacción.
- Los [triggers de auditoría](../../../postgresql/08-audit.sql) registran también las altas y cambios de permisos y accesos por empresa, así como los eventos de cuenta, sesiones y recuperación. Los diez historiales, incluido el corporativo, rechazan `UPDATE`, `DELETE` y `TRUNCATE`. Los [grupos de servicio](../../../security/README.md) carecen de acceso directo a las tablas.

La [guía de PostgreSQL](../../../postgresql/README.md) describe las operaciones disponibles y sus pruebas.
