# Administración de empresas registradas en Nicole

Un superadministrador usa su propia cuenta de `app_user` y el [inicio de sesión habitual](authentication.md). La administración de plataforma se abre en `PERSONAL`. Si la cuenta también trabaja en una empresa y entra en `COMPANY`, primero vuelve al espacio personal con `switch_session`. No necesita pertenecer a ninguna empresa para administrar el registro.

## Aprovisionar el primer superadministrador

La [semilla](../seeds/01-seed-base-permissions.sql) prepara el rol `SUPERADMIN` con dos permisos de plataforma. La instalación no crea cuentas ni privilegia al primer usuario. El propietario de la base asigna el rol a una cuenta de confianza identificada por su UUID. Por ejemplo, con ese UUID como parámetro `$1`, una fila devuelta confirma la asignación nueva.

```sql
INSERT INTO public.user_platform_role (user_id, role_code)
SELECT u.user_id, 'SUPERADMIN' FROM public.app_user u
WHERE u.user_id = $1 AND u.status = 'A' AND u.email_verified_at IS NOT NULL
RETURNING user_id, role_code;
```

Para una cuenta de plataforma sin empresa, el propietario puede darla de alta con `nicole_private.insert_account` usando nombres, correo, hash generado por el backend, autor y el indicador de confirmación personal. Completar el flujo normal de verificación del correo antes de asignar el rol. Los servicios carecen de acceso a esta función interna y de escritura directa sobre las asignaciones. Para retirar el rol, el propietario cambia el estado de la asignación a `I`. La siguiente operación vuelve a consultar la autorización vigente.

## Pantalla de empresas registradas

El backend valida la sesión con `nicole_auth`. El campo `platform_permissions` de `get_session_context` contiene los permisos globales en la sesión personal con datos confirmados. En el ERP permanece vacío. El campo `permissions` conserva exclusivamente los permisos empresariales. El perfil empresarial `ADMIN` no concede funciones de plataforma.

Las [dos funciones](13-platform.sql) se invocan con `nicole_api`. El servidor proporciona en `$1` la huella binaria de la sesión vigente. El único UUID de entrada es `$2`, la empresa elegida. La interfaz nunca aporta el actor, la huella ni el resultado de la autorización.

```sql
SELECT * FROM public.list_registered_companies($1);
SELECT public.approve_company($1, $2);
```

| Permiso | Comportamiento |
| --- | --- |
| `platform.company.list` | Mostrar RUC (`identification`), razón social (`business_name`), fecha de registro (`registered_at`), pendiente de aprobación (`approval_pending`) y fecha de aprobación (`approved_at`). Usar `company_id` para identificar la fila. Las pendientes aparecen primero. |
| `platform.company.approve` | Tras la revisión manual del representante, ofrecer «Desbloquear» en una fila pendiente. Confirmar la transacción antes de actualizar el listado. `APPROVED` registra el desbloqueo. `NOOP` indica que la empresa ya había sido aprobada. |

Se exige sesión personal vigente, cuenta habilitada con datos confirmados, rol y permiso activos. Una cuenta vinculada a la empresa no puede aprobarla, aunque tenga el rol global. En ese caso interviene otro superadministrador. Una denegación devuelve `N3001` y una empresa inexistente para el operador autorizado devuelve `N4003`.

## Efectos del desbloqueo

Cada empresa nueva o adicional permanece fuera del selector, de la apertura de sesiones empresariales y de la configuración hasta contar con una fila en `company_approval`. Verificar el correo habilita la cuenta personal independientemente de esta decisión. El registro de la aprobación conserva la primera fecha, el usuario responsable y el login SQL, incluso con dos solicitudes simultáneas.

El desbloqueo no modifica el estado operativo de la empresa, la verificación del correo, la sesión actual ni el acceso a otras empresas. Tampoco incorpora al superadministrador al ERP. Tras recargar las opciones, el titular verificado puede entrar con su perfil vigente y completar la [configuración inicial](company-setup.md). El superadministrador comprueba el RUC y los demás documentos con terceros fuera de Nicole. La aprobación no requiere adjuntos.

Ver [prueba de plataforma](../tests/platform.sql) y [aislamiento de los servicios](../tests/security/roles.sql).
