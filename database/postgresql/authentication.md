# Autenticación de Nicole en PostgreSQL

La cuenta es global. El usuario debe confirmar su correo y elegir una empresa y un perfil autorizados. Solo se permite una sesión por cuenta en todo el ERP. Si Ana entra desde el celular en otra empresa, la sesión de su computadora deja de funcionar cuando se confirma la apertura nueva.

## Responsabilidades del backend

Usa una conexión del grupo [nicole_auth](../security/README.md) para estas llamadas. El servicio verifica la contraseña con su biblioteca de contraseñas, genera las credenciales aleatorias y envía los correos. PostgreSQL valida el estado de la cuenta, la vigencia y finalidad de cada token, el perfil y la sesión. Los parámetros `$1`, `$2` y siguientes corresponden a cada llamada por separado.

- Genera un valor independiente con 32 bytes aleatorios de un generador criptográfico para cada enlace, comprobante de selección, cambio o sesión. Entrega el valor original solo al destinatario correspondiente. Envía a PostgreSQL únicamente su huella SHA-256 binaria de 32 bytes en un parámetro `bytea`. El hash de contraseña utiliza el formato del verificador de contraseñas del backend.
- Evita contraseñas, huellas, tokens, resultados de verificación y datos de conexión en logs o respuestas. La sesión del navegador puede viajar en una cookie `Secure`, `HttpOnly` y `SameSite` con protección contra CSRF. Usa HTTPS y una URL de destino de confianza para los enlaces.
- El backend controla los reintentos por origen y los reenvíos de correo. Para recuperación y reenvío usa una respuesta uniforme sin revelar la existencia de la cuenta. El envío se hace después de confirmar la escritura. Haz que la apertura de un enlace muestre una pantalla de confirmación y que una acción explícita consuma el token.
- Las operaciones son transacciones breves. Confirma sus resultados antes de responder. Evita mantener una transacción abierta mientras el usuario elige empresa o mientras se envía un correo.

Consulta las guías de OWASP sobre [autenticación](https://cheatsheetseries.owasp.org/cheatsheets/Authentication_Cheat_Sheet.html), [recuperación](https://cheatsheetseries.owasp.org/cheatsheets/Forgot_Password_Cheat_Sheet.html) y [sesiones](https://cheatsheetseries.owasp.org/cheatsheets/Session_Management_Cheat_Sheet.html).

## 1. Confirmar el correo

Tras `register_company` o `create_user`, solicita el enlace con el correo de la cuenta y la huella de un token nuevo. La empresa y sus asignaciones ya existen. Los permisos de trabajo permanecen deshabilitados hasta la confirmación.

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
| `NO_ACCESS` | Informar al usuario autenticado que carece de perfiles disponibles. |
| `PASSWORD_CHANGE` | Exigir el cambio de contraseña. El comprobante solo sirve para ese cambio. |
| `SELECT_PROFILE` | Consultar los perfiles del UUID autenticado. El comprobante solo sirve para abrir una sesión. |

Si se modifica la contraseña, el correo o el estado de la cuenta durante la comparación, la versión anterior deja de ser válida. La verificación correcta de la contraseña por sí sola conserva la sesión que esté abierta.

## 3. Elegir empresa y perfil

```sql
SELECT * FROM public.list_session_profiles($1);
SELECT * FROM public.open_session($1, $2, $3, $4);
```

Lista las opciones con el UUID que acaba de autenticar el servicio. Si solo hay una, puede seleccionarse automáticamente. Para abrir la sesión entrega la huella del comprobante de selección, el UUID de la empresa, el UUID del perfil y la huella de una sesión nueva. El usuario se obtiene del comprobante.

La apertura comprueba de nuevo la autorización y devuelve `user_id`, `company_id`, `profile_id` y `expires_at`. Cero filas indica rechazo. Solo una apertura exitosa consume la selección, cancela las demás selecciones y cambios de contraseña pendientes de ese inicio, cierra la sesión anterior y registra `LOGIN_SUCCESS`. Si falla la escritura, la operación completa se revierte. Entrega la credencial de sesión después del commit.

## 4. Comprobar cada solicitud y cerrar sesión

```sql
SELECT * FROM public.validate_session($1);
SELECT public.logout_session($1);
```

Ambas llamadas reciben la huella de la sesión. La validación devuelve el contexto, el vencimiento máximo y `must_update`, y actualiza la hora de actividad. Cero filas exige rechazar la operación. Obtén exclusivamente de este resultado los tres UUID para las funciones de `nicole_api`. Estas funciones siguen confiando en el backend para identificar la sesión y comprueban los permisos de negocio del perfil.

El cierre devuelve `true` una sola vez. También funciona durante un bloqueo temporal. El navegador debe eliminar su cookie al cerrar la sesión o recibir un rechazo.

## 5. Cambiar o recuperar la contraseña

Para un cambio voluntario vuelve a comprobar la contraseña actual en el servidor y usa el quinto argumento de `finish_login`. Si `requires_new_password` está activo, el inicio normal ya exige este paso.

```sql
SELECT public.finish_login($1, $2, $3, $4, p_for_password_change => true);
SELECT public.change_password($1, $2);
```

Para una contraseña olvidada, solicita el enlace con el correo y una huella nueva. Envía el mensaje solo a la dirección devuelta por la primera llamada si está presente.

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
