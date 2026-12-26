# Inventario de tablas de Nicole DB

Las **15 tablas** del esquema `public` de PostgreSQL se agrupan por función. Para crearlas, sigue el [orden de ejecución](database/README-bootstrap.md#orden-de-creación) de los scripts.

## Catálogos y personas

| Tabla | Función | Script de creación |
| --- | --- | --- |
| `entity_status` | Catálogo de estados utilizado por las demás entidades, por ejemplo, activo o inactivo. | [00-create-table-entitystatus.sql](database/tables/00-create-table-entitystatus.sql) |
| `identification_type` | Catálogo de tipos de identificación y sus reglas, como longitud, formato y disponibilidad. | [01-create-table-identification-type.sql](database/tables/01-create-table-identification-type.sql) |
| `person_type` | Catálogo de tipos de persona: natural, jurídica y pública. | [02-create-table-person-type.sql](database/tables/02-create-table-person-type.sql) |
| `person` | Datos generales del registro global de personas naturales y organizaciones. | [03-create-table-person.sql](database/tables/03-create-table-person.sql) |
| `person_identification` | Identificaciones asociadas a una persona y su tipo de identificación. | [13-create-table-global-client-registry.sql](database/tables/13-create-table-global-client-registry.sql) |

## Empresas y organización

| Tabla | Función | Script de creación |
| --- | --- | --- |
| `company` | Empresas del sistema, sus datos generales, representante y posible empresa matriz. | [04-create-table-company.sql](database/tables/04-create-table-company.sql) |
| `company_branch` | Sucursales o establecimientos de una empresa. | [05-create-table-company-branch.sql](database/tables/05-create-table-company-branch.sql) |
| `company_emission_point` | Puntos de emisión asociados a una sucursal. | [06-create-table-company-emission-point.sql](database/tables/06-create-table-company-emission-point.sql) |

## Usuarios y seguridad

| Tabla | Función | Script de creación |
| --- | --- | --- |
| `app_user` | Usuarios de la aplicación, vinculados a una persona y una empresa. | [07-create-table-app-user.sql](database/tables/07-create-table-app-user.sql) |
| `profile` | Perfiles de acceso definidos para una empresa. | [08-create-table-profile.sql](database/tables/08-create-table-profile.sql) |
| `permission` | Catálogo de permisos que puede utilizar la aplicación. | [09-create-table-permission.sql](database/tables/09-create-table-permission.sql) |
| `profile_permission` | Relación entre perfiles y permisos. | [10-create-table-profile-permission.sql](database/tables/10-create-table-profile-permission.sql) |
| `user_profile` | Asignación de perfiles a usuarios dentro de una empresa. | [11-create-table-user-profile.sql](database/tables/11-create-table-user-profile.sql) |
| `user_profile_audit` | Historial de asignaciones, reactivaciones y revocaciones de perfiles de usuario. | [12-create-table-user-profile-audit.sql](database/tables/12-create-table-user-profile-audit.sql) |

## Clientes

| Tabla | Función | Script de creación |
| --- | --- | --- |
| `client` | Relación comercial entre una empresa y una persona, con sus datos de contacto y condiciones comerciales para esa empresa. | [20-create-table-client.sql](database/tables/20-create-table-client.sql) |

## Relaciones principales

- Una persona tiene un tipo y puede tener identificaciones. Una empresa puede asociarse a una persona como representante.
- Una empresa puede tener sucursales; cada sucursal puede tener puntos de emisión. Una empresa también puede tener una empresa matriz.
- Un usuario pertenece a una empresa y puede tener varios perfiles de esa empresa. Cada perfil puede tener varios permisos.
- Una persona del registro global puede ser cliente de una o varias empresas; los datos comerciales de `client` corresponden a cada empresa.

Cada enlace abre la definición de columnas, tipos, claves y restricciones de la tabla. Consulta la [guía de instalación y conexión](database/README-bootstrap.md) para ejecutar los scripts.
