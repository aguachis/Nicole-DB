# Cuentas multiempresa y estructura corporativa

Cada empresa tiene una sucursal principal identificada por `company_branch.is_main`. El [registro](04-registration.sql) la crea tanto para la primera empresa como para las siguientes del mismo titular. La jerarquía entre empresas se gestiona por separado mediante `company.parent_company_id`. Una empresa independiente mantiene ese campo en `NULL`.

## Registro y sesión

El [registro individual](README.md#1-crear-la-primera-empresa-y-su-administrador) crea la cuenta, la empresa independiente, la sucursal, el punto de emisión, el vínculo y el perfil en la misma transacción. El titular debe [confirmar su correo](authentication.md) antes de entrar al ERP. Toda empresa requiere [aprobación independiente](platform.md) para aparecer en el selector. Al registrar, el representante legal es el único usuario con el único perfil inicial `ADMIN`. Con la semilla completa se asignan 23 permisos. Durante la configuración solo es efectivo `company.setup`. Después se habilitan los otros 22, incluidos los de acceso local. La jerarquía requiere permisos adicionales.

Para dar de alta otra empresa del mismo titular, el servicio de registro autentica al usuario y usa su identificador de sesión como `$1`, el RUC de la nueva empresa como `$2` y su razón social como `$3`. La función crea una persona local nueva para el representante inicial con los nombres de la cuenta. Conserva el mismo `user_id`, utiliza otro `person_id` y nunca consulta ni copia identificaciones de otras empresas. Si se proporciona el documento local, envía juntos los argumentos nombrados `p_type_code` y `p_identification`. Si se omiten, [completa la primera identificación](company-setup.md) al confirmar al titular como representante de esa empresa. La jerarquía entre empresas tampoco comparte fichas.

```sql
SELECT * FROM public.register_company_for_user($1, $2, $3);
SELECT * FROM public.list_session_profiles($1);
```

La segunda llamada usa `nicole_auth` y devuelve una fila por combinación activa de empresa y perfil. Al iniciar, el backend abre automáticamente el único par, muestra el selector si hay varios o abre `PERSONAL` si la lista está vacía. Registrar una empresa desde una sesión abierta conserva el contexto. Para entrar en ella, usa [`switch_session`](authentication.md#6-cambiar-de-contexto) con contraseña.

La aplicación conserva `user_id`, `company_id` y `profile_id` en la sesión autenticada. Las funciones confían en el backend para identificar al usuario. Nunca aceptes el identificador del actor ni confirmaciones de identidad directamente del formulario. Las llamadas siguientes usan esos tres valores en las posiciones `$1`, `$2` y `$3`.

## Estado de la cuenta

Los campos de `app_user` pertenecen a la cuenta global. Cambiar sus nombres no actualiza las fichas locales. En cada empresa, `user_company.person_id` debe identificar a una persona natural activa para otorgar acceso.

| Campo | Valor inicial | Uso |
| --- | --- | --- |
| `last_login_at` | `NULL` | Último inicio de sesión exitoso. |
| `password_changed_at` | `NULL` | Último cambio posterior a la creación de la contraseña. |
| `failed_login_attempts` | `0` | Contador de intentos fallidos. Solo admite valores no negativos. |
| `locked_until` | `NULL` | Una fecha futura suspende el acceso hasta ese instante. |
| `email_verified_at` | `NULL` | Fecha de verificación del correo actual. |
| `phone` | `NULL` | Teléfono opcional de la cuenta, independiente del contacto comercial de cada empresa. |

La vista interna `active_accounts` exige una cuenta activa con correo verificado y sin cambio obligatorio de contraseña. Excluye cuentas bloqueadas por el administrador o con un bloqueo temporal vigente. Cuando vence el plazo, la vista vuelve a evaluar las demás condiciones. El bloqueo local de `user_company` se aplica solo a la empresa correspondiente.

La función `finish_login` bloquea la cuenta durante 15 minutos tras cinco intentos fallidos consecutivos. Los [triggers de auditoría](08-audit.sql) registran los cambios efectivos. La apertura de la sesión registra el acceso exitoso.

## Sesiones y recuperación por correo

La tabla `user_session` distingue la sesión `PERSONAL` sin empresa ni perfil de la sesión `COMPANY` con ambos identificadores. La vista privada `active_sessions` comprueba la vigencia y, en `COMPANY`, la asignación del perfil elegido. La jerarquía exige una sesión en su raíz y comprueba aparte los permisos del mismo actor en las demás empresas implicadas.

Cada cuenta conserva una única sesión sin revocar entre todas las empresas. La apertura en otro dispositivo o empresa cierra la anterior. El backend valida la huella de la sesión en cada solicitud con `validate_session` antes de usar los identificadores devueltos.

La tabla `account_token` guarda únicamente la huella de cada comprobante y su finalidad, vigencia y estado. La [guía de autenticación](authentication.md) cubre los enlaces por correo, la selección del perfil y el cambio y recuperación de contraseña. Consulta los [historiales de seguridad y acceso](../security/README.md#eventos-de-auditoría) para interpretar los eventos.

## Sucursales y puntos de emisión

El perfil elegido determina las acciones autorizadas en toda la empresa, incluidas las sucursales y los puntos de emisión que se creen después de vincular la cuenta. No se requieren asignaciones individuales. Para listar las sucursales activas y sus puntos activos usa el usuario, la empresa y el perfil de la sesión.

```sql
SELECT * FROM public.list_company_branches($1, $2, $3);
```

La consulta exige `company.read` y devuelve una fila por punto activo. La última columna, `is_main`, identifica la matriz en todas sus filas, independientemente del nombre o código. Una sucursal sin puntos activos aparece una vez con los campos del punto en `NULL`. El permiso de consulta no concede acciones de emisión.

El bloqueo local revoca las sesiones de esa empresa y conserva los perfiles asignados. La revocación de acceso también desactiva los perfiles de esa cuenta en la empresa. En ambos casos se registra el administrador en `revoked_by` y un evento `SESSION_REVOKED` por sesión revocada. Volver a vincular la cuenta reactiva solo el perfil elegido.

## Habilitar gestión corporativa

El propietario asigna los permisos aprobados a perfiles concretos de cada empresa. Esta consulta parametrizada agrega uno por vez. Usa el UUID de la empresa, el UUID del perfil, el código autorizado y el identificador del responsable. Una asignación inactiva se conserva para revisión.

```sql
INSERT INTO public.profile_permission (profile_id, permission_id, created_by)
SELECT pr.profile_id, pm.permission_id, $4
FROM public.profile pr JOIN public.permission pm ON pm.code = $3
WHERE pr.company_id = $1 AND pr.profile_id = $2 AND pr.status = 'A' AND pm.status = 'A'
  AND pm.code IN ('company.hierarchy.read', 'company.hierarchy.manage')
ON CONFLICT (profile_id, permission_id) DO NOTHING;
```

## Vincular una cuenta existente

Toda incorporación o reincorporación requiere una invitación por enlace de correo. Un miembro activo y sin bloqueo puede recibir directamente otro perfil. Los [permisos y delegaciones](14-invitations.sql) se comprueban en la empresa de destino y con el perfil activo. En las llamadas de administración, `$1`, `$2` y `$3` identifican al actor, su empresa y su perfil.

### Delegar y compartir ADMIN

La matriz de delegaciones empieza vacía. Una vez configurada la empresa, el permiso `profile.delegation.manage` permite habilitar expresamente la delegación de un perfil a otro. Los permisos efectivos del destino deben estar incluidos en los del actor en la etapa actual. La asignación histórica de `company.setup` deja de intervenir al completar la configuración.

```sql
-- Desde ADMIN, autorizar la asignación del mismo perfil a otra persona.
SELECT public.set_profile_delegation($1, $2, $3, $3, $3, true);
-- Solo para un miembro activo. $4 identifica la cuenta de destino.
SELECT * FROM public.assign_user_profile($1, $2, $3, $4, $3);
```

La delegación devuelve `ASSIGN`, `REACTIVATE`, `REVOKE` o `NOOP`. La asignación requiere `profile.assign`, delegación vigente y un destinatario distinto del actor. Devuelve `action` y `recipient_email`. Una asignación efectiva registra la auditoría y una notificación. Repetirla devuelve `NOOP` con correo nulo. Ambos administradores comparten el mismo `profile_id`. Se conservan el representante legal, los permisos de plataforma y la sesión en uso.

### Incorporar o reincorporar por invitación

Con `user.create`, `profile.assign` y la delegación vigente, indicar en `$4` el perfil ofrecido, en `$5` el correo, en `$6` y `$7` el tipo y número de identificación local, en `$8` y `$9` el nombre y apellido y en `$10` la huella binaria de 32 bytes del enlace enviado al correo. Se admite un segundo nombre opcional al final.

```sql
SELECT * FROM public.create_company_invitation($1, $2, $3, $4, $5, $6, $7, $8, $9, $10);
```

El resultado incluye `company_invitation_id`, `status`, `expires_at` y `duplicate`. Solo se admite una invitación pendiente por empresa y persona. Reenviar o cambiar el perfil con `resend_company_invitation` exige una huella nueva, invalida la anterior, renueva siete días y conserva al creador en el historial. La aceptación revalida al último responsable, sus permisos y la delegación. Si perdió autorización, la oferta sigue pendiente hasta su vencimiento y otro responsable autorizado puede reenviarla.

En las siguientes llamadas de `nicole_auth`, `$1` es la huella del enlace. Una consulta de invitaciones o notificaciones no concede acceso ni sustituye el enlace. Cada ejemplo es una alternativa.

```sql
-- Cuenta existente. $2 es la huella de la sesión de la cuenta invitada.
SELECT * FROM public.accept_company_invitation($1, $2);
-- Cuenta nueva. $2 es el hash de su propia contraseña.
SELECT * FROM public.accept_company_invitation($1, NULL, $2);
-- Rechazo. La sesión es opcional y debe coincidir si se proporciona.
SELECT public.reject_company_invitation($1, $2);
```

La aceptación devuelve `user_id, company_id, profile_id, status`. `ACCEPTED` registra juntos el consentimiento, vínculo y perfil. La cuenta nueva debe verificar el correo y confirmar sus datos. El rechazo devuelve `REJECTED` y conserva los accesos. Una oferta vencida devuelve `EXPIRED`. Al reincorporar una cuenta, solo se habilita el perfil aceptado.

### Retirar perfiles y gestionar el vínculo

En cada llamada `$4` es el usuario de destino. El perfil activo debe estar autorizado y el actor no puede modificar su propio acceso.

```sql
-- $5 identifica el perfil que se retira.
SELECT public.revoke_user_profile($1, $2, $3, $4, $5);
-- $5 contiene el motivo obligatorio del bloqueo o la desvinculación.
SELECT public.set_company_access_blocked($1, $2, $3, $4, true, $5);
SELECT public.set_company_access_blocked($1, $2, $3, $4, false);
SELECT public.revoke_company_access($1, $2, $3, $4, $5);
```

| Resultado | Permiso | Efecto |
| --- | --- | --- |
| `REVOKE` de perfil | `profile.revoke` | Inactiva un perfil incluso durante el bloqueo. El vínculo sigue activo al perder el último. |
| `BLOCK` | `company.access.revoke` | Suspende el acceso local y conserva las asignaciones. |
| `UNBLOCK` | `company.access.assign` | Habilita solo perfiles aún vigentes. |
| `REVOKE` del vínculo | `company.access.revoke` y `profile.revoke` | Desactiva el vínculo y los perfiles locales. El retorno requiere una invitación nueva. |

Las operaciones sin cambio devuelven `NOOP`. El historial conserva el motivo y el actor. La ausencia de motivo obligatorio genera `N1001`. La denegación de permisos o delegación genera `N3001`. Un conflicto de identidad o de correo genera `N4002` y la asignación directa sin vínculo activo genera `N4003`.

## Vincular, cambiar y retirar una matriz

En [set_company_parent](07-company-hierarchy.sql) la empresa activa es la filial. Para cada empresa afectada, el mismo usuario debe tener un perfil con `company.hierarchy.manage`. Para vincular o cambiar de matriz, indica como `$4` el UUID de la matriz nueva, como `$5` su perfil y como `$6` el perfil de la matriz anterior.

```sql
-- Vincular una filial sin matriz
SELECT public.set_company_parent($1, $2, $3, $4, $5);
-- Cambiar de matriz
SELECT public.set_company_parent($1, $2, $3, $4, $5, $6);
-- Desvincular. En esta llamada $4 es el perfil de la matriz anterior.
SELECT public.set_company_parent($1, $2, $3, NULL, NULL, $4);
```

Cada cambio deja constancia de la matriz anterior y nueva, el actor, la cuenta de base de datos y la fecha en `company_hierarchy_audit`. El control de ciclos también cubre escrituras directas y cambios de varias filas. La autorreferencia falla con `23514` y los ciclos indirectos con `N4003`.

## Consultar el grupo

```sql
SELECT * FROM public.get_company_hierarchy($1, $2, $3, $4::uuid[]);
```

El perfil activo debe tener `company.hierarchy.read` en la raíz. En `$4` envía los perfiles elegidos por el mismo usuario para las filiales. Solo se muestran las ramas con permiso de lectura en cada nivel. Sin perfiles adicionales se obtiene únicamente la raíz. La respuesta incluye empresa, matriz dentro del árbol visible, razón social y profundidad desde cero. Vincular empresas nunca asigna usuarios, perfiles ni acceso a los clientes de otra empresa.
