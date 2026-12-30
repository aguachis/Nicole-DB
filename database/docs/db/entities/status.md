# Catálogo de estados

La tabla `entity_status` define los estados que usan las entidades con una columna `status`. `A` significa activo y `I` significa inactivo. Las semillas de referencia crean ambos estados.

En el catálogo `STATUS`, `entity_status.is_active` determina qué opciones aparecen por defecto y `sort_order` establece la prioridad de orden. Los registros operativos, como los tipos de identificación y los perfiles, expresan su propia vigencia en su columna `status`.

[DDL de entity_status](../../../tables/00-create-table-entitystatus.sql) · [Semilla de catálogos](../../../seeds/00-seed-base-catalogs.sql) · [Contrato de catálogos](../../../postgresql/management.md#catálogos)
