# Permisos y auditoría de Nicole

## Conexión de los servicios

Sigue el [orden de instalación](../README-bootstrap.md#permisos-de-conexión-del-backend). El administrador crea los grupos de PostgreSQL y el propietario de la base aplica los permisos. Los grupos se comparten en todo el clúster. Separa los entornos en clústeres distintos si sus credenciales deben estar aisladas.

| Grupo de PostgreSQL | Funciones disponibles |
| --- | --- |
| `nicole_registration` | `register_company`, `register_company_for_user` y [list_public_catalog](../postgresql/management.md). La segunda exige una cuenta habilitada y verificada. |
| `nicole_auth` | Las 21 funciones de [autenticación](../postgresql/authentication.md) para gestionar credenciales, perfiles, sesiones, contexto, confirmación de datos, verificación de correo, cambio y recuperación de contraseña, invitaciones personales, notificaciones y catálogos de sesión. |
| `nicole_api` | Las 39 funciones de [plataforma](../postgresql/platform.md), configuración inicial, validación, autorización, personas, clientes, usuarios, delegaciones, [perfiles, permisos y edición de empresa](../postgresql/management.md), invitaciones, acceso por empresa y jerarquía de la [lista de permisos](01-service-grants.sql). |

Los tres grupos reciben `CONNECT`, `USAGE` en el esquema `public` y `EXECUTE` en las funciones indicadas. Carecen de permisos sobre tablas, secuencias, vistas privadas y funciones internas. El script retira a `PUBLIC` los [permisos predeterminados de PostgreSQL](https://www.postgresql.org/docs/18/ddl-priv.html) de conexión y tablas temporales en esta base dedicada. También retira la ejecución pública de futuras funciones creadas por el propietario en la base.

Cada servicio usa su propia cuenta de PostgreSQL. Este ejemplo de aprovisionamiento inicial usa `psql` como administrador en el clúster de destino. Los comandos `\password` solicitan las contraseñas de forma interactiva. Guarda las credenciales fuera del repositorio y del frontend.

```sql
CREATE ROLE nicole_api_login LOGIN INHERIT IN ROLE nicole_api;
CREATE ROLE nicole_auth_login LOGIN INHERIT IN ROLE nicole_auth;
CREATE ROLE nicole_registration_login LOGIN INHERIT IN ROLE nicole_registration;
\password nicole_api_login
\password nicole_auth_login
\password nicole_registration_login
```

Usa un grupo por login y reserva el propietario para instalación y mantenimiento. Si el backend comparte un proceso, separa las conexiones según la función del servicio. El perfil del ERP sigue definiendo los permisos de negocio. El backend obtiene los UUID de usuario, empresa y perfil de la sesión verificada. Los valores enviados por el navegador requieren validación antes de usarse.

Las [funciones con privilegios del propietario](https://www.postgresql.org/docs/18/sql-createfunction.html#SQL-CREATEFUNCTION-SECURITY) fijan `search_path` en `pg_catalog, pg_temp` y usan nombres de esquema explícitos. Instala funciones y revocaciones en una transacción. Revisa la lista de permisos y las pruebas al incorporar otra función pública.

## Eventos de auditoría

Los [triggers del archivo 08](../postgresql/08-audit.sql) registran cada cambio en la misma transacción que los datos. Un error que revierte la operación también revierte sus eventos. Al registrar un intento fallido, confirma la llamada a `finish_login` antes de responder al cliente. Lanzar una excepción que revierta la transacción perdería ese registro.

| Historial | Qué registra |
| --- | --- |
| `company_approval` | Primer desbloqueo por empresa, cuenta del [superadministrador](../postgresql/platform.md), fecha y login de PostgreSQL. |
| `company_audit` | Valores anteriores y nuevos de los campos modificados tras el cierre de [configuración](../postgresql/18-company.sql), incluido el cambio de representante. |
| `company_hierarchy_audit` | Matriz anterior y nueva de cada [cambio de jerarquía](../postgresql/07-company-hierarchy.sql). |
| `user_company_audit` | Vinculación, revocación, reactivación, bloqueo y desbloqueo en una empresa. Estado y bloqueo pueden generar dos eventos en una sola actualización. |
| `user_profile_audit` | Asignación, revocación y reactivación de cada perfil de usuario. |
| `profile_permission_audit` | Asignación, revocación y reactivación de cada permiso, incluida la carga inicial del perfil `ADMIN`. La empresa se obtiene del perfil. |
| `user_security_audit` | Cambios de cuenta, recuperación, cierres, revocaciones y transiciones. Empresa y perfil quedan nulos para el ámbito personal. |
| `person_audit` | Datos anteriores y nuevos de cada corrección de una persona local. |
| `profile_delegation_audit` | Cambios de la matriz de delegaciones entre perfiles de la empresa. |
| `company_invitation_history` | Oferta, reenvío, cambio de perfil, aceptación, rechazo, cancelación o vencimiento de la invitación. |

En las tablas de asignaciones y delegaciones, un alta activa genera `ASSIGN`. Una fila dada de alta inactiva o modificada a inactiva registra `REVOKE`. La vuelta a activa registra `REACTIVATE`. Repetir el mismo estado conserva el historial. Usa el estado para dar de baja una asignación, pues las claves foráneas del historial conservan su referencia.

El campo `database_user` identifica el login de PostgreSQL que abrió la conexión. `actor` identifica al responsable de la operación. Al escribir como propietario, especifica `created_by` en las altas y actualiza `updated_by` en cada cambio con un UUID o identificador de servicio para evitar reutilizar un responsable anterior. Si falta el valor o está en blanco, se usa el login SQL. Mantén correos, contraseñas, tokens y huellas fuera de los identificadores de auditoría, según las [recomendaciones de registro de OWASP](https://cheatsheetseries.owasp.org/cheatsheets/Logging_Cheat_Sheet.html#data-to-exclude).

Los diez historiales rechazan `UPDATE`, `DELETE` y `TRUNCATE` con el código `N4003`, incluso si la sentencia afecta a cero filas. Los grupos de servicio tampoco pueden insertar eventos directamente. El propietario y los superusuarios conservan capacidad administrativa sobre los objetos y los triggers.

### Contrato para autenticación

| Cambio confirmado | Evento |
| --- | --- |
| Avanza `last_login_at` | `LOGIN_SUCCESS` al abrir la sesión. Listar perfiles conserva la fecha anterior. |
| Cambia el contexto | `SESSION_REVOKED` identifica el origen y `CONTEXT_CHANGED` el destino. Ambos eventos se confirman juntos y conservan el último inicio. |
| Aumenta `failed_login_attempts` | `LOGIN_FAILED` por actualización. Incrementa una vez por intento. |
| Correo desconocido | El servicio llama una vez a `SELECT public.finish_login(NULL, NULL, false, NULL)`. Queda un `LOGIN_FAILED` sin cuenta ni correo. |
| Se fija o modifica un `locked_until` futuro | `TEMPORARY_LOCK`. Puede acompañar un fallo. |
| Cambia `app_user.is_blocked` | `BLOCK` o `UNBLOCK` global. |
| Cambia `password_hash` | `PASSWORD_CHANGED`. También se registra si se sustituye la huella por una nueva. |
| Se registra una nueva fecha en `email_verified_at` | `EMAIL_VERIFIED`. |
| Se crea una solicitud de recuperación o se marca `used_at` por primera vez | `PASSWORD_RESET_REQUESTED` o `PASSWORD_RESET`. El consumo y el cambio de contraseña deben confirmarse juntos. |
| Se registra `revoked_at` en una sesión | `LOGOUT` si `revocation_code` lo indica y `revoked_by` es el titular. En los demás casos se registra `SESSION_REVOKED` con el responsable o el login SQL. |

El [contrato de autenticación](../postgresql/authentication.md) detalla qué valores comprueba el backend y cuándo confirmar cada operación. El administrador puede revisar, por ejemplo, los eventos recientes de una cuenta con esta consulta parametrizada.

```sql
SELECT occurred_at, operation_code, company_id, profile_id, actor, database_user
FROM public.user_security_audit
WHERE user_id = $1
ORDER BY occurred_at DESC, user_security_audit_id DESC
LIMIT 25;
```

## Prueba de permisos

Instala la base completa y ambos scripts de seguridad en un entorno desechable. Ejecuta [roles.sql](../tests/security/roles.sql) desde la raíz con un administrador de pruebas que pueda crear un rol, asumir los tres grupos y consultar los historiales.

```powershell
psql -X -v ON_ERROR_STOP=1 -h 127.0.0.1 -p 5433 -U postgres -d nicole_pruebas -f database/tests/security/roles.sql
```

La prueba verifica los permisos efectivos, ejecuta funciones con cada grupo e intenta operaciones prohibidas. Finaliza con `ROLLBACK`, incluido el rol de control. Ejecútala junto con las [once pruebas del propietario](../postgresql/README.md#pruebas).
