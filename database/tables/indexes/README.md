# Índices de Nicole en PostgreSQL

La [instalación inicial](../../README-bootstrap.md#orden-de-creación) crea 64 índices en `public`. Las tablas definen 24 claves primarias, 22 restricciones únicas y tres índices únicos para el nombre del perfil por empresa, la identificación principal por persona y la única sesión sin revocar de una cuenta. [02-recommended-indexes.sql](02-recommended-indexes.sql) reúne los 15 índices secundarios. Ejecútalo después de las tablas y antes de cargar las semillas.

## Consultas cubiertas

| Consulta | Claves del índice secundario |
| --- | --- |
| Filiales y empresas de un representante | Dos índices parciales en `company`, uno por `parent_company_id` y otro por `representative_id`, para valores presentes. |
| Usuarios de una empresa | `user_company (company_id)`. La clave única existente comienza por usuario. |
| Usuarios de un perfil y perfiles con un permiso | `user_profile (profile_id, company_id, status)` y `profile_permission (permission_id)`. |
| Comprobantes pendientes de una cuenta | `account_token (user_id, purpose)` para tokens sin uso ni revocación. La operación comprueba la fecha de vencimiento por separado. |
| Documentos de una persona y coincidencias cédula/RUC | `person_identification (person_id, person_identification_id)` y la expresión `left(normalized_identification, 10)` con el tipo de documento. |
| Clientes por empresa y estado | `client (company_id, status, created_at DESC, client_id DESC)` para una página ordenada del más reciente al más antiguo. |
| Referencias de facturación | `client (person_id, default_billing_identification_id)` cubre la persona y el par usado por la clave foránea. |
| Historiales | Cinco índices por empresa, cuenta, cuenta y empresa, o perfil y empresa, según el historial. Ordenan por fecha e identificador descendentes para desempatar. Los eventos de seguridad anónimos quedan fuera del índice por usuario. |

El índice único parcial `uq_user_session_unrevoked` de [user_session](../18-create-table-user-session.sql) impide dos filas sin revocar para el mismo `user_id`, incluso en empresas distintas. También sirve para encontrar la sesión que se va a cerrar. La apertura revoca la fila anterior aunque ya haya caducado.

Las búsquedas por persona y correo en `app_user`, huellas de tokens, códigos de permisos, sucursales de una empresa y puntos de una sucursal ya tienen claves únicas adecuadas. Para las asignaciones por usuario, la comparación con cuatro empresas y dos perfiles por empresa no mostró ahorro de bloques al añadir otro índice por usuario y empresa. Se conserva la clave única `(user_id, profile_id)`.

## Verificar la instalación

[La prueba de inventario](../../tests/indexes.sql) verifica las tablas, claves, orden, filtros y validez de los índices y detecta duplicados. Repetir el archivo de índices conserva los existentes por nombre. Si su definición difiere, la prueba lo señala. El proyecto prepara bases nuevas y no modifica índices instalados anteriormente.

```powershell
psql -X -v ON_ERROR_STOP=1 -h 127.0.0.1 -p 5433 -U nicole_owner -d nicole_pruebas -f database/tests/indexes.sql
```

## Comparar planes de ejecución

Usa otra base desechable vacía, por ejemplo `nicole_planes`. Ejecuta solo los pasos 1 a 5 de [creación de tablas](../../README-bootstrap.md#orden-de-creación) y las tres semillas. El propio ensayo instala los índices secundarios dentro de una transacción. Ejecuta desde la raíz del repositorio con el propietario.

```powershell
psql -X -v ON_ERROR_STOP=1 -h 127.0.0.1 -p 5433 -U nicole_owner -d nicole_planes -f database/tests/performance/index-plans.sql
```

[El ensayo](../../tests/performance/index-plans.sql) crea datos ficticios, ejecuta `ANALYZE` y mide [19 consultas](../../tests/performance/queries.sql) dos veces con `EXPLAIN (ANALYZE, BUFFERS)`. La primera pasada usa los 49 índices de claves y unicidad. La segunda conserva las mismas filas y añade los 15 secundarios. El ensayo termina con `ROLLBACK`. Las secuencias pueden avanzar.

### Resultados de referencia en PostgreSQL 18.7

Se simularon 1.000 empresas, 4.000 cuentas, 12.000 clientes, 64.000 sesiones históricas y actuales, de las cuales 4.000 están sin revocar, y 96.000 eventos de perfiles. Cada cifra suma `shared hit` y `shared read` del nodo superior del plan, sin contar la planificación ni volver a sumar los nodos hijos.

| Consulta de ejemplo | Bloques con claves y unicidad | Bloques con índices secundarios |
| --- | ---: | ---: |
| Documentos de una persona | 194 | 4 |
| Usuarios de un perfil en una empresa pequeña | 458 | 12 |
| Sesiones sin revocar de una cuenta en una empresa | 3 | 3 |
| Solicitudes de recuperación pendientes | 193 | 3 |
| Últimos 25 clientes activos de una empresa grande | 207 | 4 |
| Historial de perfiles de una cuenta por empresa | 2.043 | 4 |
| Perfiles con un permiso restringido | 410 | 7 |
| Perfiles con un permiso muy extendido | 410 | 413 |

El beneficio depende de cuántas filas devuelve la consulta. Se conserva el índice inverso de permisos por la mejora al consultar asignaciones poco frecuentes. En el caso más extendido se accedió a tres bloques adicionales. Estas mediciones reflejan la carga simulada y pueden cambiar según la distribución de los datos, las estadísticas y la versión de PostgreSQL.
