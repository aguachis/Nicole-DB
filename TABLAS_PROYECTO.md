# Inventario de tablas de Nicole DB

Este documento enumera las **15 tablas** definidas actualmente en el repositorio, como punto de partida para un proyecto nuevo. Todas pertenecen al esquema `dbo` de Microsoft SQL Server. El inventario se basa en los archivos de `database/tables/` presentes en el área de trabajo.

## Catálogos y personas

| Tabla | Función | Script de creación |
| --- | --- | --- |
| `EntityStatus` | Catálogo de estados utilizado por las demás entidades, por ejemplo, activo o inactivo. | [00-create-table-entitystatus.sql](database/tables/00-create-table-entitystatus.sql) |
| `IdentificationType` | Catálogo de tipos de identificación y sus reglas, como longitud, formato y disponibilidad. | [01-create-table-identification-type.sql](database/tables/01-create-table-identification-type.sql) |
| `PersonType` | Catálogo de tipos de persona: natural, jurídica y pública. | [02-create-table-person-type.sql](database/tables/02-create-table-person-type.sql) |
| `Person` | Datos generales del registro global de personas naturales y organizaciones. | [03-create-table-person.sql](database/tables/03-create-table-person.sql) |
| `PersonIdentification` | Identificaciones asociadas a una persona y su tipo de identificación. | [13-create-table-global-client-registry.sql](database/tables/13-create-table-global-client-registry.sql) |

## Empresas y organización

| Tabla | Función | Script de creación |
| --- | --- | --- |
| `Company` | Empresas del sistema, sus datos generales, representante y posible empresa matriz. | [04-create-table-company.sql](database/tables/04-create-table-company.sql) |
| `CompanyBranch` | Sucursales o establecimientos de una empresa. | [05-create-table-company-branch.sql](database/tables/05-create-table-company-branch.sql) |
| `CompanyEmissionPoint` | Puntos de emisión asociados a una sucursal. | [06-create-table-company-emission-point.sql](database/tables/06-create-table-company-emission-point.sql) |

## Usuarios y seguridad

| Tabla | Función | Script de creación |
| --- | --- | --- |
| `AppUser` | Usuarios de la aplicación, vinculados a una persona y una empresa. | [07-create-table-app-user.sql](database/tables/07-create-table-app-user.sql) |
| `Profile` | Perfiles de acceso definidos para una empresa. | [08-create-table-profile.sql](database/tables/08-create-table-profile.sql) |
| `Permission` | Catálogo de permisos que puede utilizar la aplicación. | [09-create-table-permission.sql](database/tables/09-create-table-permission.sql) |
| `ProfilePermission` | Relación entre perfiles y permisos. | [10-create-table-profile-permission.sql](database/tables/10-create-table-profile-permission.sql) |
| `UserProfile` | Asignación de perfiles a usuarios dentro de una empresa. | [11-create-table-user-profile.sql](database/tables/11-create-table-user-profile.sql) |
| `UserProfileAudit` | Historial de asignaciones, reactivaciones y revocaciones de perfiles de usuario. | [12-create-table-user-profile-audit.sql](database/tables/12-create-table-user-profile-audit.sql) |

## Clientes

| Tabla | Función | Script de creación |
| --- | --- | --- |
| `Client` | Relación comercial entre una empresa y una persona, con sus datos de contacto y condiciones comerciales para esa empresa. | [20-create-table-client.sql](database/tables/20-create-table-client.sql) |

## Relaciones principales

- Una persona tiene un tipo y puede tener identificaciones. Una empresa puede asociarse a una persona como representante.
- Una empresa puede tener sucursales; cada sucursal puede tener puntos de emisión. Una empresa también puede tener una empresa matriz.
- Un usuario pertenece a una empresa y puede tener varios perfiles de esa empresa. Cada perfil puede tener varios permisos.
- Una persona del registro global puede ser cliente de una o varias empresas; los datos comerciales de `Client` corresponden a cada empresa.

Los enlaces de cada tabla contienen sus columnas, tipos de datos, claves y restricciones. El [diagrama de relaciones](database/docs/db/ER_DIAGRAM.md) ofrece una vista general del modelo. Para conocer el orden de creación y las dependencias adicionales, consultar el [bootstrap](database/00-create-empty-database.sql); la agrupación de este inventario es funcional y no representa necesariamente el orden de ejecución.
