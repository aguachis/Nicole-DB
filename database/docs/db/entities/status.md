# Catálogo de estados

`EntityStatus` define los estados que usan las entidades con una columna `Status`. `A` significa activo y `I` significa inactivo. Las semillas de referencia crean ambos estados.

En el catálogo `STATUS`, `EntityStatus.IsActive` determina qué opciones aparecen por defecto y `SortOrder` establece la prioridad de orden. Los registros operativos, como los tipos de identificación y los perfiles, expresan su propia vigencia en su columna `Status`.

[DDL de EntityStatus](../../../tables/00-create-table-entitystatus.sql) · [Semilla de catálogos](../../../seeds/00-seed-base-catalogs.sql) · [Contrato de catálogos](../integrations/INTEGRACION_API_CATALOG_LOOKUPS.md)
