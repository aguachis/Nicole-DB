# Fase 6 · Contratos entre PostgreSQL, backend y frontend

## Context

La [propuesta](proposal.md) parte de la instalación nueva de PostgreSQL 18. La referencia son los [once archivos de funciones](../../../database/postgresql/), el [orden de instalación](../../../database/README-bootstrap.md) y los [permisos de los servicios](../../../database/security/01-service-grants.sql). Los contratos históricos con `dbo`, `username`, empresa única y varios conjuntos de resultados pertenecen a otra instalación.

**Decisiones confirmadas**

1. Si existe una sola combinación autorizada de empresa y perfil, el backend abre la sesión automáticamente. Cuando hay varias, el usuario elige.
2. Al abrir o restaurar la sesión, `GET /api/auth/me` devuelve los identificadores de contexto, los nombres del usuario, la empresa y el perfil, el vencimiento, `mustUpdate` y los códigos de permisos efectivos del perfil activo.
3. Cambiar de empresa o perfil requiere volver a comprobar la contraseña. Si la selección falla, se conserva la sesión anterior mientras siga siendo válida.

Las rutas adicionales, los nombres de campos, el transporte de las credenciales y el mapeo HTTP de este diseño son **propuestas para revisión**. El inventario SQL describe las firmas actuales de los scripts. Los escenarios de aceptación están en la [especificación](specs/integracion-postgresql/spec.md).

## Goals / Non-Goals

El contrato permite construir el inicio de sesión y reconocer qué operaciones del ERP tienen soporte en la base. Separa los datos de los formularios, las decisiones exclusivas del servidor y los resultados que necesita cada pantalla.

Quedan fuera de este cambio el código de las aplicaciones, la ejecución del bootstrap, las migraciones y la implementación de nuevas funciones. Se mantiene el modelo de [cuenta global y perfiles por empresa](../../../database/docs/db/entities/security.md). No se proponen tablas, índices ni triggers nuevos.

## Decisions

### 1. Identidad y transporte

| Capa | Responsabilidad |
| --- | --- |
| Frontend | Recoger los datos del formulario, presentar las combinaciones autorizadas y usar los códigos de respuesta para decidir la siguiente pantalla. Los permisos de `/me` permiten mostrar u ocultar acciones. |
| Backend | Comprobar contraseñas, generar credenciales, emitir cookies, enviar correos y separar las conexiones de registro, autenticación y negocio. Obtener el actor de la sesión validada para cada solicitud protegida. |
| PostgreSQL | Comprobar vigencia, pertenencia y permisos, serializar operaciones concurrentes y registrar sus efectos en la misma transacción. |

Según la [guía de autenticación](../../../database/postgresql/authentication.md), el backend genera 32 bytes aleatorios independientes para cada enlace, comprobante y sesión. Solo entrega a PostgreSQL la huella SHA-256 binaria de 32 bytes como `bytea`. El hash de contraseña es un dato diferente que calcula y comprueba la biblioteca del backend.

Para la aplicación web se proponen cookies opacas distintas para la sesión y los comprobantes temporales, con HTTPS, `Secure`, `HttpOnly`, `SameSite` explícito y protección CSRF. Los enlaces de correo requieren confirmación explícita. La apertura del enlace por un lector de correo no consume el token. Excluir contraseñas, huellas, credenciales, comprobantes, versiones y resultados del verificador de las respuestas JSON y registros. Ver las recomendaciones de [OWASP sobre sesiones](https://cheatsheetseries.owasp.org/cheatsheets/Session_Management_Cheat_Sheet.html).

Las funciones se invocan con `SELECT` parametrizado. El backend confirma las escrituras antes de responder o entregar una credencial. Evita mantener abierta una transacción mientras el usuario decide, el servidor verifica una contraseña o se envía un correo. Cada grupo usa una conexión propia, sin acceso directo a tablas, vistas privadas o secuencias.

### 2. Contrato de acceso propuesto

Los campos se expresan en `camelCase` en HTTP y en `snake_case` en PostgreSQL. UUID, RUC, documentos y códigos territoriales viajan como cadenas. Las fechas se entregan en ISO 8601 con zona. Para evitar pérdida de precisión en JavaScript, se proponen cadenas decimales para identificadores `bigint` e importes. El backend convierte y valida estos valores antes de construir los parámetros SQL, incluidos los números de `jsonb` en `update_client`.

En las tablas, `200 AUTHENTICATED` significa HTTP 200 con `{"status":"AUTHENTICATED"}`. Los rechazos usan `error.code` y la estructura de la sección 5. Los códigos de respuesta HTTP y los estados de PostgreSQL pertenecen a contratos distintos.

| Operación HTTP | Entrada del frontend | Respuesta y acción |
| --- | --- | --- |
| `POST /api/auth/register` | `email`, `password`, `companyIdentification`, `businessName`, `typeCode`, `identification`, `firstName` y `lastName`. Opcionales `middleName`, `personPhone`, `establishmentCode` y `emissionPointCode`. | Tras el alta, solicitar verificación por correo. Se propone `202 REQUEST_ACCEPTED` sin sesión. Queda por acordar la respuesta pública ante duplicados. |
| `POST /api/auth/email/request` | `email` | `202 REQUEST_ACCEPTED` uniforme, incluso si no corresponde enviar correo. |
| `POST /api/auth/email/verify` | `token` del enlace | `200 EMAIL_VERIFIED`. Pedir inicio de sesión. Si la confirmación falla, `400 LINK_INVALID`. |
| `POST /api/auth/login` | `email`, `password` | Resultado según la tabla de inicio. |
| `POST /api/auth/session/profile` | `companyId`, `profileId` y comprobante de selección en cookie | `200 AUTHENTICATED` y cookie de sesión tras confirmar la apertura. Cero filas produce `401 SELECTION_REJECTED`. |
| `GET /api/auth/me` | Cookie de sesión. Sin UUID en la solicitud. | `200` con el contexto descrito abajo o `401 SESSION_INVALID`. |
| `GET /api/auth/session/profiles` | Cookie de sesión vigente | `200` con `options` de la misma cuenta para cambiar de contexto. |
| `POST /api/auth/session/switch` | `companyId`, `profileId`, `password` y cookie de sesión vigente | `200 AUTHENTICATED` con nueva cookie. Ante rechazo conservar la anterior si sigue vigente. |
| `POST /api/auth/logout` | Cookie de sesión, si existe | `204` sin cuerpo. Eliminar la cookie también si la sesión ya estaba cerrada. |
| `POST /api/auth/password/request` | `email` | `202 REQUEST_ACCEPTED` uniforme. El destinatario queda dentro del servicio. |
| `POST /api/auth/password/reset` | `token` del enlace y `newPassword` | `200 PASSWORD_CHANGED` o `400 LINK_INVALID`. |
| `POST /api/auth/password/change` | `newPassword` y comprobante de cambio obligatorio. En cambio voluntario, sesión y `currentPassword` además de `newPassword`. | `200 PASSWORD_CHANGED`, `401 AUTH_LOGIN_INVALID_CREDENTIALS` o `400 PASSWORD_CHANGE_REJECTED`. Tras el éxito, descartar la sesión e iniciar de nuevo. |

**Inicio de sesión.** El backend llama a `get_login_credentials` y comprueba la contraseña. Si falta el hash realiza una comparación ficticia de coste equivalente. Llama una vez a `finish_login` por intento, con `NULL, NULL, false, NULL` para una cuenta desconocida. Confirma también `DENIED` para conservar el contador y la auditoría. El quinto fallo consecutivo bloquea la cuenta durante 15 minutos. Los intentos durante el bloqueo mantienen el plazo original.

| Resultado de `finish_login` | HTTP y cuerpo propuestos | Acción |
| --- | --- | --- |
| `DENIED` | `401` con `error.code = AUTH_LOGIN_INVALID_CREDENTIALS` | Mostrar un mensaje común para correo desconocido, contraseña incorrecta, bloqueo o cuenta inactiva. |
| `VERIFY_EMAIL` | `200` con `status = VERIFY_EMAIL` | Ofrecer reenvío. Sin sesión ni selector. |
| `PASSWORD_CHANGE` | `200` con `status = PASSWORD_CHANGE` | Pedir la nueva contraseña. El comprobante dura 5 minutos y sirve solo para cambiarla. |
| `NO_ACCESS` | `403` con `error.code = NO_ACCESS` | Informar que no hay accesos disponibles. |
| `SELECT_PROFILE` | `200` con `status = SELECT_PROFILE` y `options` si hay varias combinaciones, o `status = AUTHENTICATED` si se abrió la única opción | Listar con el UUID comprobado. Si las opciones desaparecieron devolver `403 NO_ACCESS`. La selección vence en 5 minutos. |

Cada elemento de `options` contiene `companyId`, `businessName`, `profileId` y `profileName`. Contar pares, incluso cuando dos perfiles pertenezcan a la misma empresa. En ambos caminos, `open_session` comprueba el par una vez más. Solo su éxito confirmado permite responder `AUTHENTICATED`. El frontend pide entonces `/me`. La apertura sustituye la sesión anterior en cualquier empresa o dispositivo y cancela los demás comprobantes de selección y cambio pendientes.

**Ejemplo con dos perfiles de la misma empresa**

```json
{
  "status": "SELECT_PROFILE",
  "options": [
    {
      "companyId": "018f1085-b100-7000-8000-000000000002",
      "businessName": "Empresa Andina",
      "profileId": "018f1085-b100-7000-8000-000000000004",
      "profileName": "Cartera"
    },
    {
      "companyId": "018f1085-b100-7000-8000-000000000002",
      "businessName": "Empresa Andina",
      "profileId": "018f1085-b100-7000-8000-000000000003",
      "profileName": "Ventas"
    }
  ]
}
```

Si elige Ventas, el frontend envía este cuerpo a `POST /api/auth/session/profile`. El comprobante viaja por separado en la cookie temporal.

```json
{
  "companyId": "018f1085-b100-7000-8000-000000000002",
  "profileId": "018f1085-b100-7000-8000-000000000003"
}
```

**Correo y recuperación.** Tras confirmar el registro o `create_user` en su conexión, el backend solicita el enlace con `nicole_auth`. Envía el mensaje después de confirmar la emisión y solo a la dirección que retorna la función. Un fallo de envío deja disponible el reenvío y no requiere repetir el alta. El enlace más reciente de cada finalidad sustituye al anterior. La verificación dura 24 horas y la recuperación 15 minutos. Ambas solicitudes conservan el mismo estado y cuerpo cuando la cuenta no existe, con tiempos comparables y límites de reintentos según [OWASP](https://cheatsheetseries.owasp.org/cheatsheets/Forgot_Password_Cheat_Sheet.html).

### 3. Contexto de sesión y cambio de empresa

**Ejemplo de respuesta de `GET /api/auth/me`**

```json
{
  "user": { "id": "018f1085-b100-7000-8000-000000000001", "displayName": "Ana Paz" },
  "company": { "id": "018f1085-b100-7000-8000-000000000002", "businessName": "Empresa Andina" },
  "profile": { "id": "018f1085-b100-7000-8000-000000000003", "name": "Ventas" },
  "permissions": ["client.create", "client.read"],
  "expiresAt": "2026-12-28T21:00:00.000Z",
  "mustUpdate": false
}
```

**Dos funciones propuestas para `nicole_auth`, aún sin implementar**

| Función propuesta | Resultado interno | Motivo |
| --- | --- | --- |
| `get_session_context(p_session_hash bytea)` | Cero o una fila con `user_id uuid`, `display_name text`, `company_id uuid`, `business_name text`, `profile_id uuid`, `profile_name text`, `expires_at timestamptz`, `must_update boolean` y `permissions text[]`. | `validate_session` ya actualiza la actividad. Reutilizarla una sola vez dentro de esta consulta permite reservar la validación ligera para las demás solicitudes. |
| `get_session_credentials(p_session_hash bytea)` | Cero o una fila con `user_id uuid`, `credential_version uuid` y `password_hash text`, exclusivamente para el verificador. | `get_login_credentials` requiere correo. Resolver la cuenta de la sesión vigente permite pedir solo la contraseña al cambiar de contexto o realizar un cambio voluntario de clave. |

Para `/me` se propone usar `person.legal_name`, `company.business_name` y `profile.name`. Obtener los códigos activos de `profile_permission` y `permission` para el perfil de la empresa validada. Ordenarlos sin duplicados. Un perfil vigente sin permisos devuelve `[]`. Comprobar cada código por separado exigiría conocer de antemano el catálogo y multiplicaría las llamadas. Los permisos que recibe el navegador solo orientan la interfaz. Las funciones de negocio vuelven a autorizar al actor.

Mantener ambas funciones con los mismos límites de [seguridad de los servicios](../../../database/security/README.md), `SECURITY DEFINER`, referencias calificadas, `search_path = pg_catalog, pg_temp` y retiro de ejecución pública dentro del lote de instalación. La credencial de sesión nunca aparece en la salida. El rol de API tampoco recibe acceso a las credenciales.

**Cambio de contexto con contraseña**

1. Validar la sesión y obtener las opciones de `list_session_profiles` para ese usuario. El destino se describe mediante el par de UUID elegido. Mostrar nombres de empresa y perfil antes de solicitar la contraseña.
2. Al confirmar, obtener las credenciales de la sesión vigente y comparar la contraseña en el backend. Si la sesión ya no es válida, responder `401 SESSION_INVALID`.
3. En una transacción corta de `nicole_auth`, invocar `finish_login` una sola vez con la versión comprobada. Confirmar `DENIED` para conservar el intento y responder `401 AUTH_LOGIN_INVALID_CREDENTIALS`. Solo `SELECT_PROFILE` permite continuar. Volver a validar la sesión de origen en la misma transacción y exigir el mismo usuario. Si la sesión ya no es válida, revertir la emisión del comprobante y responder `401 SESSION_INVALID`. Así, un cierre ocurrido durante la comparación impide el cambio.
4. Usar internamente el comprobante recién emitido en `open_session`. Ante cero filas por selección fallida, revertir esa transacción de cambio para descartar el comprobante y responder `409 CONTEXT_UNAVAILABLE`. Ante una excepción, revertir y clasificar el error. Mantener la cookie anterior si la sesión sigue vigente.
5. Confirmar el éxito, reemplazar la cookie, descartar la información del contexto anterior y cargar `/me`. Renovar la credencial impide seguir usando la anterior después del cambio de perfil. La [guía sobre sesiones de OWASP](https://cheatsheetseries.owasp.org/cheatsheets/Session_Management_Cheat_Sheet.html#renew-the-session-id-after-any-privilege-level-change) recomienda esta renovación.

Para un cambio voluntario de contraseña, comprobar la clave actual para la misma cuenta y usar `finish_login` con `p_for_password_change = true`. El resultado habilitante es `PASSWORD_CHANGE`. Una selección de perfil nunca habilita un cambio de clave.

### 4. Inventario SQL vigente

El [script de permisos](../../../database/security/01-service-grants.sql) y la [prueba de roles](../../../database/tests/security/roles.sql) enumeran las mismas 28 funciones ejecutables. La función adicional `public.record_unknown_login_failure` queda reservada al flujo interno de `finish_login`.

En las tablas siguientes se omite el prefijo `p_` de los parámetros. Salvo que se indique otro tipo, los identificadores de entidades son `uuid`, las huellas de tokens y sesiones son `bytea`, los indicadores son `boolean` y los demás campos de entrada son `text`. El signo `?` indica un argumento opcional. El contexto del actor comprende `user_id`, `company_id` y `profile_id` en ese orden, siempre tomados de la sesión validada. Los identificadores de destino son parámetros independientes.

#### Registro · 2 funciones de `nicole_registration`

[Registro de cuentas y empresas](../../../database/postgresql/04-registration.sql). Ambas altas crean empresa, sucursal, punto de emisión, perfil inicial, permisos y asignación de manera atómica. Devuelven una fila con `company_id`, `company_branch_id`, `company_emission_point_id`, `person_id`, `user_id` y `profile_id`.

| Función | Entradas | Condiciones |
| --- | --- | --- |
| `register_company` | `company_identification, business_name, email, password_hash, type_code, identification, first_name, last_name, middle_name?, person_phone?, establishment_code?, emission_point_code?` | Persona natural nueva o existente y cuenta nueva. Correo normalizado y pendiente de verificación. El backend calcula el hash. |
| `register_company_for_user` | `user_id, company_identification, business_name, establishment_code?, emission_point_code?` | El servicio identifica al titular desde la sesión. Reutiliza cuenta verificada y persona. La empresa se crea independiente. |

RUC de 13 dígitos tras quitar espacios, puntos y guiones. Códigos de establecimiento y emisión con valor predeterminado `001`. El perfil inicial `ADMIN` recibe los códigos activos de una lista explícita de 18. Los cuatro permisos corporativos requieren asignación expresa. No se concede acceso por el nombre del perfil.

#### Autenticación · 11 funciones de `nicole_auth`

Fuentes de las firmas y efectos en [autorización](../../../database/postgresql/01-authorization.sql), [tokens](../../../database/postgresql/09-account-tokens.sql), [inicio](../../../database/postgresql/10-login.sql) y [sesiones](../../../database/postgresql/11-sessions.sql).

| Función | Entradas | Retorno SQL e interpretación |
| --- | --- | --- |
| `get_login_credentials` | `email` | Cero o una fila con `user_id, credential_version, password_hash`. Hash nulo si la cuenta está bloqueada o inactiva. |
| `finish_login` | `user_id, credential_version uuid, password_valid, token_hash, for_password_change?` | Uno de los cinco estados de inicio. El último parámetro vale `false` por defecto. Afecta cuenta, tokens y auditoría. |
| `list_session_profiles` | `user_id` | Una fila por par elegible con `company_id, business_name, profile_id, profile_name`. El servidor aporta el usuario autenticado. |
| `open_session` | `selection_hash, company_id, profile_id, session_hash` | Cero o una fila con `user_id, company_id, profile_id, expires_at`. Exige una huella de sesión nueva. |
| `validate_session` | `session_hash` | Cero o una fila con `user_id, company_id, profile_id, expires_at, must_update`. Actualiza `last_seen_at`. |
| `logout_session` | `session_hash` | `true` si la revoca y `false` si ya no hay sesión que cerrar. Funciona durante el bloqueo temporal. |
| `request_email_verification` | `email, token_hash` | Correo normalizado o `NULL`. Solo para cuentas habilitadas pendientes de confirmación. |
| `verify_email` | `token_hash` | Booleano. Al confirmar consume el token y registra la verificación en `app_user`. |
| `request_password_reset` | `email, token_hash` | Correo normalizado o `NULL`. Genera un comprobante de recuperación y su auditoría si procede. |
| `reset_password` | `token_hash, new_password_hash` | Booleano. Admite salir del bloqueo temporal. Conserva la exigencia de verificar correo y respeta el bloqueo administrativo. |
| `change_password` | `token_hash, new_password_hash` | Booleano. Exige un comprobante de cambio vigente y cuenta habilitada. |

Ambas sustituciones exitosas de contraseña reinician intentos, invalidan otros tokens y cierran la sesión. Los triggers de [credenciales](../../../database/postgresql/09-account-tokens.sql) y [auditoría](../../../database/postgresql/08-audit.sql) participan en la misma transacción. Un `false` de cambio o recuperación indica rechazo y no identifica por sí solo la causa exacta.

#### Operaciones del ERP · 15 funciones de `nicole_api`

[Documentos](../../../database/postgresql/02-identification.sql), [personas](../../../database/postgresql/03-person.sql), [cuentas](../../../database/postgresql/04-registration.sql) y [clientes](../../../database/postgresql/05-client.sql).

| Función | Entradas | Permiso y resultado |
| --- | --- | --- |
| `has_effective_permission` | Contexto y `code` | Booleano para ese perfil, empresa y código. Consulta del backend. |
| `validate_identification` | `type_code, identification, person_type?` | Sin contexto en la firma. Devuelve `identification_type_id` y `normalized_identification`. Comprueba catálogo y formato. |
| `resolve_person` | Contexto y `type_code, identification` | `client.create`. Cero filas permite alta manual. Una fila contiene `person_id, person_type, legal_name, trade_name, person_identification_id, identification_type_code, identification, is_billing_allowed`. |
| `add_person_identification` | Contexto y `person_id, known_type_code, known_identification, new_type_code, new_identification, ownership_confirmed` | `client.create`. Devuelve el `bigint` del documento, también si ya pertenece a la persona. El servidor verifica titularidad. |
| `create_user` | Contexto y `target_profile_id, email, password_hash, type_code, identification, first_name?, last_name?, middle_name?, person_phone?` | `user.create` y `profile.assign`. Crea cuenta y asignación. Devuelve `user_id, person_id`. Exige nombre y apellido para una persona nueva. |
| `create_client` | Contexto y `billing_address, phone, email` más una modalidad de identidad y los opcionales indicados debajo | `client.create`. Devuelve `client_id, person_id, default_billing_identification_id`. Un alta duplicada también se rechaza si el cliente está inactivo. |
| `update_client` | Contexto y `client_id, changes jsonb` | `client.update`. Devuelve `UPDATE` o `NOOP`. |
| `deactivate_client` | Contexto y `client_id` | `client.deactivate`. Devuelve `DEACTIVATE` o `NOOP`. |
| `reactivate_client` | Contexto y `client_id` | `client.reactivate`. Revalida el documento facturable. Devuelve `REACTIVATE` o `NOOP`. |

En `create_client`, usar argumentos con nombre para distinguir las modalidades.

- **Identidad conocida.** Enviar `person_id` y `default_billing_identification_id bigint`. Omitir los datos de creación de persona.
- **Resolución por documento.** Enviar `type_code, identification, person_type` y, según el tipo, `first_name, middle_name, last_name, legal_name, trade_name, person_phone`. Una persona natural nueva requiere nombre y apellido. Las organizaciones y el consumidor final requieren nombre legal. Si la identidad existe, se conserva su información global.
- **Condiciones comerciales opcionales.** `credit_limit numeric, payment_term_days integer, accounts_receivable, remarks`. El teléfono global `person_phone` es distinto del contacto comercial `phone`.

En `update_client` se admiten `billing_address, phone, email, credit_limit, payment_term_days, accounts_receivable, remarks, default_billing_identification_id`. Omitir una clave conserva el dato. Enviar `null` limpia un campo opcional. La base exige números JSON para crédito, plazo e identificador de facturación cuando se suministran valores. La [tabla de clientes](../../../database/tables/20-create-table-client.sql) fija crédito no negativo con dos decimales y plazos de 0 a 3650 días.

[Accesos locales y sucursales](../../../database/postgresql/06-company-access.sql) y [jerarquía](../../../database/postgresql/07-company-hierarchy.sql).

| Función | Entradas | Permiso y resultado |
| --- | --- | --- |
| `list_company_branches` | Contexto | `company.read`. Filas con `company_branch_id, establishment_code, branch_name, company_emission_point_id, emission_point_code, emission_point_name`. Sin puntos activos, los tres últimos campos son nulos. |
| `assign_company_access` | Contexto y `target_user_id, target_profile_id, identity_confirmed` | `company.access.assign` y `profile.assign`. `ASSIGN`, `REACTIVATE` o `NOOP`. El servidor acredita identidad y consentimiento. |
| `revoke_company_access` | Contexto y `target_user_id` | `company.access.revoke` y `profile.revoke`. `REVOKE` o `NOOP`. Desactiva todos los perfiles locales y revoca la sesión de esa empresa. |
| `set_company_access_blocked` | Contexto y `target_user_id, blocked` | `company.access.revoke` para bloquear y `company.access.assign` para desbloquear. `BLOCK`, `UNBLOCK` o `NOOP`. El bloqueo conserva los perfiles y revoca la sesión local. |
| `set_company_parent` | Contexto y `parent_company_id, parent_profile_id?, previous_parent_profile_id?` | `company.hierarchy.manage` en la filial y cada matriz afectada. `LINK`, `REPARENT`, `UNLINK` o `NOOP`. Para desvincular, matriz nueva nula. |
| `get_company_hierarchy` | Contexto y `descendant_profile_ids uuid[]` opcional, vacío por defecto | `company.hierarchy.read` en cada nivel visible. Filas con `company_id, parent_company_id, business_name, depth`. La raíz tiene profundidad cero y matriz nula en la respuesta. |

Las operaciones de acceso sobre otra cuenta requieren un actor distinto. Los perfiles adicionales de la jerarquía deben pertenecer al mismo actor y autorizar el nivel consultado. Una relación corporativa no transmite acceso a otras empresas. Los cambios efectivos alimentan los historiales correspondientes.

### 5. Errores y respuestas sin datos

El frontend decide por HTTP y `error.code`. Se propone un texto de ayuda en español y un identificador de seguimiento sin datos personales. Ejemplo de una operación de negocio rechazada por falta de permiso.

```json
{
  "error": {
    "code": "ACCESS_DENIED",
    "userMessage": "Tu perfil actual no permite realizar esta acción."
  },
  "traceId": "req-827f61"
}
```

El backend clasifica por operación, resultado, `SQLSTATE` y, cuando corresponda, el campo estructurado de restricción del controlador. Leer estos campos evita depender del idioma del mensaje de [PostgreSQL 18](https://www.postgresql.org/docs/18/errcodes-appendix.html). Una excepción revierte la operación. Los estados de `finish_login` y los booleanos son resultados normales.

| Señal interna | HTTP y código público propuestos | Criterio |
| --- | --- | --- |
| `validate_session` o contexto sin filas | `401 SESSION_INVALID` | Borrar sesión local y solicitar acceso. La base no distingue en esta salida entre expiración, revocación y bloqueo. |
| `resolve_person` sin filas | `200` con `found = false` | Continuar al alta. No comunicar datos de otras empresas. |
| `NOOP` en una escritura | `200` con `action = NOOP` | Indicar que no hubo cambios. No inferir que el recurso existía. |
| `N1001`, `N1002` | `400 INVALID_INPUT`, `400 UNKNOWN_IDENTIFICATION_TYPE` | Datos de entrada o código de documento. Una huella inválida generada por el servicio es un error interno. |
| `N2001` | `404 CLIENT_NOT_FOUND` | Cliente ausente en la empresa actual, incluido un UUID de otra empresa. |
| `N2002` | `409 INACTIVE_REFERENCE` | Persona o tipo de documento no disponible. |
| `N3001` | `403 ACCESS_DENIED` | Permisos, acceso local o delegación rechazados. Mantener separada la sesión inválida. |
| `N4001` | `409 CLIENT_ALREADY_EXISTS` o `409 DOCUMENT_IN_USE` | Distinguir por operación. |
| `N4002` | `409 IDENTITY_REVIEW_REQUIRED` | Revisar titularidad, posible coincidencia o consentimiento. No vincular automáticamente. |
| `N4003` | `409 INCOMPATIBLE_REFERENCE` cuando corresponda a una regla de negocio identificable | También incluye fallos de configuración y protección de auditoría. Si no se puede clasificar con certeza, registrar internamente y devolver un error genérico. |
| `23505` | `409` en conflictos de negocio reconocidos | Revisar `uq_app_user_person`, `uq_app_user_email`, `uq_company_identification` y `uq_profile_company_name`. Proteger la existencia de cuentas en rutas públicas. Una colisión de huellas del servidor no es un duplicado de negocio. |
| `23514`, `23502`, `22001`, `22003` | `400 INVALID_INPUT` cuando sea atribuible a un campo del formulario | Por ejemplo, crédito negativo, dato obligatorio ausente o longitud excesiva. |
| `23503` | `409 INCOMPATIBLE_REFERENCE` si la referencia de negocio es conocida | No exponer nombres de tablas, restricciones ni valores internos. |
| Fallo sin clasificación segura | `500 INTERNAL_SERVER_ERROR` | Conservar el identificador de seguimiento. Evitar reintentos automáticos si se desconoce si se confirmó una escritura. |

Para los rechazos en `/login` y las solicitudes de correo se priorizan las respuestas uniformes descritas en la sección 2, siguiendo las [recomendaciones de autenticación de OWASP](https://cheatsheetseries.owasp.org/cheatsheets/Authentication_Cheat_Sheet.html#authentication-responses). El frontend debe distinguir un rechazo de selección, un rechazo de contraseña y un rechazo de la sesión vigente. Un interceptor que elimine todas las cookies ante cualquier `401` rompería el cambio de contexto.

## Risks / Trade-offs

| Riesgo | Tratamiento propuesto |
| --- | --- |
| Un temporizador del frontend renueva la sesión sin actividad humana | `validate_session` actualiza la actividad. Consultar `/me` al entrar, restaurar o cambiar contexto. Evitar consultas periódicas que impidan alcanzar los 30 minutos de inactividad. La vigencia absoluta es de 8 horas por apertura. |
| Otra pestaña mantiene un formulario de la empresa anterior | Al cambiar contexto, invalidar las vistas y datos almacenados en las demás pestañas. En escrituras se propone contrastar el contexto esperado con la sesión y rechazar diferencias antes de operar. El contexto esperado nunca autoriza la operación. |
| Cambia un permiso después de cargar el menú | Autorizar cada operación en el servidor y actualizar el menú tras un rechazo. La validación de sesión y la operación de negocio en conexiones distintas no forman una transacción única. |
| Una cuenta tiene perfil pero carece de permisos activos | Mantener el perfil elegible según el SQL actual y devolver la lista vacía. La pantalla de destino queda por definir. |
| Se interpreta un permiso sembrado como una operación disponible | Verificar la existencia y el permiso de ejecución de la función antes de habilitar cada pantalla. |

## Migration Plan

Instalación nueva sin migraciones. En una fase posterior, instalar el lote revisado en una base vacía desechable según el [bootstrap](../../../database/README-bootstrap.md), ajustar las listas de ejecución y pruebas y comprobarlas antes de conectar las aplicaciones. Si falla el lote de funciones, revertir la transacción y corregir el origen. No aplicar la instalación sobre bases existentes.

## Open Questions

**Decisiones funcionales por consultar antes de implementar**

- `must_update` figura en la sesión y carece de reglas de navegación en PostgreSQL. ¿Qué datos se deben actualizar y qué acciones siguen permitidas mientras esté activo? `requires_new_password` ya tiene su propio flujo.
- ¿Qué verá una persona con perfil activo sin permisos y qué verá una cuenta sin perfiles? La base diferencia estos casos.
- ¿Cómo debe resolverse públicamente un alta con correo, persona o RUC ya registrado? Distinguir el alta de una segunda empresa del vínculo autorizado de una cuenta existente.
- ¿Cómo se entregará el primer acceso de un usuario creado por un administrador y cómo se verificará el consentimiento para vincular una cuenta existente?

**Operaciones que requieren una revisión posterior**

Los [22 permisos iniciales](../../../database/seeds/01-seed-base-permissions.sql) incluyen diez que aún carecen de una operación de negocio específica en los grupos de servicio. La existencia de un permiso permite comprobarlo, pero no aporta la consulta ni la escritura.

| Área | Permisos o consultas pendientes |
| --- | --- |
| Empresa | `company.update` y detalle completo de empresa. |
| Usuarios | `user.read`, `user.update` y `user.deactivate`. Distinguir el estado global de las restricciones locales ya disponibles. |
| Perfiles y asignaciones | `profile.read`, `profile.create`, `profile.update` y administración individual de perfiles. Revocar acceso a la empresa tiene un alcance mayor que quitar un perfil. |
| Permisos | `permission.read`, `permission.assign` y mantenimiento de las asignaciones a perfiles. |
| Clientes | `client.read` para listado y detalle dentro de la empresa. La resolución de una persona global tiene otra finalidad. |
| Catálogos | Consultas de tipos de documento, tipos de persona, estados, provincias y cantones. Acordar cuáles se necesitan antes de iniciar sesión. |

Quedan por revisar los nombres de rutas, la forma exacta del JSON y la clasificación pública de errores ambiguos. No se asignan nuevos permisos ni se incorporan estas operaciones al alcance de implementación mediante esta propuesta.
