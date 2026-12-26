# Nicole DB

La instalación en **PostgreSQL 18 o posterior** crea las [15 tablas de Nicole](TABLAS_PROYECTO.md) en el esquema `public`. Incluye sus claves, restricciones, valores por defecto y el índice único que permite como máximo una identificación principal por persona. Después de crear las tablas, carga los [10 registros de catálogos](database/seeds/00-seed-base-catalogs.sql) y luego los [18 permisos del ERP](database/seeds/01-seed-base-permissions.sql). La carga de permisos es global y las asignaciones a perfiles se gestionan por empresa.

## Instalación

La [guía de conexión e instalación](database/README-bootstrap.md) explica cómo iniciar la instancia local de Windows y cómo ejecutar los [scripts de tablas](database/tables/) en orden numérico para preparar otra base vacía.

## Personas y clientes

Después de las semillas, instala las [funciones de PostgreSQL](database/README-bootstrap.md#funciones-de-postgresql). La [guía de registro](database/postgresql/README.md) explica cómo crear una empresa con su administrador, buscar o registrar una persona, añadir un documento y gestionar sus clientes por empresa.

## Estado de la migración

Los procedimientos, tipos, scripts de seguridad, triggers e índices secundarios de SQL Server siguen fuera de esta instalación. Los contratos de integración, los diagramas de `database/docs/` y las especificaciones de `openspec/` describen el modelo anterior. Para PostgreSQL consulta los scripts de [tablas](database/tables/) y [funciones](database/postgresql/).
