# Inventario de tablas de Nicole DB

Las **39 tablas** del esquema `public` de PostgreSQL se agrupan por función. Para crearlas, sigue el [orden de instalación](database/README-bootstrap.md#orden-de-creación).

## Catálogos y personas

| Tabla | Función | Script de creación |
| --- | --- | --- |
| `entity_status` | Catálogo de estados utilizado por las demás entidades, por ejemplo, activo o inactivo. | [00-create-table-entitystatus.sql](database/tables/00-create-table-entitystatus.sql) |
| `identification_type` | Catálogo de tipos de identificación y sus reglas, como longitud, formato y disponibilidad. | [01-create-table-identification-type.sql](database/tables/01-create-table-identification-type.sql) |
| `person_type` | Catálogo de tipos de persona: natural, jurídica y pública. | [02-create-table-person-type.sql](database/tables/02-create-table-person-type.sql) |
| `taxpayer_type` | Tipos tributarios de empresa, persona natural o sociedad. | [02-create-table-taxpayer-type.sql](database/tables/02-create-table-taxpayer-type.sql) |
| `tax_regime` | Regímenes tributarios identificados por UUID y código único. | [02-create-table-tax-regime.sql](database/tables/02-create-table-tax-regime.sql) |
| `taxpayer_type_regime` | Pares admitidos por la clave foránea compuesta de la empresa. | [03-create-table-taxpayer-type-regime.sql](database/tables/03-create-table-taxpayer-type-regime.sql) |
| `person` | Personas naturales y organizaciones propias de una empresa. | [03-create-table-person.sql](database/tables/03-create-table-person.sql) |
| `person_identification` | Documentos únicos por empresa, tipo y número normalizado. | [13-create-table-global-client-registry.sql](database/tables/13-create-table-global-client-registry.sql) |
| `person_audit` | Correcciones de fichas locales con valores anteriores y nuevos. | [24-create-table-person-audit.sql](database/tables/24-create-table-person-audit.sql) |
| `province` | Provincias de Ecuador, con código territorial de dos dígitos. | [02-create-table-province.sql](database/tables/02-create-table-province.sql) |
| `canton` | Cantones de Ecuador, con código de cuatro dígitos y provincia asociada. | [03-create-table-canton.sql](database/tables/03-create-table-canton.sql) |

## Empresas y organización

| Tabla | Función | Script de creación |
| --- | --- | --- |
| `company` | Empresas con RUC único de 13 dígitos, representante y matriz opcional. La jerarquía impide ciclos. | [04-create-table-company.sql](database/tables/04-create-table-company.sql) |
| `company_hierarchy_audit` | Cambios de matriz con empresa, matriz anterior y nueva, actor y fecha. | [14-create-table-company-hierarchy-audit.sql](database/tables/14-create-table-company-hierarchy-audit.sql) |
| `company_audit` | Campos modificados tras la configuración, con sus valores anteriores y nuevos, responsable y fecha. | [30-create-table-company-audit.sql](database/tables/30-create-table-company-audit.sql) |
| `company_branch` | Sucursales o establecimientos de una empresa. | [05-create-table-company-branch.sql](database/tables/05-create-table-company-branch.sql) |
| `company_emission_point` | Puntos de emisión asociados a una sucursal. | [06-create-table-company-emission-point.sql](database/tables/06-create-table-company-emission-point.sql) |

## Administración de Nicole

| Tabla | Función | Script de creación |
| --- | --- | --- |
| `platform_role` | Roles de plataforma, incluido `SUPERADMIN`. | [21-create-table-platform-role.sql](database/tables/21-create-table-platform-role.sql) |
| `platform_permission` | Permisos globales independientes de los perfiles del ERP. | [21-create-table-platform-permission.sql](database/tables/21-create-table-platform-permission.sql) |
| `platform_role_permission` | Permisos vigentes de cada rol global. | [22-create-table-platform-role-permission.sql](database/tables/22-create-table-platform-role-permission.sql) |
| `user_platform_role` | Asignación de roles globales a la misma cuenta de acceso. | [22-create-table-user-platform-role.sql](database/tables/22-create-table-user-platform-role.sql) |
| `company_approval` | Desbloqueo inicial único por empresa con responsable y fecha. | [23-create-table-company-approval.sql](database/tables/23-create-table-company-approval.sql) |

## Usuarios y seguridad

| Tabla | Función | Script de creación |
| --- | --- | --- |
| `app_user` | Cuenta global con nombres propios, correo único, teléfono opcional, verificación de correo, intentos y bloqueos de acceso. | [07-create-table-app-user.sql](database/tables/07-create-table-app-user.sql) |
| `user_company` | Une la cuenta a una persona de esa empresa. Admite una sola cuenta activa por ficha local, incluso durante un bloqueo. | [07-create-table-user-company.sql](database/tables/07-create-table-user-company.sql) |
| `profile` | Perfiles con nombre único por empresa, sin distinguir mayúsculas. | [08-create-table-profile.sql](database/tables/08-create-table-profile.sql) |
| `permission` | Catálogo de permisos que puede utilizar la aplicación. | [09-create-table-permission.sql](database/tables/09-create-table-permission.sql) |
| `profile_permission` | Relación entre perfiles y permisos. | [10-create-table-profile-permission.sql](database/tables/10-create-table-profile-permission.sql) |
| `user_profile` | Asignación de perfiles a usuarios dentro de una empresa. | [11-create-table-user-profile.sql](database/tables/11-create-table-user-profile.sql) |
| `user_profile_audit` | Historial de asignaciones, reactivaciones y revocaciones de perfiles de usuario. | [12-create-table-user-profile-audit.sql](database/tables/12-create-table-user-profile-audit.sql) |
| `user_security_audit` | Eventos de cuenta, cierre, revocación y cambio de contexto con empresa y perfil cuando corresponden. | [15-create-table-user-security-audit.sql](database/tables/15-create-table-user-security-audit.sql) |
| `profile_permission_audit` | Cambios de permisos de un perfil en su empresa. | [16-create-table-profile-permission-audit.sql](database/tables/16-create-table-profile-permission-audit.sql) |
| `user_company_audit` | Cambios de acceso y bloqueos de una cuenta en una empresa. | [17-create-table-user-company-audit.sql](database/tables/17-create-table-user-company-audit.sql) |
| `profile_delegation` | Perfiles que un perfil de origen puede ofrecer o asignar en su empresa. | [25-create-table-profile-delegation.sql](database/tables/25-create-table-profile-delegation.sql) |
| `profile_delegation_audit` | Altas, retiros y reactivaciones de delegaciones. | [26-create-table-profile-delegation-audit.sql](database/tables/26-create-table-profile-delegation-audit.sql) |
| `company_invitation` | Oferta por persona local, correo y perfil con huella, plazo y consentimiento. | [27-create-table-company-invitation.sql](database/tables/27-create-table-company-invitation.sql) |
| `company_invitation_history` | Eventos de la invitación y responsables de cada transición. | [28-create-table-company-invitation-history.sql](database/tables/28-create-table-company-invitation-history.sql) |
| `user_notification` | Avisos de invitaciones y perfiles asignados con fecha de lectura. | [29-create-table-user-notification.sql](database/tables/29-create-table-user-notification.sql) |
| `user_session` | Una sesión sin revocar por cuenta. `PERSONAL` sin empresa ni perfil o `COMPANY` con ambos. Conserva actividad, vencimiento, retiro de perfil y cierre. | [18-create-table-user-session.sql](database/tables/18-create-table-user-session.sql) |
| `account_token` | Huella y vigencia de un token de un solo uso para confirmar el correo, elegir perfil, cambiar la contraseña o recuperarla. | [19-create-table-account-token.sql](database/tables/19-create-table-account-token.sql) |

## Clientes

| Tabla | Función | Script de creación |
| --- | --- | --- |
| `client` | Relación comercial entre una empresa y una persona, con sus datos de contacto y condiciones comerciales para esa empresa. | [20-create-table-client.sql](database/tables/20-create-table-client.sql) |

## Relaciones principales

- Una persona tiene un tipo y puede tener identificaciones. El representante debe pertenecer a la empresa.
- El cantón de una sucursal determina su provincia. Los permisos del perfil activo abarcan todas las sucursales y puntos de emisión de la empresa elegida.
- Una cuenta puede tener varios perfiles en cada empresa autorizada. Las claves compuestas de `user_profile` y `user_profile_audit` exigen una vinculación y un perfil de la misma empresa. Una relación corporativa por sí sola no concede acceso.
- La persona, el cliente y el documento de facturación deben pertenecer a la misma empresa. Cada empresa conserva sus propios nombres y contactos.

Cada enlace abre la definición de columnas, tipos, claves y restricciones de la tabla. Consulta la [guía de instalación y conexión](database/README-bootstrap.md) para ejecutar los scripts.
