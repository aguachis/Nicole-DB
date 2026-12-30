# Autenticación de Nicole en PostgreSQL

La cuenta global mantiene una sola sesión entre todos los dispositivos y ámbitos. `PERSONAL` permite gestionar la cuenta sin empresa ni perfil. `COMPANY` identifica un par autorizado. Si Ana abre otra sesión en el celular, la credencial de la computadora deja de funcionar al confirmar la nueva apertura.

## Responsabilidades del backend

Usa una conexión del grupo [nicole_auth](../security/README.md) para estas llamadas. El servicio verifica la contraseña con su biblioteca de contraseñas, genera las credenciales aleatorias y envía los correos. PostgreSQL valida el estado de la cuenta, la vigencia y finalidad de cada token, el perfil y la sesión. Los parámetros `$1`, `$2` y siguientes corresponden a cada llamada por separado.

- Genera un valor independiente con 32 bytes aleatorios de un generador criptográfico para cada enlace, comprobante de selección, cambio o sesión. Entrega el valor original solo al destinatario correspondiente. Envía a PostgreSQL únicamente su huella SHA-256 binaria de 32 bytes en un parámetro `bytea`. El hash de contraseña utiliza el formato del verificador de contraseñas del backend.
- Evita contraseñas, huellas, tokens, resultados de verificación y datos de conexión en logs o respuestas. La sesión del navegador puede viajar en una cookie `Secure`, `HttpOnly` y `SameSite` con protección contra CSRF. Usa HTTPS y una URL de destino de confianza para los enlaces.
- El backend controla los reintentos por origen y los reenvíos de correo. Para recuperación y reenvío usa una respuesta uniforme sin revelar la existencia de la cuenta. El envío se hace después de confirmar la escritura. Haz que la apertura de un enlace muestre una pantalla de confirmación y que una acción explícita consuma el token.
- Las operaciones son transacciones breves. Confirma sus resultados antes de responder. Evita mantener una transacción abierta mientras el usuario elige empresa o mientras se envía un correo.

Consulta las guías de OWASP sobre [autenticación](https://cheatsheetseries.owasp.org/cheatsheets/Authentication_Cheat_Sheet.html), [recuperación](https://cheatsheetseries.owasp.org/cheatsheets/Forgot_Password_Cheat_Sheet.html) y [sesiones](https://cheatsheetseries.owasp.org/cheatsheets/Session_Management_Cheat_Sheet.html).

## 1. Registrar y verificar

Usa `nicole_registration` para el [registro propio](README.md#1-crear-la-primera-empresa-y-su-administrador) y para [registrar otra empresa](corporate.md#registro-y-sesión) con el `user_id` de una sesión vigente. El registro propio recibe RUC, razón social, correo, hash de contraseña, tipo y número de identificación, nombre y apellido. Devuelve los UUID de la empresa, matriz, punto de emisión, persona, cuenta y perfil. La segunda alta conserva la cuenta, su contraseña y la sesión actual. También se admite desde `PERSONAL` sin perfiles. Ambas altas esperan el [desbloqueo de la empresa](platform.md) antes de ofrecer el perfil en el selector.

En la ruta pública propuesta, responder `202 REQUEST_ACCEPTED` de forma uniforme ante altas y coincidencias. El backend debe resolver los conflictos de correo, RUC e identidad por un canal privado. Confirmar el correo acredita el buzón. La comprobación de representación y las invitaciones siguen pendientes de integración.

Tras `register_company` o `create_user`, solicita el enlace con el correo de la cuenta y la huella de un token nuevo. La empresa y sus asignaciones ya existen. Confirmar el correo por sí solo deja la empresa nueva bloqueada.

```sql
SELECT public.request_email_verification($1, $2);
SELECT public.verify_email($1);
```

La primera llamada devuelve al servicio el correo normalizado al que enviar el enlace, o `NULL` si no procede. La segunda recibe únicamente la huella del token presentado y devuelve un booleano. La confirmación habilita el inicio de sesión. Cambiar el correo borra su verificación y anula enlaces y sesiones anteriores.

## 2. Comprobar la contraseña

```sql
SELECT * FROM public.get_login_credentials($1);
SELECT public.finish_login($1, $2, $3, $4);
```

1. Busca por correo. Guarda temporalmente `user_id`, `credential_version` y `password_hash` dentro del servicio. Una cuenta desconocida devuelve cero filas. Una cuenta inactiva o bloqueada devuelve una huella nula.
2. Compara la contraseña en el backend. Cuando falte la huella, usa una comprobación ficticia de coste equivalente y considera el resultado fallido.
3. Llama exactamente una vez a `finish_login` con el UUID, la versión recibida, el resultado del verificador y la huella de un comprobante nuevo si acertó. Para un correo desconocido usa `finish_login(NULL, NULL, false, NULL)`. El navegador nunca determina el resultado del verificador, el usuario ni la versión.
4. Confirma la transacción incluso si la respuesta es `DENIED`. Un `ROLLBACK` eliminaría el intento y su auditoría.

| Resultado interno | Acción |
| --- | --- |
| `DENIED` | Rechazar con mensaje genérico. Cinco fallos consecutivos bloquean la cuenta 15 minutos. Reintentar durante el bloqueo conserva el vencimiento. Un acierto o el vencimiento inicia otra serie. |
| `VERIFY_EMAIL` | Pedir la confirmación del correo y ofrecer el reenvío. |
| `PASSWORD_CHANGE` | Exigir el cambio de contraseña. El comprobante solo sirve para ese cambio. |
| `SELECT_PROFILE` | Consultar los pares del UUID autenticado. El comprobante de cinco minutos acredita la apertura inicial incluso con cero pares. |

Si se modifica la contraseña, el correo o el estado de la cuenta durante la comparación, la versión anterior deja de ser válida. La verificación correcta de la contraseña por sí sola conserva la sesión que esté abierta.

## 3. Elegir empresa y perfil

```sql
SELECT * FROM public.list_session_profiles($1);
SELECT * FROM public.open_session($1, $2, $3, $4);
```

`list_session_profiles` recibe el `user_id` autenticado. Cada fila contiene `company_id`, `business_name`, `profile_id` y `profile_name`. Cuenta las filas, incluso si dos perfiles pertenecen a la misma empresa. El backend aplica estas reglas después de `SELECT_PROFILE`.

| Pares | Acción del backend |
| --- | --- |
| Cero | Enviar `NULL` en `$2` y `$3`. La cuenta debe seguir habilitada y sin pares. |
| Uno | Abrir automáticamente con ambos UUID de esa fila en `$2` y `$3`. |
| Varios | Mostrar el selector y guardar el comprobante en una cookie temporal separada. Abrir con los UUID elegidos sin repetir la contraseña. La espera conserva la sesión anterior. |

En todos los casos `$1` es la huella del comprobante y `$4` la de la credencial nueva. El usuario se obtiene del comprobante. Un par incompleto, una asignación retirada o un comprobante inválido devuelven cero filas. Si cambió la lista, volver a consultarla con la autenticación reciente. Un resultado del inicio por sí solo nunca permite entregar una credencial.

La apertura comprueba de nuevo la autorización y devuelve `user_id uuid`, `session_scope text`, `company_id uuid`, `profile_id uuid` y `expires_at timestamptz`. Los dos UUID del par son nulos en `PERSONAL`. Solo una apertura exitosa consume la selección, cancela las demás selecciones y cambios de contraseña pendientes, cierra la sesión anterior y registra `LOGIN_SUCCESS`. Si falla la escritura, la operación completa se revierte. Entrega la credencial de sesión después de `COMMIT`.

## 4. Comprobar cada solicitud y cerrar sesión

```sql
SELECT * FROM public.validate_session($1);
SELECT * FROM public.get_session_context($1);
SELECT public.logout_session($1);
```

Cada llamada recibe la huella de la sesión. Usa `validate_session` para una solicitud protegida. Devuelve los campos de apertura y `must_update boolean`. Para `GET /api/auth/me` usa directamente `get_session_context`, que valida y actualiza la actividad una sola vez. Evita consultas periódicas que mantengan activa una sesión sin intervención del titular.

El contexto añade `display_name text` con los nombres de la cuenta, `business_name text`, `profile_name text`, `requires_setup boolean`, `permissions text[]` y `platform_permissions text[]`. Los permisos de plataforma solo se muestran en `PERSONAL` con datos personales confirmados. En `PERSONAL` los nombres empresariales y `requires_setup` son nulos y los permisos están vacíos. En `COMPANY` se devuelven códigos activos ordenados sin duplicados del perfil elegido. Una lista vacía conserva el perfil y permite mostrar una pantalla informativa. `requires_setup` refleja si `company.setup_completed_at` está vacío. Con `must_update` los permisos están vacíos. Después, una empresa pendiente solo puede ofrecer `company.setup` al perfil autorizado. Al [finalizar la configuración](company-setup.md) desaparece ese permiso y se habilitan los demás códigos efectivos.

Para `nicole_api` usa exclusivamente los UUID validados de `COMPANY`. PostgreSQL vuelve a comprobar la sesión empresarial, el par actual y cada permiso. El backend debe comparar el contexto esperado de la pantalla antes de escribir. Cero filas de validación impide ejecutar la operación. Antes de descartar la autenticación, comprueba si corresponde el retorno por retiro de perfil descrito abajo.

`logout_session` devuelve `true` una sola vez y registra `LOGOUT`. También funciona durante un bloqueo temporal. Responde `204` y elimina la cookie incluso si el cierre ya se había realizado. Un rechazo de contraseña, permiso o selección conserva una sesión anterior que siga vigente.

## 5. Confirmar datos de la cuenta

El registro propio inicia `must_update` en `false`. Una cuenta creada por otro operador comienza en `true`. La vinculación de una cuenta existente conserva su estado. Con el pendiente solo se permiten consulta y confirmación de datos propios, gestión de contraseña y cierre. Tiene prioridad sobre la configuración empresarial.

```sql
SELECT public.confirm_account_data($1);
SELECT public.confirm_account_data($1, $2, $3, $4);
```

La primera variante confirma los nombres actuales. En la segunda, después de la huella, envía nombre, apellido y segundo nombre opcional. Al editar, omitir el segundo nombre lo deja nulo. La confirmación devuelve `true` al liberar el pendiente y `false` si falta la sesión o el pendiente. Los cambios se limitan a `app_user` y conservan teléfono, correo, contraseña, documentos y fichas locales.

## 6. Cambiar de contexto

```sql
SELECT public.switch_session($1, $2);
SELECT * FROM public.get_session_credentials($1);
SELECT public.switch_session($1, $2, $3, $4, $5, $6, $7);
```

Para volver a `PERSONAL`, envía solo la huella de origen y una huella de sesión nueva. Cuando se retira el perfil activo, la credencial anterior deja de validar incluso si se reasigna el perfil. Si la validación queda sin filas, el backend puede intentar este canje una vez. Solo confirma el retorno automático ante `PROFILE_WITHDRAWN`. Una sesión cerrada, revocada o vencida queda excluida.

Para entrar al ERP desde `PERSONAL` o cambiar de empresa o perfil, muestra las opciones de la misma cuenta. `get_session_credentials` devuelve internamente `user_id`, `credential_version` y `password_hash` de una sesión vigente sin prolongar su actividad. Compara la contraseña fuera de la transacción. Con cero filas rechaza el cambio.

Envía a `switch_session` las huellas de origen y destino, empresa y perfil de destino, versión comprobada, resultado booleano y huella de selección nueva. En un fallo de contraseña el último argumento puede ser nulo. La función bloquea la cuenta y vuelve a comprobar el origen tras las esperas. Invoca `finish_login` internamente una vez para la comprobación de contraseña. El backend evita repetir esa llamada. El comprobante interno nunca se entrega al navegador.

| Resultado | Acción |
| --- | --- |
| `PERSONAL`, `COMPANY` o `PROFILE_WITHDRAWN` | Confirmar la rotación y el evento `CONTEXT_CHANGED`. Reemplazar la cookie y cargar el contexto nuevo. `PROFILE_WITHDRAWN` abre `PERSONAL` y requiere avisar al titular. |
| `DENIED` | Confirmar el intento y la auditoría. Responder `401 AUTH_LOGIN_INVALID_CREDENTIALS`. Rige el mismo límite de cinco intentos. |
| `CONTEXT_UNAVAILABLE` | Revertir el cambio y responder `409 CONTEXT_UNAVAILABLE`. Conservar la sesión anterior válida. |
| `SESSION_INVALID` | Revertir. Ante pérdida del perfil activo intentar el canje personal. Si falla, responder `401 SESSION_INVALID` y descartar la credencial inválida. |

Una transición conserva `expires_at` del inicio original. Descarta los datos del contexto anterior, bloquea las pestañas desactualizadas y pide actualización manual antes de continuar.

## 7. Cambiar o recuperar la contraseña

**Cambio obligatorio.** Si `requires_new_password` está activo, el inicio normal emite `PASSWORD_CHANGE` tras verificar el correo. Usa directamente `change_password` con ese comprobante y el nuevo hash.

**Cambio voluntario.** Obtén `get_session_credentials` de la sesión vigente y compara la contraseña actual en el servidor. Usa el quinto argumento de `finish_login`. Confirma un `DENIED` para conservar el intento. Solo ante `PASSWORD_CHANGE`, revalida la sesión en la misma transacción y exige el mismo usuario antes de consumir el comprobante nuevo. Si se cerró durante la comparación, revierte la emisión.

```sql
SELECT public.finish_login($1, $2, $3, $4, p_for_password_change => true);
SELECT public.change_password($1, $2);
```

**Recuperación.** Solicita el enlace con el correo y una huella nueva. Responde `202 REQUEST_ACCEPTED` también cuando el resultado sea nulo. Si se devuelve una dirección, confirma la emisión y su auditoría antes de enviar el mensaje. Un `false` al verificar o recuperar indica un enlace rechazado. Un `false` al cambiar la contraseña exige rechazar el cambio. En ambos casos evita exponer la causa interna.

```sql
SELECT public.request_password_reset($1, $2);
SELECT public.reset_password($1, $2);
```

Tanto `change_password` como `reset_password` reciben la huella del comprobante correspondiente y el nuevo hash que calculó el backend. Un resultado `true` consume el comprobante, cambia la contraseña, reinicia los intentos, cancela los demás tokens y cierra la sesión. El usuario vuelve a autenticarse. Recuperar la contraseña permite salir del bloqueo temporal. Se mantienen el requisito de verificar el correo y el bloqueo administrativo.

## Plazos configurados

| Finalidad | Vigencia |
| --- | --- |
| Verificación de correo | 24 horas |
| Recuperación de contraseña | 15 minutos |
| Selección de perfil o cambio de contraseña | 5 minutos |
| Sesión | 8 horas como máximo y 30 minutos de inactividad |

Los [tokens de cuenta](09-account-tokens.sql) son de un solo uso. Reenviar un enlace invalida el anterior de la misma finalidad. Las [funciones de acceso](10-login.sql) y [sesiones](11-sessions.sql) usan [bloqueos de fila de PostgreSQL](https://www.postgresql.org/docs/18/explicit-locking.html#LOCKING-ROWS) para coordinar operaciones simultáneas. El índice único de [user_session](../tables/18-create-table-user-session.sql) impide mantener dos sesiones sin revocar. La [prueba de autenticación](../tests/authentication.sql) cubre las transiciones y los rechazos con datos ficticios.
