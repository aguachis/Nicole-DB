# Fase 6 · Contratos de base de datos de Nicole

## Why

Una cuenta puede operar en varias empresas y cada empresa controla quién la administra. PostgreSQL debe garantizar que el alta crea un único administrador inicial, que la empresa permanece bloqueada hasta su aprobación y que toda incorporación posterior respeta el consentimiento y los permisos locales.

## What Changes

- **Registro y aprobación.** El representante legal registra la empresa y recibe `ADMIN`. Es el único perfil y la única asignación que se crean en el alta. El `SUPERADMIN` de Nicole corrobora el RUC y los demás antecedentes con terceros fuera de Nicole. PostgreSQL registra la aprobación de esa empresa, el responsable y la fecha. Verificar el correo de la cuenta mantiene el bloqueo empresarial.
- **Administradores adicionales.** Para incorporar otro administrador se asigna el mismo `profile_id` de `ADMIN` a otro usuario. Ambos comparten los permisos del perfil. La asignación conserva al representante legal y no concede privilegios de plataforma.
- **Acceso local.** `ADMIN` puede bloquear, desbloquear y desvincular a otros usuarios de su empresa. Las funciones validan los permisos efectivos del perfil activo y auditan las operaciones.
- **BREAKING** La incorporación y reincorporación de terceros requieren aceptación explícita mediante el enlace enviado al correo invitado. La BD valida su huella y vigencia. Una notificación interna es informativa. Los miembros activos pueden recibir otro perfil mediante asignación autorizada.
- **BREAKING** La cuenta es global, identificada por correo único. Las personas, identificaciones y correcciones se aíslan por empresa. El vínculo `user_company` admite una única cuenta activa por ficha local y varios perfiles.
- **Sesiones y configuración.** Una sola sesión por cuenta admite los ámbitos `PERSONAL` y `COMPANY`. Los permisos se limitan al perfil elegido. La confirmación personal precede a la configuración de cada empresa aprobada.
- **Consultas y mantenimiento.** Los catálogos distinguen las consultas públicas de las que requieren sesión. Las consultas de clientes, miembros, perfiles y permisos se limitan al contexto autorizado. La edición protege el nombre, estado y permisos de `ADMIN`. Se auditan las asignaciones de permisos y los cambios posteriores de empresa, incluido el reemplazo del representante por otra persona natural activa e identificada de la misma empresa, conservando los accesos.

## Capabilities

### New Capabilities

- `integracion-postgresql` define las [reglas y los escenarios SQL](specs/integracion-postgresql/spec.md) de registro, aprobación, perfiles, invitaciones, cuentas, personas, clientes y sesiones.

### Modified Capabilities

## Impact

El alcance se limita a la instalación nueva de PostgreSQL 18, sus tablas, restricciones, índices, semillas, funciones, roles, auditoría, documentación y pruebas. Las bases existentes quedan intactas.

El [diseño](design.md) distingue las reglas acordadas del SQL disponible. El ajuste principal afecta a los permisos iniciales de [registro](../../../database/postgresql/04-registration.sql), la [delegación de perfiles](../../../database/postgresql/14-invitations.sql) y las [funciones de acceso local](../../../database/postgresql/06-company-access.sql) y sus [pruebas](../../../database/tests/invitations.sql). Se conserva la [aprobación independiente](../../../database/postgresql/13-platform.sql).

El DBA verificará en una base desechable las tablas e índices, las semillas, las funciones y los permisos, en ese orden. Las [tareas](tasks.md) detallan los controles de aislamiento, concurrencia y reversión.
