# Instalación de Nicole en PostgreSQL

Los [scripts individuales](tables/) crean las [15 tablas](../TABLAS_PROYECTO.md) en el esquema `public` de una base vacía. Requieren PostgreSQL 18 o posterior por el uso de `uuidv7()`. La creación de la base se realiza por separado.

## Conexión local en Windows

La instancia de desarrollo se encuentra en `%LOCALAPPDATA%\NicoleDB-PG18`. Solo escucha en `127.0.0.1`, puerto `5433`. La base es `nicole_db` y el propietario es `nicole_owner`. El archivo privado `pgpass.conf` de esa carpeta contiene las credenciales locales. En pgAdmin usa la entrada de `nicole_owner` para conectarte.

En PowerShell, configura las rutas para la sesión actual y consulta el estado del servidor.

```powershell
$pgRoot = Join-Path $env:LOCALAPPDATA 'NicoleDB-PG18'
$pgBin = Join-Path $pgRoot 'pgsql\bin'
$env:PGPASSFILE = Join-Path $pgRoot 'pgpass.conf'
& "$pgBin\pg_ctl.exe" status -D "$pgRoot\data"
```

La instancia se inicia manualmente. Cuando esté detenida, por ejemplo tras reiniciar Windows, ejecuta lo siguiente.

```powershell
& "$pgBin\pg_ctl.exe" start -D "$pgRoot\data" -l "$pgRoot\postgres.log" -w
```

Para listar las tablas existentes usa la conexión del propietario.

```powershell
& "$pgBin\psql.exe" -X -h 127.0.0.1 -p 5433 -U nicole_owner -d nicole_db -c '\dt public.*'
```

Para detener la instancia al terminar, cierra las conexiones y ejecuta `& "$pgBin\pg_ctl.exe" stop -D "$pgRoot\data" -m smart`.

## Instalación en otra base vacía

Si la base aún no existe, créala con un usuario que tenga permiso `CREATEDB` y asigna como propietario un rol existente. Adapta los datos de conexión a tu servidor. Este ejemplo usa las herramientas de PostgreSQL en el `PATH`.

```powershell
createdb -h 127.0.0.1 -p 5433 -U postgres -O nicole_owner nicole_db
```

### Orden de creación

En pgAdmin, ejecuta los scripts de [tables/](tables/) en orden numérico, sin incluir la subcarpeta `indexes/`.

1. Del `00` al `02` se crean los estados y catálogos de identidad.
2. Del `03` al `06` se crean las personas, empresas, sucursales y puntos de emisión.
3. Del `07` al `12` se crean los usuarios, perfiles, permisos, asignaciones y auditoría.
4. Ejecuta el `13` para las identificaciones y luego el `20` para los clientes.

Para crear todas las tablas en una sola transacción desde PowerShell, ejecuta este bloque en la raíz del repositorio con permiso de creación en `public`.

```powershell
$scripts = Get-ChildItem -LiteralPath database/tables -File -Filter '*-create-table-*.sql' | Sort-Object Name
if ($scripts.Count -ne 15) { throw 'Se esperaban 15 scripts de tablas.' }
$archivos = foreach ($scriptSql in $scripts) {
    '-f'
    $scriptSql.FullName
}
psql -X -1 -v ON_ERROR_STOP=1 -h 127.0.0.1 -p 5433 -U nicole_owner -d nicole_db @archivos
```

Si una tabla ya existe o falla un script, `psql` se detiene y revierte el lote.

## Catálogos iniciales

Después de crear las tablas, ejecuta la [semilla de catálogos](seeds/00-seed-base-catalogs.sql) en la base de destino. Desde la raíz del repositorio, con las variables de conexión local de la primera sección, usa PowerShell.

```powershell
$env:PGCLIENTENCODING = 'UTF8'
& "$pgBin\psql.exe" -X -v ON_ERROR_STOP=1 -h 127.0.0.1 -p 5433 -U nicole_owner -d nicole_db -f database/seeds/00-seed-base-catalogs.sql
```

En una base vacía se insertan 2 estados, 5 tipos de identificación y 3 tipos de persona en una transacción. Al repetir la carga se conservan las filas con la misma clave primaria. Si un código o nombre único pertenece a otra clave, la carga falla y se revierte.

## Permisos iniciales

Ejecuta [01-seed-base-permissions.sql](seeds/01-seed-base-permissions.sql) después de la semilla de catálogos. El estado `A` debe existir en `public.entity_status`. Usa las mismas variables de conexión y codificación de la sección anterior.

```powershell
& "$pgBin\psql.exe" -X -v ON_ERROR_STOP=1 -h 127.0.0.1 -p 5433 -U nicole_owner -d nicole_db -f database/seeds/01-seed-base-permissions.sql
```

La semilla inserta los códigos faltantes en `public.permission` en una transacción. El prefijo del código determina el módulo. La tabla genera el UUID v7, el estado inicial `A` y la fecha de creación. La carga registra `base.seed` como autor. Al repetirla conserva los permisos inactivos, los cambios manuales y los códigos adicionales.

| Módulo | Cantidad inicial | Acciones |
| --- | ---: | --- |
| `company` | 2 | `read`, `update` |
| `user` | 4 | `read`, `create`, `update`, `deactivate` |
| `profile` | 5 | `read`, `create`, `update`, `assign`, `revoke` |
| `permission` | 2 | `read`, `assign` |
| `client` | 5 | `read`, `create`, `update`, `deactivate`, `reactivate` |

La semilla deja 18 permisos y ninguna asignación. Si ya tienes los 17 anteriores, vuelve a ejecutarla para añadir `client.reactivate`. Los perfiles existentes conservan sus asignaciones. Al registrar una empresa, `register_company` asigna al nuevo perfil `ADMIN` los permisos iniciales que estén activos. Puedes revisar el catálogo desde pgAdmin.

```sql
SELECT module_code, code, name, status
FROM public.permission
ORDER BY module_code, code;
```

## Funciones de PostgreSQL

Después de las dos semillas ejecuta como propietario los cinco archivos de [postgresql/](postgresql/) del `01` al `05`. El orden es autorización, identificaciones, personas, registro de empresas y usuarios, y clientes. Desde la raíz del repositorio usa las variables de conexión locales y este bloque para instalar o actualizar todas las funciones en una transacción.

```powershell
$env:PGCLIENTENCODING = 'UTF8'
$partes = Get-ChildItem -LiteralPath database/postgresql -File -Filter '*.sql' | Sort-Object Name
if ($partes.Count -ne 5) { throw 'Se esperaban 5 archivos de funciones.' }
$funciones = foreach ($parte in $partes) {
    '-f'
    $parte.FullName
}
& "$pgBin\psql.exe" -X -1 -v ON_ERROR_STOP=1 -h 127.0.0.1 -p 5433 -U nicole_owner -d nicole_db @funciones
if ($LASTEXITCODE) { throw 'Falló la instalación de funciones.' }
```

La operación crea el esquema interno `nicole_private`, las funciones de `public`, dos triggers y un índice para buscar coincidencias entre cédula y RUC. No crea datos operativos. Consulta la [guía de registro y pruebas](postgresql/README.md) antes de conectar una aplicación.

## Qué conserva esta fase

- Los nombres usan minúsculas y guiones bajos. Las claves UUID se generan con `uuidv7()` y las dos claves numéricas autogeneradas usan `bigint GENERATED ALWAYS AS IDENTITY`.
- Los campos de fecha y hora usan `timestamptz`. La instancia local muestra la hora de `America/Guayaquil`.
- La identificación normalizada se calcula al guardar, convirtiendo a mayúsculas y quitando espacios, guiones y puntos. Su valor es único por tipo de identificación.
- Las claves compuestas mantienen los perfiles dentro de la empresa del usuario y exigen que la identificación de facturación pertenezca a la persona del cliente.
- Las restricciones de texto usan la comparación de PostgreSQL. En esta instancia la unicidad del correo distingue mayúsculas y minúsculas.

Quedan pendientes los triggers que impiden modificar el historial de perfiles y formar ciclos indirectos entre empresas. La tabla `company` sí rechaza que una empresa sea su propia matriz. Los demás scripts de SQL Server, incluidos los índices de `tables/indexes/`, no se ejecutan en PostgreSQL.
