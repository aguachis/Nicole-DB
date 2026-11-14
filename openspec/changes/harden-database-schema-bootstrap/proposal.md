## Why

El repositorio no tiene hoy un punto de entrada reproducible para crear una base nueva y vacía: el manifiesto vigente omite objetos requeridos, no instala los índices secundarios y contiene dependencias en un orden que puede impedir la compilación. A la vez, el modelo físico y su documentación han divergido en la clasificación de personas, la capacidad de identificaciones, la jerarquía de empresas, los índices y los nombres de archivos.

Esta propuesta consolida las decisiones revisadas para que el esquema base sea instalable, consistente y documentado antes de modificar reglas de negocio adicionales.

## What Changes

- Reemplazar el manifiesto `database/20260905_001_crear_bd_registro_global_clientes.sql` por un único bootstrap SQLCMD, propuesto como `database/00-create-empty-database.sql`, que cree una base nueva vacía desde `master`, falle de forma segura si el destino ya existe y cree todos los objetos en orden de dependencia.
  - El bootstrap instalará tipos, tablas, restricciones, funciones, triggers, índices, procedimientos y grants.
  - No insertará datos de negocio, catálogos ni mock; las semillas de referencia existentes permanecerán separadas y deberán ejecutarse explícitamente cuando se quiera inicializar la aplicación.
  - Corregirá las omisiones actuales: el TVP `PermissionCodeList`, los índices secundarios y el orden de helpers usados por procedimientos.
- Mantener `database/tables/indexes/02-recommended-indexes.sql`, pero convertirlo en el inventario canónico e idempotente de índices secundarios que instala el bootstrap. Se eliminarán definiciones duplicadas o inválidas, incluido el `INCLUDE` de columnas inexistentes de `IX_Client_Company_Status`.
  - Incorporar los índices de soporte aprobados: jerarquía `Company(ParentCompanyId)` filtrada a valores no nulos, `PersonIdentification(PersonId)`, `ProfilePermission(PermissionId)` y `Client(PersonId)`; conservar y reconciliar los índices existentes de usuarios, perfiles, permisos, sucursales y puntos de emisión según sus patrones documentados.
  - No se crearán índices aislados por `Status` ni índices redundantes con PK, UNIQUE o claves compuestas existentes.
- Endurecer las reglas del modelo base:
  - Renombrar `Person.PersonKind` a `Person.PersonType`, conservarlo obligatorio y renombrar su FK a `FK_Person_PersonType`.
  - Restringir el catálogo `PersonType` a `N` (natural), `J` (jurídica) y `P` (pública), sembrar el tipo `P` en la inicialización de referencia y actualizar las dependencias que hoy usan `PersonKind`. Para la política de identificaciones, `P` se tratará como entidad organizacional bajo la aplicabilidad jurídica ya existente; no se añadirá una tercera bandera de aplicabilidad en esta entrega.
  - Limitar `PersonIdentification.Identification` y `fn_NormalizeIdentification` a `nvarchar(20)`, y limitar `IdentificationType.MaxLength` a 20, conservando la capacidad SRI de RUC, cédula, pasaporte, consumidor final e identificación exterior.
  - Agregar `CHECK` que rechacen identificaciones, razones sociales y códigos/nombres de tipo de identificación vacíos o formados solo por espacios.
  - Mantener la FK y el `CHECK` de autorreferencia de `Company`, y agregar una validación transaccional de jerarquía que rechace ciclos indirectos como `A → B → A`, incluso ante escrituras concurrentes.
- Eliminar `database/seeds/99-insert-mock-data.sql` y `database/docs/db/puntos_mejora.md` junto con referencias vigentes a esos artefactos.
- Renombrar `database/docs/db/databse-diagrama.md` a `database/docs/db/database-diagram.md`, corregir el diagrama contra el DDL definitivo y actualizar `database/docs/db/entities/person.md` y la documentación relacionada. Se actualizarán los enlaces activos al nuevo bootstrap y al diagrama; los artefactos OpenSpec archivados se preservarán como historial.

**BREAKING**: el nombre físico de la columna y las referencias de `PersonKind` pasan a `PersonType`; procedimientos, resultados, parámetros, contratos de integración y consumidores que dependan del nombre anterior deberán actualizarse coordinadamente. El manifiesto SQLCMD anterior deja de ser el punto de instalación soportado.

## Capabilities

### New Capabilities

- `empty-database-bootstrap`: instalación SQLCMD segura y reproducible de una base nueva sin datos, con todos los objetos de esquema y dependencias en orden.
- `company-hierarchy-integrity`: jerarquía de compañías con padre opcional, autorreferencia válida y prohibición atómica de ciclos directos o indirectos.
- `person-type-classification`: catálogo cerrado de tipos `N`, `J` y `P`, con clasificación obligatoria de cada persona y nomenclatura consistente.
- `foreign-key-index-coverage`: inventario único de índices secundarios que cubra las relaciones y consultas aprobadas sin duplicar índices implícitos.

### Modified Capabilities

- `global-tax-identity-registry`: la capacidad física de las identificaciones y el catálogo de longitudes deberán admitir todos los tipos SRI soportados hasta 20 caracteres, además de rechazar valores obligatorios vacíos.

## Impact

- DDL y semillas: `database/tables/01-create-table-identification-type.sql`, `02-create-table-person-type.sql`, `03-create-table-person.sql`, `04-create-table-company.sql`, `13-create-table-global-client-registry.sql`, `20-create-table-client.sql`, `database/seeds/00-seed-base-catalogs.sql`, `database/tables/indexes/02-recommended-indexes.sql` y un nuevo script de trigger de jerarquía.
- Instalación: se retira el manifiesto versionado actual; el nuevo bootstrap debe incluir los 15 scripts de tablas, el TVP de permisos, las funciones/procedimientos, los índices, el trigger y los grants en orden comprobable. Las semillas de referencia quedan fuera del bootstrap vacío y el mock se elimina.
- Dependientes de nombres: procedimientos de identidad, autenticación, usuarios y clientes; contratos de integración, contexto backend, diccionario de entidades, diagramas y referencias vivas a `PersonKind`, al manifiesto anterior o al diagrama mal escrito.
- Coordinación OpenSpec: se debe reconciliar con `unify-identification-policy`, que ya modifica `IdentificationType` y sus consumidores. Esta propuesta no introduce una migración `ALTER` ni cambia datos de instalaciones existentes; el DBA deberá validar el nuevo bootstrap, la compilación de dependencias, los rechazos de ciclos y el plan de los índices en SQL Server antes de autorizar el despliegue.
