## 1. Coordinación y alcance de la base nueva

- [ ] 1.1 Revisar `unify-identification-policy` junto con este cambio y consolidar las ediciones compartidas de `IdentificationType`, semillas y rutinas; verificar que no se pierda la política vigente `Status = 'A'` ni se dupliquen tareas.
- [ ] 1.2 Inventariar las referencias vivas a `PersonKind`, al manifiesto legado, al diagrama mal nombrado y al mock; verificar con `rg` que la lista de archivos dependientes quede explícita antes de editar.
- [ ] 1.3 Documentar que el alcance es exclusivamente una instalación nueva y vacía, sin `ALTER` ni migración de datos existentes; verificar que propuesta, diseño y README no sugieran una ruta in-place.

## 2. Bootstrap vacío y orden de dependencias

- [ ] 2.1 Crear `database/00-create-empty-database.sql` como bootstrap SQLCMD desde `master`, con variable de nombre, creación solo si la base no existe y fallo temprano si ya existe; verificar que el script no contenga DML de semilla ni mock.
- [ ] 2.2 Incluir en el bootstrap el tipo `dbo.PermissionCodeListType`, las tablas y sus dependencias en orden de FK, el trigger de jerarquía, el inventario de índices, funciones/helpers, procedimientos y grants; verificar mediante la lista de `:r` que cada dependencia aparezca antes de su consumidor.
- [ ] 2.3 Reordenar los helpers para que `fn_NormalizeIdentification`, `P_Identification_ValidateInput` y `fn_HasEffectivePermission` se creen antes de las rutinas que los usan; verificar las referencias con `rg` y revisar que `P_ProfilePermission_ReplaceByProfile` aparezca después del TVP.
- [ ] 2.4 Mantener `00-seed-base-catalogs.sql`, `01-seed-base-permissions.sql` y la semilla de permisos de cliente como inicialización opcional separada; documentar su orden posterior y verificar que el bootstrap vacío no las invoque.
- [ ] 2.5 Eliminar `database/20260905_001_crear_bd_registro_global_clientes.sql` y actualizar README y documentación de bootstrap hacia el nuevo archivo; verificar que ningún enlace vivo apunte al manifiesto eliminado.

## 3. Clasificación de personas e identificación global

- [ ] 3.1 Actualizar `PersonType` con un CHECK de dominio `N`, `J`, `P`, y actualizar `00-seed-base-catalogs.sql` con `P` como Persona pública; verificar que la semilla de referencia produzca exactamente los tres tipos admitidos.
- [ ] 3.2 Renombrar `Person.PersonKind` a `Person.PersonType`, su FK a `FK_Person_PersonType` y todas las referencias físicas dependientes; verificar que la columna permanezca `NOT NULL` y con FK válida hacia `PersonType`.
- [ ] 3.3 Actualizar rutinas, parámetros, campos de salida, contratos y modelos activos de `PersonKind` a `PersonType`; permitir `P` en las validaciones y aplicar para él la regla `AllowsLegalEntity`; verificar con `rg` que no permanezcan referencias vivas a `PersonKind` fuera de artefactos históricos.
- [ ] 3.4 Reducir `PersonIdentification.Identification`, `fn_NormalizeIdentification` y variables dependientes de identificación normalizada a `nvarchar(20)`; agregar el límite `MaxLength <= 20` a `IdentificationType`; verificar que los metadatos SRI 04/05/06/07/08 sigan dentro de sus rangos.
- [ ] 3.5 Agregar CHECK de texto significativo a `Company.Identification`, `Company.BusinessName`, `IdentificationType.Code` e `IdentificationType.Name`; verificar que cadena vacía y solo espacios fallen, mientras valores válidos no cambien de semántica.

## 4. Integridad de jerarquía Company

- [ ] 4.1 Crear un script de trigger de `Company` que se ejecute para INSERT/UPDATE de `ParentCompanyId`, procese todas las filas de `inserted` y recorra ancestros de forma segura ante ciclos; verificar por revisión que no dependa de una sola fila.
- [ ] 4.2 Incorporar un bloqueo de aplicación propiedad de la transacción y rechazo explícito con `THROW` cuando una asignación forme un ciclo; verificar en un entorno SQL Server con dos sesiones que `A → B` y `B → A` concurrentes no puedan persistir juntas.
- [ ] 4.3 Conservar la FK autorreferenciada y `CK_Company_ParentCompany`; verificar en SQL Server los casos sin padre, `A → A`, `A → B → A` y un ciclo de tres niveles.

## 5. Inventario de índices secundarios

- [ ] 5.1 Actualizar `database/tables/indexes/02-recommended-indexes.sql` como inventario canónico e idempotente, con cabecera y comentarios que describan cada patrón cubierto; verificar que todas las columnas mencionadas existan.
- [ ] 5.2 Mover la definición de `IX_Client_Company_Status` desde `20-create-table-client.sql` al inventario, corregir su `INCLUDE` y asegurar que exista una sola definición; verificar por búsqueda y por catálogo `sys.indexes` en SQL Server que no haya duplicado.
- [ ] 5.3 Agregar los índices `Company(ParentCompanyId)` filtrado, `PersonIdentification(PersonId)`, `ProfilePermission(PermissionId)` y `Client(PersonId)`; verificar que PK, UNIQUE y claves compuestas que ya cubren una ruta no sean duplicadas.
- [ ] 5.4 Conservar únicamente los índices existentes con patrón documentado para AppUser, UserProfile, Permission, CompanyBranch y CompanyEmissionPoint; dejar `01-app-user-unique-username-filtered.sql` fuera del bootstrap como regla opt-in y verificar que no se agregue un índice aislado por `Status`.
- [ ] 5.5 Incluir el inventario de índices en el bootstrap después de tablas y antes de rutinas dependientes de la jerarquía; verificar la posición mediante el orden de `:r`.

## 6. Limpieza y sincronización documental

- [ ] 6.1 Eliminar `database/seeds/99-insert-mock-data.sql` y sustituir sus referencias vivas por la explicación de semillas de referencia opcionales; verificar que ningún script de instalación lo invoque.
- [ ] 6.2 Eliminar `database/docs/db/puntos_mejora.md` y retirar sus enlaces vivos, preservando solo referencias históricas dentro de cambios OpenSpec archivados; verificar enlaces con `rg`.
- [ ] 6.3 Renombrar `database/docs/db/databse-diagrama.md` a `database/docs/db/database-diagram.md`, actualizar enlaces vivos y reconstruir el Mermaid desde la DDL final; verificar columnas de Person, `PersonType`, ausencia de `IdentificationType.IsActive`, claves compuestas, trigger/regla de jerarquía e índices relevantes.
- [ ] 6.4 Actualizar `database/docs/db/entities/person.md`, `person-type.md`, `global-tax-identity-registry.md`, `company.md`, `BACKEND_DATABASE_CONTEXT.md`, los contratos de integración y los modelos de entidad activos; verificar que describan N/J/P, `PersonType`, teléfono global existente, capacidad de identificación de 20 y la propiedad tenant de datos comerciales.
- [ ] 6.5 Actualizar `database/README_20260905_crear_bd_registro_global_clientes.md` o reemplazarlo por documentación del nuevo bootstrap sin conservar un nombre engañoso; verificar que las instrucciones indiquen SQLCMD, precondiciones, base vacía y ejecución opcional de semillas.

## 7. Validación por DBA y revisión final

- [ ] 7.1 Solicitar al DBA ejecutar el bootstrap en una instancia SQL Server desechable con una base inexistente y comprobar que crea todos los objetos sin insertar filas; registrar el resultado y comprobar que una segunda ejecución contra la misma base falla sin cambios.
- [ ] 7.2 Solicitar al DBA ejecutar las semillas opcionales en su orden documentado y comprobar la disponibilidad de estados, tipos de identificación, PersonType N/J/P y permisos sin usar datos mock.
- [ ] 7.3 Solicitar al DBA probar integridad de Person/Identification: rechazo de PersonType nulo o inválido, aceptación de P bajo política organizacional, RUC de 13, cédula de 10, pasaporte/identificación exterior alfanuméricos de hasta 20 y rechazo de blancos o longitudes fuera de metadata.
- [ ] 7.4 Solicitar al DBA probar jerarquía e índices: padres válidos, ciclos directos/indirectos/concurrentes rechazados, definiciones únicas de índices y planes/estadísticas razonables para los caminos de FK y jerarquía aprobados.
- [ ] 7.5 Solicitar al DBA comprobar que las rutas protegidas siguen exigiendo permiso efectivo por `UserId`, `CompanyId` y `ProfileId` activo después del reordenamiento del bootstrap; registrar cualquier ajuste de grants necesario.
- [ ] 7.6 Ejecutar revisión estática final de rutas, enlaces y nombres con `rg`, y ejecutar `openspec validate harden-database-schema-bootstrap --strict`; verificar que no haya referencias vivas obsoletas ni errores de especificación.
