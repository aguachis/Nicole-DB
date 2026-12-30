# Índices de Nicole en PostgreSQL

La [instalación inicial](../../README-bootstrap.md#orden-de-creación) crea 92 índices en `public`. De ellos, 72 respaldan claves primarias y unicidad. Incluyen los índices únicos para la cuenta activa por persona y empresa, la matriz por empresa, el nombre de perfil, la identificación principal, la sesión sin revocar y la invitación pendiente por persona local. [02-recommended-indexes.sql](02-recommended-indexes.sql) reúne los 20 índices secundarios. Ejecútalo después de las tablas y antes de las semillas.

## Consultas cubiertas

| Consulta | Claves utilizadas |
| --- | --- |
| Filiales | `company (parent_company_id)` cuando hay una matriz. La PK basta para consultar al representante de una empresa. |
| Usuarios de una empresa | `user_company (company_id, person_id)` incluye el historial inactivo. `uq_user_company_active_person` impide duplicar vínculos activos incluso durante un bloqueo. |
| Usuarios de un perfil y perfiles con un permiso | `user_profile (profile_id, company_id, status)` y `profile_permission (permission_id)`. |
| Comprobantes pendientes de una cuenta | `account_token (user_id, purpose)` para tokens sin uso ni revocación. La operación comprueba la fecha de vencimiento por separado. |
| Documentos de una persona y coincidencias cédula/RUC | `person_identification (company_id, left(normalized_identification, 10), identification_type_id)` limita la comparación a la empresa activa. |
| Clientes por empresa y estado | `client (company_id, status, created_at DESC, client_id DESC)` para una página ordenada del más reciente al más antiguo. |
| Referencias de facturación | Las claves únicas de `client (company_id, person_id)` y `person_identification (company_id, person_id, person_identification_id)` cubren la búsqueda por ficha y el listado de documentos. |
| Delegaciones | `profile_delegation (company_id, target_profile_id)` permite localizar los perfiles que pueden asignar el destino. |
| Invitaciones | Las consultas por correo y vencimiento se limitan a las pendientes. El índice por empresa, estado, vencimiento e identificador ordena la consulta administrativa. |
| Notificaciones | `user_notification (user_id, created_at DESC)` para avisos sin leer. |
| Historiales | Nueve índices de historial por empresa, persona, cuenta, perfil, delegación o invitación. Incluyen `company_audit (company_id, occurred_at DESC, company_audit_id DESC)`. Ordenan por fecha e identificador descendentes. Los eventos anónimos quedan fuera del índice de seguridad por usuario. |

El índice único parcial `uq_user_session_unrevoked` de [user_session](../18-create-table-user-session.sql) impide dos filas sin revocar para el mismo `user_id`, incluso en empresas distintas. También sirve para encontrar la sesión que se va a cerrar. La apertura revoca la fila anterior aunque ya haya caducado.

Las búsquedas por correo en `app_user`, huellas de tokens, códigos de permisos, sucursales de una empresa y puntos de una sucursal ya tienen claves únicas adecuadas. Para las asignaciones por usuario, la comparación con cuatro empresas y dos perfiles por empresa no mostró ahorro de bloques al añadir otro índice por usuario y empresa. Se conserva la clave única `(user_id, profile_id)`.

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

[El ensayo](../../tests/performance/index-plans.sql) crea datos ficticios, ejecuta `ANALYZE` y mide [19 consultas](../../tests/performance/queries.sql) dos veces con `EXPLAIN (ANALYZE, BUFFERS)`. La primera pasada usa los 71 índices de claves y unicidad. La segunda conserva las mismas filas y añade los 19 secundarios. El ensayo termina con `ROLLBACK`. Las secuencias pueden avanzar.

### Resultados de referencia en PostgreSQL 18.7

Se simularon 1.000 empresas, 4.000 cuentas, 12.000 clientes, 64.000 sesiones históricas y actuales, de las cuales 4.000 están sin revocar, y 96.000 eventos de perfiles. Cada cifra suma `shared hit` y `shared read` del nodo superior del plan, sin contar la planificación ni volver a sumar los nodos hijos.

| Consulta de ejemplo | Bloques con claves y unicidad | Bloques con índices secundarios |
| --- | ---: | ---: |
| Documentos de una persona | 4 | 4 |
| Coincidencia local cédula/RUC | 225 | 3 |
| Usuarios de un perfil en una empresa pequeña | 458 | 6 |
| Sesiones sin revocar de una cuenta en una empresa | 3 | 3 |
| Solicitudes de recuperación pendientes | 193 | 3 |
| Últimos 25 clientes activos de una empresa grande | 207 | 4 |
| Historial de perfiles de una cuenta por empresa | 2.043 | 4 |
| Perfiles con un permiso restringido | 410 | 7 |
| Perfiles con un permiso muy extendido | 410 | 413 |

El beneficio depende de cuántas filas devuelve la consulta. Se conserva el índice inverso de permisos por la mejora al consultar asignaciones poco frecuentes. En el caso más extendido se accedió a tres bloques adicionales. Estas mediciones reflejan la carga simulada y pueden cambiar según la distribución de los datos, las estadísticas y la versión de PostgreSQL.
