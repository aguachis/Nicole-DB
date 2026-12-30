# Instalación de Nicole en PostgreSQL

Los [scripts individuales](tables/) crean las [39 tablas](../TABLAS_PROYECTO.md) en el esquema `public` de una base vacía. Requieren PostgreSQL 18 o posterior por el uso de `uuidv7()` y `RETURNING OLD`. La creación de la base se realiza por separado.

## Conexión local en Windows

La instancia de desarrollo se encuentra en `%LOCALAPPDATA%\NicoleDB-PG18`. Solo escucha en `127.0.0.1`, puerto `5433`. La base es `nicole_db` y el propietario es `nicole_owner`. El archivo privado `pgpass.conf` de esa carpeta contiene las credenciales locales. En pgAdmin usa la entrada de `nicole_owner` para conectarte.

En PowerShell, configura las rutas para la sesión actual y consulta el estado del servidor.

```powershell
$pgRoot = Join-Path $env:LOCALAPPDATA 'NicoleDB-PG18'
$pgBin = Join-Path $pgRoot 'pgsql\bin'
$env:PGPASSFILE = Join-Path $pgRoot 'pgpass.conf'
& "$pgBin\pg_ctl.exe" status -D "$pgRoot\data"
```

Para usar también los comandos `psql` y `createdb` de esta guía sin indicar la ruta completa, agrega las herramientas a la sesión actual de PowerShell con `$env:Path = "$pgBin;$env:Path"`.

La instancia se inicia manualmente. Cuando esté detenida, por ejemplo tras reiniciar Windows, ejecuta lo siguiente.

```powershell
& "$pgBin\pg_ctl.exe" start -D "$pgRoot\data" -l "$pgRoot\postgres.log" -w
```

Para listar las tablas existentes usa la conexión del propietario.

```powershell
& "$pgBin\psql.exe" -X -h 127.0.0.1 -p 5433 -U nicole_owner -d nicole_db -c '\dt public.*'
```

Para detener la instancia al terminar, cierra las conexiones y ejecuta `& "$pgBin\pg_ctl.exe" stop -D "$pgRoot\data" -m smart`.

## Instalación en una base vacía

Si la base aún no existe, créala con un usuario que tenga permiso `CREATEDB` y asigna como propietario un rol existente. Adapta los datos de conexión a tu servidor. Este ejemplo usa las herramientas de PostgreSQL en el `PATH`.

```powershell
createdb -h 127.0.0.1 -p 5433 -U postgres -O nicole_owner nicole_db
```

### Orden de creación

En pgAdmin, ejecuta primero los scripts de [tables/](tables/) en orden numérico y después el archivo de índices del paso 6.

1. Del `00` al `03` se crean los estados, tipos, provincias, cantones y personas. Ejecuta los cuatro archivos `02` antes de los tres archivos `03`. Así se crean `taxpayer_type` y `tax_regime` antes de `taxpayer_type_regime` y de `company`.
2. Del `04` al `06` se crean las empresas, sucursales y puntos de emisión. El script `04` completa la FK de `person.company_id` al existir ambas tablas. El representante se enlaza a una ficha de esa misma empresa.
3. Ejecuta los dos archivos `07` en orden alfabético, primero `app_user` y luego `user_company`. Del `08` al `12` se crean perfiles, permisos, asignaciones y auditoría.
4. Del `13` al `17` se crean las identificaciones y los historiales de jerarquía, seguridad, permisos y accesos por empresa.
5. Del `18` al `20` se crean las sesiones, los tokens de cuenta de un solo uso y los clientes. Del `21` al `24` se crean los catálogos y asignaciones de plataforma, la aprobación de empresa y la auditoría local de personas (`person_audit`). Del `25` al `29` se crean las delegaciones, invitaciones, sus historiales y las notificaciones. El archivo `30` crea [company_audit](tables/30-create-table-company-audit.sql) para los cambios posteriores a la configuración.
6. Ejecuta [02-recommended-indexes.sql](tables/indexes/02-recommended-indexes.sql) para crear los 20 índices secundarios. Las 39 tablas ya incluyen los 72 índices de claves primarias y unicidad. Consulta la [guía de índices](tables/indexes/README.md) para verificar la instalación.

Para crear las tablas y los índices en una sola transacción desde PowerShell, ejecuta este bloque en la raíz del repositorio con permiso de creación en `public`.

```powershell
$scripts = Get-ChildItem -LiteralPath database/tables -File -Filter '*-create-table-*.sql' | Sort-Object Name
if ($scripts.Count -ne 39) { throw 'Se esperaban 39 scripts de tablas.' }
$archivos = foreach ($scriptSql in $scripts) {
    '-f'
    $scriptSql.FullName
}
psql -X -1 -v ON_ERROR_STOP=1 -h 127.0.0.1 -p 5433 -U nicole_owner -d nicole_db @archivos -f database/tables/indexes/02-recommended-indexes.sql
if ($LASTEXITCODE) { throw 'Falló la instalación de tablas e índices.' }
```

Si una tabla ya existe o falla un script, `psql` se detiene y revierte el lote.

## Catálogos iniciales

Después de crear las tablas, ejecuta la [semilla de catálogos](seeds/00-seed-base-catalogs.sql) en la base de destino. Desde la raíz del repositorio, con las variables de conexión local de la primera sección, usa PowerShell.

```powershell
$env:PGCLIENTENCODING = 'UTF8'
& "$pgBin\psql.exe" -X -v ON_ERROR_STOP=1 -h 127.0.0.1 -p 5433 -U nicole_owner -d nicole_db -f database/seeds/00-seed-base-catalogs.sql
```

La transacción inserta 2 estados, 5 tipos de identificación, 3 tipos de persona, 2 tipos de contribuyente y 4 regímenes antes de cargar los 6 pares tributarios compatibles. Al repetirla se conservan las filas existentes por clave y los regímenes por código, incluido su UUID original. Un conflicto de nombre con otra clave revierte la carga.

## Permisos iniciales

Ejecuta [01-seed-base-permissions.sql](seeds/01-seed-base-permissions.sql) después de la semilla de catálogos. El estado `A` debe existir en `public.entity_status`. Usa las mismas variables de conexión y codificación de la sección anterior.

```powershell
& "$pgBin\psql.exe" -X -v ON_ERROR_STOP=1 -h 127.0.0.1 -p 5433 -U nicole_owner -d nicole_db -f database/seeds/01-seed-base-permissions.sql
```

La semilla inserta los códigos faltantes en `public.permission` en una transacción. El prefijo del código determina el módulo. La tabla genera el UUID v7, el estado inicial `A` y la fecha de creación. La carga registra `base.seed` como autor. Al repetirla conserva los permisos inactivos, los cambios manuales y los códigos adicionales.

| Módulo | Cantidad inicial | Acciones |
| --- | ---: | --- |
| `company` | 7 | `read`, `setup`, `update`, `access.assign`, `access.revoke`, `hierarchy.read`, `hierarchy.manage` |
| `user` | 4 | `read`, `create`, `update`, `deactivate` |
| `profile` | 6 | `read`, `create`, `update`, `assign`, `revoke`, `delegation.manage` |
| `permission` | 2 | `read`, `assign` |
| `person` | 1 | `update` |
| `client` | 5 | `read`, `create`, `update`, `deactivate`, `reactivate` |

La semilla contiene 25 permisos del ERP y vincula los dos permisos de plataforma a `SUPERADMIN`. Ninguna cuenta recibe ese rol automáticamente. El registro de cada empresa crea un perfil `ADMIN` y le asigna los códigos activos de su lista de 23 permisos, incluidos `company.setup`, `profile.delegation.manage`, `company.access.assign` y `company.access.revoke`. Los dos permisos de jerarquía requieren [asignación expresa](postgresql/corporate.md#habilitar-gestión-corporativa). Repetir la semilla conserva los perfiles existentes.

```sql
SELECT module_code, code, name, status
FROM public.permission
ORDER BY module_code, code;
```

## Provincias y cantones de Ecuador

Ejecuta [02-seed-ecuador.sql](seeds/02-seed-ecuador.sql) con la misma conexión. La carga inserta 24 provincias y 223 cantones en una transacción. Repetirla conserva los registros existentes por código.

```powershell
& "$pgBin\psql.exe" -X -v ON_ERROR_STOP=1 -h 127.0.0.1 -p 5433 -U nicole_owner -d nicole_db -f database/seeds/02-seed-ecuador.sql
```

La semilla usa los datos de [CONALI y el Ministerio de Gobierno del Ecuador](https://www.datosabiertos.gob.ec/dataset/organizacion-territorial-del-estado), bajo [CC BY 4.0](https://creativecommons.org/licenses/by/4.0/). Se contrastó el [CSV 2026 de ecuador-dpa](https://github.com/www-ec/ecuador-dpa) con el [clasificador de CONALI del 17 de julio de 2026 distribuido por geoecu](https://github.com/f-slg/geoecu/blob/main/data/dpa.rda). Se usó el código `0809` para Borbón y se ajustaron nombres, tildes y espacios. Se excluyen las parroquias y las zonas en estudio.

## Funciones de PostgreSQL

Después de las tres semillas ejecuta como propietario los dieciocho archivos SQL de [postgresql/](postgresql/) del `01` al `18` en una transacción. El orden es autorización, identificaciones, personas, registro, clientes, acceso por empresa, jerarquía, auditoría, tokens, inicio de sesión, sesiones, [configuración de empresa](postgresql/company-setup.md), [administración de plataforma](postgresql/platform.md), [delegaciones e invitaciones](postgresql/14-invitations.sql), [catálogos](postgresql/15-catalogs.sql), [consultas](postgresql/16-queries.sql), [perfiles y permisos](postgresql/17-profiles.sql) y [empresa](postgresql/18-company.sql). Usa este bloque desde la raíz del repositorio con las variables de conexión locales.

```powershell
$env:PGCLIENTENCODING = 'UTF8'
$partes = Get-ChildItem -LiteralPath database/postgresql -File -Filter '*.sql' | Sort-Object Name
if ($partes.Count -ne 18) { throw 'Se esperaban 18 archivos de funciones.' }
$funciones = foreach ($parte in $partes) {
    '-f'
    $parte.FullName
}
& "$pgBin\psql.exe" -X -1 -v ON_ERROR_STOP=1 -h 127.0.0.1 -p 5433 -U nicole_owner -d nicole_db @funciones
if ($LASTEXITCODE) { throw 'Falló la instalación de funciones.' }
```

La operación crea el esquema interno `nicole_private`, las vistas de cuentas, perfiles, permisos y sesiones, las funciones y los triggers de validación y auditoría. Instala el lote completo antes de registrar datos. Las funciones de acceso dependen de los [triggers del archivo 08](postgresql/08-audit.sql) para escribir los historiales. La instalación deja 39 tablas, 365 columnas, 92 índices, 29 triggers de aplicación y 63 funciones autorizadas para los grupos de PostgreSQL (3 de registro, 21 de autenticación y 39 de plataforma y ERP).

## Permisos de conexión del backend

Usa una base dedicada a Nicole. El paso de permisos retira a `PUBLIC` la conexión y los objetos temporales de esa base, así como el acceso a los objetos de `public` y `nicole_private`. Revisa primero cualquier otra conexión que dependa de esos permisos. El propietario conserva el acceso.

Ejecuta [00-create-roles.sql](security/00-create-roles.sql) con un administrador con `CREATEROLE` una vez por clúster. Después, como propietario de la base y de sus objetos, aplica [01-service-grants.sql](security/01-service-grants.sql) en cada base de Nicole. Repite el segundo paso si cambia la lista de funciones autorizadas.

```powershell
& "$pgBin\psql.exe" -X -v ON_ERROR_STOP=1 -h 127.0.0.1 -p 5433 -U postgres -d postgres -f database/security/00-create-roles.sql
if ($LASTEXITCODE) { throw 'Falló la creación de grupos de servicio.' }
& "$pgBin\psql.exe" -X -v ON_ERROR_STOP=1 -h 127.0.0.1 -p 5433 -U nicole_owner -d nicole_db -f database/security/01-service-grants.sql
if ($LASTEXITCODE) { throw 'Falló la configuración de permisos.' }
```

Los grupos carecen de contraseña y de inicio de sesión. La [guía de seguridad](security/README.md) explica cómo conectar cada servicio, comprobar los permisos y consultar los eventos. Las [pruebas funcionales](postgresql/README.md#pruebas) se ejecutan en una base desechable.

## Reglas del esquema

La [guía de autenticación](postgresql/authentication.md) detalla la verificación obligatoria del correo, el límite de intentos y la apertura de una única sesión por cuenta.

- Los nombres usan minúsculas y guiones bajos. Las claves UUID se generan con `uuidv7()` y las claves numéricas autogeneradas usan `bigint GENERATED ALWAYS AS IDENTITY`.
- Los campos de fecha y hora usan `timestamptz`. La instancia local muestra la hora de `America/Guayaquil`.
- En `person_identification` la identificación normalizada se calcula al guardar, convirtiendo a mayúsculas y quitando espacios, guiones y puntos. Su valor es único dentro de cada empresa y tipo de identificación.
- En `company` la identificación es un RUC único de 13 dígitos. El ambiente inicial es `TEST` y también se admite `PROD`. La moneda y el idioma se fijan en `USD` y `es`. Se admite `America/Guayaquil` por defecto o `Pacific/Galapagos`. La configuración exige el par tributario compatible y sus respuestas explícitas.
- Cada empresa debe tener una única sucursal matriz activa al confirmar la transacción. El índice parcial de [sucursales](tables/05-create-table-company-branch.sql) garantiza la unicidad y los triggers de [registro](postgresql/04-registration.sql) comprueban su existencia.
- Los códigos de establecimiento y punto de emisión se guardan como tres dígitos. Las direcciones admiten 500 caracteres. La matriz requiere un cantón activo al finalizar. El campo `company_branch.canton_code` referencia a `canton`, donde los dos primeros dígitos del código determinan la provincia.
- Las claves compuestas exigen una vinculación de la cuenta y un perfil de la misma empresa. La identificación de facturación debe pertenecer a la persona del cliente.
- La cuenta es global. Cada `user_company` referencia su ficha local. El índice `uq_user_company_active_person` reserva la ficha a una cuenta mientras el vínculo siga activo, incluso bloqueado. El registro guarda el correo en minúsculas y sin espacios. La tabla exige ese formato y la unicidad del correo. Los nombres de perfil conservan su escritura y son únicos por empresa al comparar `lower(name)`.
- Los códigos de identificación se escriben en mayúsculas y los permisos en minúsculas. El módulo de cada permiso debe coincidir con la parte anterior al primer punto.

Los diez historiales rechazan modificaciones, borrados y vaciados. La jerarquía impide ciclos directos e indirectos. El [archivo 07 de funciones](postgresql/07-company-hierarchy.sql) instala el trigger `check_company_hierarchy` que valida la relación con la matriz.
