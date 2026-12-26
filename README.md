# Nicole DB

La instalación en **PostgreSQL 18 o posterior** crea las [17 tablas de Nicole](TABLAS_PROYECTO.md) en `public`. Después de crear las tablas, carga los [10 registros de catálogos](database/seeds/00-seed-base-catalogs.sql) y los [22 permisos del ERP](database/seeds/01-seed-base-permissions.sql). El catálogo es global y las asignaciones a perfiles se gestionan por empresa.

## Instalación

La [guía de instalación](database/README-bootstrap.md) incluye el procedimiento para una base vacía y la [migración desde las 15 tablas](database/README-bootstrap.md#actualizar-una-base-de-15-tablas).

## Empresas y cuentas

Una cuenta puede trabajar en varias empresas con perfiles independientes. La [guía de acceso y jerarquía](database/postgresql/corporate.md) explica cómo conservar el registro individual, dar acceso a una cuenta existente y formar grupos empresariales. Una filial mantiene sus propias sucursales, usuarios autorizados y datos comerciales.

## Personas y clientes

Después de las semillas, instala las [funciones de PostgreSQL](database/README-bootstrap.md#funciones-de-postgresql). La [guía de registro](database/postgresql/README.md) explica cómo crear una empresa con su administrador, buscar o registrar una persona, añadir un documento y gestionar sus clientes por empresa.

## Estado de la migración

Los procedimientos, tipos, scripts de seguridad, triggers e índices secundarios de SQL Server siguen fuera de esta instalación. Los contratos de integración, los diagramas de `database/docs/` y las especificaciones de `openspec/` describen el modelo anterior. Para PostgreSQL consulta los scripts de [tablas](database/tables/) y [funciones](database/postgresql/).
