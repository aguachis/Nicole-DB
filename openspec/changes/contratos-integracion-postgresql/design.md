# Fase 6 · Diseño de la base de datos de Nicole

## Context

El contrato se limita a PostgreSQL 18 y al esquema `public` de una instalación nueva. El [registro](../../../database/postgresql/04-registration.sql) conserva una cuenta global y una ficha por empresa. La [especificación](specs/integracion-postgresql/spec.md) recoge el comportamiento exigido. El [inventario de funciones](#inventario-sql) describe las firmas presentes en el repositorio.

### Continuidad

Las [funciones de invitación, delegación y perfiles](../../../database/postgresql/14-invitations.sql) y las [pruebas SQL](../../../database/tests/invitations.sql) del bloque 6.3 incorporan los permisos de acceso local y la delegación de `ADMIN`. Ver [resultados de la instalación y las pruebas](tasks.md#evidencia-del-bloque-63).

El [bloque 8](../../../database/postgresql/management.md) incorpora las consultas y el mantenimiento local. Ver la [verificación del inventario y la concurrencia](tasks.md#evidencia-del-bloque-8).

| Regla | Comportamiento de PostgreSQL |
| --- | --- |
| Representante, único administrador inicial y empresa bloqueada | El alta inserta una persona local, la referencia como representante y le asigna el único perfil creado. La elegibilidad exige una fila en `company_approval`. |
| Otros administradores con el mismo perfil | La matriz nace vacía. `set_profile_delegation` compara los permisos efectivos del destino con los del perfil activo mediante `active_profile_permissions`. Tras la configuración se puede habilitar la delegación de `ADMIN` a otro usuario sin que interfiera `company.setup`. |
| Gestión de usuarios | La lista inicial incluye `company.access.assign`, `company.access.revoke` y `profile.revoke` entre sus 23 códigos. |
| Invitación por enlace de correo | Aceptar y rechazar requieren la huella vigente del enlace. Las consultas de invitaciones y notificaciones son informativas. La primera transición confirmada impide que una operación concurrente revierta su resultado. |

## Goals / Non-Goals

Preservar integridad por empresa, consentimiento, autorización por perfil activo, sesión única y trazabilidad. La revisión del RUC y los demás documentos se realiza con terceros fuera de Nicole. La BD registra el resultado del desbloqueo. No se solicitan ni almacenan archivos justificativos en Nicole. Se mantienen fuera del cambio las migraciones de bases existentes.

## Decisions

### 1. Empresa y administración

#### 1.1. Registro del representante legal

El alta propia recibe identificación de la persona natural, nombres, apellidos, correo, hash de contraseña, RUC y razón social. En una sola transacción se crean la empresa independiente, la ficha local del representante legal, la sucursal matriz, el punto de emisión, el vínculo, un único perfil `ADMIN` y una única asignación de ese perfil a la cuenta que registra. No se crean perfiles adicionales ni se otorgan roles de plataforma.

Para una segunda empresa, `register_company_for_user` reutiliza la cuenta habilitada y verificada con datos confirmados. Admite RUC y razón social, con tipo y número de identificación local opcionales como par. Crea su propio representante, perfil, vínculo y aprobación pendiente. No importa identificaciones de otras empresas ni modifica los accesos anteriores.

| Coincidencia | Efecto en BD |
| --- | --- |
| Documento registrado en otra empresa | La ficha local es independiente. La coincidencia en otra empresa no modifica la cuenta ni genera accesos. |
| Correo ocupado, sea del mismo titular o de otra persona | La unicidad del correo normalizado impide el alta duplicada. Se conservan contraseña, cuenta y vínculos. |
| Correo libre | Se admite una cuenta independiente sin trasladar accesos por coincidencia de documento. |
| RUC registrado | La unicidad impide otra empresa. Un establecimiento adicional pertenece a la empresa existente. El RUC por sí solo no concede acceso. |

#### 1.2. Aprobación y configuración

Cada empresa comienza sin fila en [company_approval](../../../database/tables/23-create-table-company-approval.sql) y con `setup_completed_at` nulo. Son dos controles distintos.

1. Sin aprobación, la empresa queda fuera de los pares elegibles y de la configuración, incluso con correo verificado.
2. El `SUPERADMIN` de Nicole corrobora por terceros el RUC y los demás documentos fuera de Nicole. Desde una sesión `PERSONAL` con datos confirmados y permisos de plataforma vigentes puede listar empresas y aprobar únicamente la seleccionada. Una cuenta vinculada a ella no puede aprobarla. La [función de aprobación](../../../database/postgresql/13-platform.sql) conserva el primer responsable, la fecha y el usuario SQL. Repetir la operación devuelve `NOOP`.
3. Con la empresa aprobada, la cuenta verificada y la confirmación personal resuelta, solo `company.setup` es efectivo en esa empresa mientras falte la configuración.
4. Al finalizar, `company.setup` deja de ser efectivo. Las demás operaciones usan el perfil activo y las asignaciones vigentes. La aprobación no altera la verificación personal, la configuración ni los accesos a otras empresas.

#### 1.3. Perfil compartido y permisos locales

La unicidad por empresa y nombre de [profile](../../../database/tables/08-create-table-profile.sql) y la relación [user_profile](../../../database/tables/11-create-table-user-profile.sql) permiten que varios usuarios compartan el mismo `profile_id`. La unicidad del administrador se aplica **solo al alta**. Al asignar `ADMIN` a otra cuenta, sus permisos proceden de las mismas filas de `profile_permission`. No se duplican perfiles, no se copia la lista de permisos y se conserva `company.representative_id`.

| Acción sobre otro usuario de la empresa | Permisos efectivos exigidos |
| --- | --- |
| Invitar a un nuevo miembro o reincorporarlo | `user.create`, `profile.assign` y delegación vigente hacia el perfil ofrecido. |
| Asignar un perfil a un miembro activo y sin bloqueo | `profile.assign` y delegación vigente. |
| Retirar un perfil | `profile.revoke`. |
| Bloquear con motivo | `company.access.revoke`. |
| Desbloquear | `company.access.assign`. |
| Desvincular con motivo | `company.access.revoke` y `profile.revoke`. |

Con la semilla completa, el alta asigna al perfil inicial 23 de los 25 permisos del ERP. Los dos códigos de jerarquía corporativa continúan sujetos a asignación expresa. Los permisos de plataforma siguen separados. Las funciones comprueban usuario, empresa, perfil activo y permiso efectivo. El nombre `ADMIN` no sustituye esas comprobaciones.

Para permitir la primera asignación de otro administrador, la matriz debe admitir la delegación de `ADMIN` hacia el mismo perfil para **otro usuario**. La validación debe comparar los permisos aplicables en la misma etapa de configuración para origen y destino. La delegación se gestiona explícitamente mediante `profile.delegation.manage`. Los perfiles nuevos parten sin delegaciones. Conservar la prohibición de autoasignación y de ampliar facultades propias.

Las funciones de edición protegen el nombre, el estado y los permisos de `ADMIN`. Se admite cambiar su descripción. La modificación de permisos de otros perfiles requiere `permission.assign`. La concesión exige el permiso que se va a otorgar en el perfil activo. El actor no puede cambiar los permisos ni el estado de sus propios perfiles. Los retiros conservan la relación y las transiciones se auditan en `profile_permission_audit`.

### 2. Cuentas, personas y clientes

| Origen | Actualización personal | Configuración empresarial |
| --- | --- | --- |
| Registro propio de una cuenta nueva | `must_update = false`. Los datos se capturaron durante el registro. La posible existencia de un cliente en otra empresa es irrelevante. | La empresa nueva empieza pendiente y crea su propia ficha del representante. |
| Usuario nuevo invitado por un administrador | `must_update = true` hasta confirmar sus datos en el primer acceso. | Se respeta el estado de la empresa que invita. |
| Cuenta existente que crea otra empresa o acepta una invitación | Conserva su estado personal y contraseña. | Solo una empresa nueva inicia su propia configuración. |

`app_user.must_update` es independiente de `requires_new_password` y de la configuración de empresa. `confirm_account_data` permite confirmar sin cambios o actualizar los nombres de la cuenta sin cambiar correo ni fichas locales. Mientras falte la confirmación, los permisos empresariales están vacíos.

Cada empresa mantiene su propia `person` y sus documentos en `person_identification`. Una ficha puede ser simultáneamente cliente, representante y miembro de la empresa. No se comparten los nombres legales ni se sincronizan cambios, incluso entre matriz y filial. El correo y los nombres personales de `app_user` pertenecen a la cuenta. La confirmación personal actualiza esa cuenta. Una corrección de la ficha local exige `person.update` y auditoría en `person_audit` con empresa, persona, actor, fecha y valores anteriores y nuevos. `client.update` se limita a la relación comercial. Conservar la [identidad histórica del comprador](../../specs/invoice-buyer-snapshot-contract/spec.md).

`resolve_person` consulta por tipo y valor normalizado dentro de la empresa activa. Cero filas indica ausencia local. La escritura autorizada vuelve a resolver el documento bajo bloqueo local y valida tipo, formato, compatibilidad y datos requeridos. Se reutiliza solo una ficha compatible. Una denegación o una discrepancia de identidad no autoriza otra alta.

**Teléfonos.** El esquema actual separa el teléfono opcional de la cuenta, el contacto obligatorio de cada cliente por empresa y el teléfono de sucursal. [Person](../../../database/tables/03-create-table-person.sql) carece de teléfono. Ninguno de los contactos comerciales alimenta la cuenta. El registro inicial y la confirmación de identidad funcionan sin teléfono. Autenticación y recuperación siguen usando el correo.

Cada correo de acceso normalizado identifica una cuenta global. Una cuenta puede tener acceso a varias empresas con el mismo `user_id`. Cada vínculo usa una ficha de esa empresa y admite varios perfiles. Dos correos corresponden a cuentas independientes, con autenticación, recuperación, sesiones y permisos separados. El documento de un cliente nunca identifica por sí solo una cuenta de Nicole.

**Integridad aplicada.** `app_user` carece de `person_id`. La clave única `(user_id, company_id)` de `user_company` conserva el vínculo al revocarlo. La FK `(company_id, person_id)` garantiza su pertenencia. El índice único parcial `uq_user_company_active_person` sobre `(company_id, person_id)` con `status = 'A'` impide dos cuentas activas incluso al reactivar. Un bloqueo no libera la ficha. Las identificaciones son únicas por empresa, tipo y valor normalizado. El bloqueo transaccional de cédula/RUC incluye la empresa. El representante y la identificación de facturación también se validan por claves compuestas de la misma empresa.

### 3. Invitaciones y gestión de accesos

#### Incorporación y reincorporación

El registro del representante es la única incorporación inicial. Toda incorporación de otro usuario o reincorporación tras desvinculación requiere el **enlace enviado al correo invitado**. El registro de una [invitación](../../../database/tables/27-create-table-company-invitation.sql) conserva el correo normalizado, empresa, persona local, perfil ofrecido, creador, responsable vigente, fechas, estado y huella binaria de 32 bytes. Se conserva el [historial](../../../database/tables/28-create-table-company-invitation-history.sql) de las operaciones, responsables y enlaces sustituidos.

- La huella vigente es obligatoria para aceptar o rechazar. El identificador de invitación, una sesión o una notificación no la sustituyen. Las consultas no entregan la huella ni conceden acceso. Abrir el enlace tampoco constituye aceptación.
- Si ya existe la cuenta, aceptar exige además una sesión válida cuyo correo coincida con el de la invitación. Se conservan contraseña, datos, demás accesos y contexto.
- Para una cuenta nueva, la aceptación recibe el hash de su contraseña y crea la cuenta con `must_update = true` y correo pendiente de verificación. Las operaciones empresariales requieren verificación y confirmación personal.
- La aceptación revalida la vigencia, la persona, el perfil, la delegación y los permisos del último responsable aunque esté desconectado. La aceptación, evidencia de consentimiento, vínculo y asignación se confirman juntos. El fallo de una escritura revierte toda la concesión.
- Un correo incompatible con el vínculo local impide la vinculación. Una persona con vínculo activo, incluso sin perfiles o con bloqueo, no admite una segunda vinculación. No se reasignan cuentas ni se sobrescriben fichas.

La empresa y la ficha local del destinatario determinan la invitación pendiente, con independencia del administrador, perfil y correo. Una segunda solicitud, incluso simultánea, deja intacta la oferta. El operador autorizado de esa empresa puede reenviar, modificar el perfil o cancelar. Otra empresa puede invitar a la misma persona independientemente.

| Acción | Resultado en `company_invitation` |
| --- | --- |
| Crear | Una invitación `PENDING` por empresa y persona, vigente siete días desde el envío. Informar a la cuenta correcta sin exponer sus otras relaciones. |
| Reenviar o modificar el perfil | Solo si sigue pendiente y vigente. Conservar registro e historial, emitir un enlace nuevo, invalidar el anterior y contar siete días desde el nuevo envío. |
| Cancelar | Cualquier usuario con autorización vigente de esa empresa puede cancelar una pendiente, incluso si la creó otro. Pasar a `CANCELLED`, invalidar el enlace de inmediato y retirarla de la lista personal de pendientes. |
| Aceptar o rechazar | El destinatario decide expresamente. `ACCEPTED` acredita la concesión atómica del acceso. `REJECTED` deja los accesos intactos. Una aceptación ya confirmada requiere revocación para retirar el acceso. |
| Vencer | Al alcanzar el vencimiento, `EXPIRED` impide aceptar o reenviar incluso si el estado almacenado aún es `PENDING`. |

Registrar actor, acción y fecha, incluido el perfil de quien autorizó cada oferta. La invitación debe identificar empresa, destinatario, perfil ofrecido, usuario y perfil de origen, creación, vencimiento y estado. Distinguir al creador del responsable vigente al revalidar. Conservar su historial. Una oferta rechazada, vencida o cancelada solo admite una nueva invitación por iniciativa explícita de un operador autorizado, con otro registro, enlace y siete días. Resolver en la misma transacción las operaciones que compiten por la misma oferta para evitar dos efectos incompatibles.

#### Delegación y asignación individual

Para invitar, reenviar, cambiar la oferta o asignar un perfil, comprobar la relación expresa del perfil activo al perfil de destino en [profile_delegation](../../../database/tables/25-create-table-profile-delegation.sql). Auditar toda modificación efectiva. Delegar permite asignar sin adquirir los permisos del perfil ofrecido. Asignar otro perfil a un miembro activo sin bloqueo, incluido `ADMIN`, registra la asignación y la notificación interna sin cambiar su sesión ni sumar permisos al perfil en uso.

Si el responsable pierde acceso, perfil o delegación, la oferta sigue `PENDING` con el vencimiento original. Impedir la aceptación mientras falte autorización. Otro responsable autorizado puede revisar y reenviar bajo su propia responsabilidad, con enlace y vigencia renovados. Conservar la trazabilidad de ambos. Retirar una delegación no revoca los perfiles que ya se concedieron.

#### Retiro, bloqueo y desvinculación

| Operación | Vínculo local y perfiles | Efecto sobre la sesión y el retorno |
| --- | --- | --- |
| Retirar un perfil | Inactivar solo la asignación elegida y auditar. Aun sin perfiles, `user_company.status = 'A'`. El vínculo permite asignar de nuevo sin invitación. | Al retirar el perfil en uso, impedir de inmediato toda operación con él, marcar la sesión con `profile_withdrawn`. Conservar la autenticación en `PERSONAL`. Entrar a otro perfil exige contraseña. Retirar un perfil distinto deja la sesión actual intacta. |
| Bloquear temporalmente | `user_company.is_blocked = true`. Conservar las asignaciones y permitir retiros durante el bloqueo. Registrar actor, fecha y motivo. | Interrumpir de inmediato el acceso empresarial afectado. Al desbloquear, ofrecer solo los perfiles aún vigentes, sin nueva invitación. |
| Desvincular expresamente | `user_company.status = 'I'` e inactivación de todas las asignaciones locales. Conservar la cuenta e historial, con motivo y auditoría. | Invalidar el acceso empresarial local. La reincorporación exige una nueva invitación aceptada. Reutilizar persona, cuenta y vínculo cuando corresponda, habilitar solo el perfil ofrecido y auditar. La sesión revocada sigue inválida. |

Ninguna de estas acciones modifica accesos en otras empresas. Un vínculo sin perfiles impide operar en esa empresa. El titular aún puede usar el espacio personal y los demás pares elegibles de su cuenta.

### 4. Sesiones y credenciales

Una única tabla `user_session` con el campo obligatorio `session_scope` permite mantener una sola sesión vigente por `user_id` entre dispositivos. Otras cuentas de la misma persona tienen sesiones independientes. PostgreSQL exige exactamente una de estas formas.

| `session_scope` | `company_id` y `profile_id` | Acceso |
| --- | --- | --- |
| `PERSONAL` | Ambos nulos | Acciones de la cuenta, sin permisos del ERP. |
| `COMPANY` | Ambos presentes, par vigente de la cuenta en la misma empresa | Solo los permisos efectivos del perfil activo, sujetos a los pendientes personales y empresariales. |

`finish_login` devuelve `DENIED`, `VERIFY_EMAIL`, `PASSWORD_CHANGE` o `SELECT_PROFILE`. El quinto fallo consecutivo bloquea la cuenta por 15 minutos. Confirmar el resultado negativo conserva el intento y la auditoría. Una verificación de correo dura 24 horas, la recuperación 15 minutos y los comprobantes de cambio de contraseña o selección 5 minutos. Los [comprobantes de cuenta](../../../database/postgresql/09-account-tokens.sql) son de un solo uso y están separados de la invitación de siete días.

`list_session_profiles` devuelve los pares elegibles. `open_session` revalida el par elegido, sea único o uno entre varios. Solo admite ambos UUID nulos si no hay pares. La selección pendiente no sustituye la sesión anterior. La apertura confirmada sí la sustituye. La sesión tiene un máximo de ocho horas y 30 minutos de inactividad.

`get_session_context` valida la sesión una vez y devuelve `user_id, session_scope, display_name, company_id, business_name, profile_id, profile_name, expires_at, must_update, requires_setup, permissions, platform_permissions`. Las listas de permisos son independientes. Un perfil vigente sin permisos mantiene el contexto con una lista vacía.

`switch_session` rota la credencial y mantiene el vencimiento absoluto original. La vuelta a `PERSONAL` no exige contraseña. El regreso al ERP o el cambio de par exige comprobar la credencial de la misma cuenta. El canje por retiro de perfil devuelve `PROFILE_WITHDRAWN` únicamente si la sesión sigue vigente. Al rotar se audita la transición y se invalida la credencial anterior. Ante `SESSION_INVALID` o `CONTEXT_UNAVAILABLE` se revierte la transición. Un `DENIED` confirmado conserva el intento.

Para un cambio voluntario de contraseña, comprobar la clave actual para la misma cuenta y usar `finish_login` con `p_for_password_change = true`. El resultado habilitante es `PASSWORD_CHANGE`. Una selección de perfil nunca habilita un cambio de clave.

### 5. Configuración de empresa

La [configuración](../../../database/postgresql/12-company-setup.sql) se comparte por empresa. El alta usa el correo de la cuenta como dato inicial de la empresa y de la matriz. Los contactos empresariales se pueden modificar por separado.

| Datos | Condiciones al finalizar |
| --- | --- |
| Empresa | RUC precargado, obligatorio y bloqueado. Su corrección se tramita por separado. Razón social precargada, obligatoria y editable. Nombre comercial opcional. Dirección principal obligatoria. Correo empresarial obligatorio, editable y precargado desde la cuenta, sin alterar el inicio de sesión. |
| Representante legal | La ficha inicial corresponde a quien registra la empresa. Se exigen tipo y número de identificación, primer nombre y apellidos. El segundo nombre es opcional. Los identificadores deben pertenecer a esa empresa. Agregar administradores no cambia esta referencia. Tras el cierre, `company.update` permite elegir otra persona natural activa e identificada de la empresa. Se audita el cambio sin modificar accesos. |
| Matriz | Nombre obligatorio y editable, inicialmente «Matriz». Provincia obligatoria y cantón activo de esa provincia. Guardar solo `canton_code` y obtener la provincia del [catálogo](../../../database/tables/03-create-table-canton.sql). Teléfono propio obligatorio y correo obligatorio editable precargado del empresarial. Ambas direcciones admiten 500 caracteres. La finalización copia la dirección de la empresa a la matriz una sola vez. Mantener `is_main` interno. |
| Establecimiento y punto de emisión | Precargar `001` y `001`, permitir su edición inicial y conservar ceros con `varchar(3)` y validación de tres dígitos exactos. El código de establecimiento es único en la empresa y el del punto es único en el establecimiento. Una vez usados los códigos en comprobantes emitidos, impedir su modificación directa. Nombre del punto obligatorio, inicialmente «Punto de emisión principal», editable después. |
| Configuración regional | Moneda `USD` e idioma `es` precargados y de solo lectura. Permitir `America/Guayaquil` por defecto o `Pacific/Galapagos`. Almacenar instantes en `timestamptz`. |

Los parámetros escalares de identificación en `complete_company_setup` permiten contrastar los datos de la persona cuando se completa su primera identificación local o se designa otro representante. Este control es independiente de la aprobación de la empresa y no requiere archivos adjuntos.

**Información tributaria.** La obligatoriedad de estos nueve campos es una regla funcional de Nicole. Mantener la actualización posterior autorizada y auditada.

| Campo | Regla |
| --- | --- |
| 1. Tipo de contribuyente | Selección obligatoria en `taxpayer_type`, independiente de `person_type` y del representante. |
| 2. Régimen tributario | Selección obligatoria en `tax_regime` conforme al certificado del RUC y a la compatibilidad con el tipo. |
| 3. Obligado a llevar contabilidad | Respuesta sí/no explícita. El valor inicial de `is_accounting_required` no acredita la respuesta. |
| 4 y 5. Contribuyente especial y resolución | Respuesta sí/no explícita. Requerir el número de resolución solo al responder sí. |
| 6 y 7. Agente de retención y resolución | Respuesta sí/no independiente. Requerir su propio número de resolución solo al responder sí. |
| 8 y 9. Artesano calificado y calificación | Respuesta sí/no explícita. Requerir el número de calificación solo al responder sí. |

Persistir los números que no correspondan como `NULL`. El [SRI distingue las dos calificaciones tributarias](https://www.sri.gob.ec/web/intersri/normativa-para-agentes-de-retencion-y-contribuyentes-especiales). Para los catálogos, usar los siguientes códigos internos y las seis combinaciones iniciales de la [guía de actualización del RUC, página 26](https://www.sri.gob.ec/o/sri-portlet-biblioteca-alfresco-internet/descargar/960ce2a0-c184-4b6a-a66c-1aa41b43377c/Gu%C3%ADa%20para%20el%20contribuyente-Actualizaci%C3%B3n%20de%20RUC%20en%20l%C3%ADnea.pdf#page=26).

| Régimen | Código | Persona natural (`N`) | Sociedad (`S`) |
| --- | --- | --- | --- |
| Régimen general | `GENERAL` | Sí | Sí |
| RIMPE Negocio Popular | `RIMPE_NP` | Sí | No |
| RIMPE Emprendedor | `RIMPE_EM` | Sí | Sí |
| Régimen simplificado de sociedades | `SIMPLIFIED` | No | Sí |

`taxpayer_type` usa `taxpayer_type_id char(1)` como clave, nombre, descripción, estado y fechas de creación y actualización. `tax_regime` identifica cada régimen con una clave propia y un código único. `taxpayer_type_regime` relaciona los pares admitidos, y permite filtrar por tipo. Una FK compuesta en `company` impide guardar combinaciones incompatibles.

El alta y la configuración no requieren secuenciales ni firma electrónica.

- **Guardar el borrador** valida los campos recibidos y admite datos incompletos. El borrador pertenece a la empresa. Otro responsable con `company.setup` puede retomarlo. Mantener `setup_completed_at` nulo y el bloqueo operativo.
- **Finalizar la configuración** exige datos completos, integridad y autorización vigente. Confirmar en una transacción los datos, la matriz, el punto, el responsable y la fecha. Un error conserva el pendiente y el último borrador guardado. Tras el éxito, `requires_setup = false` para toda la empresa. Solo se habilitan las operaciones del perfil activo. `company.setup` deja de ser efectivo.

### Inventario SQL

La [lista de permisos de ejecución](../../../database/security/01-service-grants.sql) incluye 63 funciones distribuidas entre tres roles de PostgreSQL. La función pública `record_unknown_login_failure` queda reservada al flujo interno de `finish_login`. Los roles carecen de acceso directo a tablas y funciones auxiliares del esquema `nicole_private`.

En las tablas siguientes se omite el prefijo `p_` de los parámetros. Salvo que se indique otro tipo, los identificadores de entidades son `uuid`, las huellas de tokens y sesiones son `bytea`, los indicadores son `boolean` y los demás campos de entrada son `text`. El signo `?` indica un argumento opcional. El contexto del actor comprende `user_id`, `company_id` y `profile_id` en ese orden, siempre tomados de la sesión validada. Los identificadores de destino son parámetros independientes.

#### Registro y catálogos públicos · 3 funciones de `nicole_registration`

[Registro de cuentas y empresas](../../../database/postgresql/04-registration.sql). Ambas altas crean empresa, sucursal, punto de emisión, perfil inicial, permisos y asignación de manera atómica. Devuelven una fila con `company_id`, `company_branch_id`, `company_emission_point_id`, `person_id`, `user_id` y `profile_id`.

| Función | Entradas | Condiciones |
| --- | --- | --- |
| `register_company` | `company_identification, business_name, email, password_hash, type_code, identification, first_name, last_name, middle_name?, establishment_code?, emission_point_code?` | Cuenta nueva y ficha de persona natural propia de la empresa nueva. Correo normalizado y pendiente de verificación. |
| `register_company_for_user` | `user_id, company_identification, business_name, establishment_code?, emission_point_code?, type_code?, identification?` | Reutiliza la cuenta verificada. Crea una ficha nueva con sus nombres. El par de identificación es opcional y local. La empresa se crea independiente. |
| `list_public_catalog` | `catalog, parent?, include_inactive boolean?` | `value, label, status, description, code`. Sin sesión. Filtro obligatorio en `CANTON` y `TAX_REGIME`. |

RUC de 13 dígitos tras quitar espacios, puntos y guiones. Códigos de establecimiento y emisión con valor predeterminado `001`. La sección 1.3 detalla los permisos que asigna el registro.

#### Autenticación e invitaciones personales · 21 funciones de `nicole_auth`

Fuentes de las firmas y efectos en [autorización](../../../database/postgresql/01-authorization.sql), [tokens](../../../database/postgresql/09-account-tokens.sql), [inicio](../../../database/postgresql/10-login.sql) y [sesiones](../../../database/postgresql/11-sessions.sql).

| Función | Entradas | Retorno SQL e interpretación |
| --- | --- | --- |
| `get_login_credentials` | `email` | Cero o una fila con `user_id, credential_version, password_hash`. Hash nulo si la cuenta está bloqueada o inactiva. |
| `finish_login` | `user_id, credential_version uuid, password_valid, token_hash, for_password_change?` | Uno de los cuatro estados de inicio. El último parámetro vale `false` por defecto. Afecta cuenta, tokens y auditoría. |
| `list_session_profiles` | `user_id` | Una fila por par elegible con `company_id, business_name, profile_id, profile_name`. |
| `open_session` | `selection_hash, company_id, profile_id, session_hash` | Cero o una fila con `user_id, session_scope, company_id, profile_id, expires_at`. Exige una huella de sesión nueva. |
| `validate_session` | `session_hash` | Cero o una fila con `user_id, session_scope, company_id, profile_id, expires_at, must_update`. Actualiza `last_seen_at`. |
| `get_session_context` | `session_hash` | Cero o una fila con los campos de la sección 4, incluidos nombres, pendientes y permisos. |
| `get_session_credentials` | `session_hash` | Cero o una fila con `user_id, credential_version, password_hash` para el verificador de la sesión vigente. |
| `confirm_account_data` | `session_hash, first_name?, last_name?, middle_name?` | Booleano. Sin nombres confirma los actuales. Al editar exige nombre y apellido. |
| `switch_session` | `source_hash, session_hash, company_id?, profile_id?, credential_version uuid?, password_valid?, selection_hash?` | `PERSONAL`, `PROFILE_WITHDRAWN` o `COMPANY` al rotar. Rechazos según la sección 4. |
| `logout_session` | `session_hash` | `true` si la revoca y `false` si ya no hay sesión que cerrar. Funciona durante el bloqueo temporal. |
| `request_email_verification` | `email, token_hash` | Correo normalizado o `NULL`. Solo para cuentas habilitadas pendientes de confirmación. |
| `verify_email` | `token_hash` | Booleano. Al confirmar consume el token y registra la verificación en `app_user`. |
| `request_password_reset` | `email, token_hash` | Correo normalizado o `NULL`. Genera un comprobante de recuperación y su auditoría si procede. |
| `reset_password` | `token_hash, new_password_hash` | Booleano. Admite salir del bloqueo temporal. Conserva la exigencia de verificar correo y respeta el bloqueo administrativo. |
| `change_password` | `token_hash, new_password_hash` | Booleano. Exige un comprobante de cambio vigente y cuenta habilitada. |
| `list_my_invitations` | `session_hash` | Invitaciones pendientes vigentes del correo de la cuenta, con empresa, perfil y vencimiento. |
| `accept_company_invitation` | `token_hash, session_hash?, password_hash?` | `user_id, company_id, profile_id, status`. Devuelve `ACCEPTED` o `EXPIRED`. Para cuenta existente requiere sesión coincidente y para cuenta nueva requiere hash de contraseña. |
| `reject_company_invitation` | `token_hash, session_hash?` | `REJECTED`, `EXPIRED` o `NOOP`. Si hay sesión, comprueba el correo. |
| `list_my_notifications` | `session_hash, unread_only?` | Notificaciones de la cuenta con identificador, empresa, código, datos y fechas de creación y lectura. |
| `mark_notification_read` | `session_hash, notification_id` | Booleano. Solo marca una notificación propia pendiente de lectura. |
| `list_session_catalog` | `session_hash, catalog, include_inactive boolean?` | `PERSON_TYPE` o `STATUS` para una sesión vigente con datos personales confirmados. Mismas columnas que `list_public_catalog`. |

Ambas sustituciones exitosas de contraseña reinician intentos, invalidan otros tokens y cierran la sesión. Los triggers de [credenciales](../../../database/postgresql/09-account-tokens.sql) y [auditoría](../../../database/postgresql/08-audit.sql) participan en la misma transacción. Un `false` de cambio o recuperación indica rechazo y no identifica por sí solo la causa exacta.

#### Plataforma y ERP · 39 funciones de `nicole_api`

[Plataforma](../../../database/postgresql/13-platform.sql). PostgreSQL determina el actor por la huella de la sesión personal y comprueba su permiso en cada llamada.

| Función | Entradas | Permiso y resultado |
| --- | --- | --- |
| `list_registered_companies` | `session_hash bytea` | `platform.company.list`. Devuelve `company_id, identification, business_name, registered_at, approval_pending, approved_at`, con las pendientes primero. |
| `approve_company` | `session_hash bytea, target_company_id uuid` | `platform.company.approve`. Devuelve `APPROVED` al desbloquear o `NOOP` si ya se aprobó. |

[Configuración inicial](../../../database/postgresql/company-setup.md). Las tres funciones exigen `company.setup` efectivo con la empresa pendiente.

| Función | Entradas | Retorno SQL |
| --- | --- | --- |
| `get_company_setup` | Contexto | `jsonb` con los datos de solo lectura, el borrador y las opciones activas. |
| `save_company_setup` | Contexto y `changes jsonb` | `DRAFT`. Guarda los cambios parciales para la empresa. |
| `complete_company_setup` | Contexto y `changes jsonb?, accredited_type_code?, accredited_identification?` | `COMPLETED`. Contrasta el tipo y el número para el primer documento local del titular o el cambio de representante. |

[Documentos](../../../database/postgresql/02-identification.sql), [personas](../../../database/postgresql/03-person.sql), [cuentas](../../../database/postgresql/04-registration.sql) y [clientes](../../../database/postgresql/05-client.sql).

| Función | Entradas | Permiso y resultado |
| --- | --- | --- |
| `has_effective_permission` | Contexto y `code` | Booleano para ese perfil, empresa y código. |
| `validate_identification` | `type_code, identification, person_type?` | Sin contexto en la firma. Devuelve `identification_type_id` y `normalized_identification`. Comprueba catálogo y formato. |
| `resolve_person` | Contexto y `type_code, identification` | `client.create`. Cero filas indica ausencia en esta empresa. Una fila contiene `person_id, person_type, legal_name, trade_name, person_identification_id, identification_type_code, identification, is_billing_allowed`. |
| `add_person_identification` | Contexto y `person_id, known_type_code, known_identification, new_type_code, new_identification, ownership_confirmed` | `client.create`. Devuelve el `bigint` del documento, también si ya pertenece a la persona. Exige confirmación de titularidad. Solo en la primera identificación de la ficha propia sin documentos se omiten ambos datos conocidos mediante `NULL`. |
| `update_person` | Contexto y `person_id, changes jsonb` | `person.update`. Edición parcial local (`first_name`, `middle_name`, `last_name`, `legal_name`, `trade_name`). Recalcula `legal_name` en personas naturales si se omitió al editar nombres. Devuelve `UPDATE` o `NOOP`. El trigger registra `person_audit` solo ante cambios efectivos. |
| `create_client` | Contexto y `billing_address, phone, email` más una modalidad de identidad y los opcionales indicados debajo | `client.create`. Devuelve `client_id, person_id, default_billing_identification_id`. Un alta duplicada también se rechaza si el cliente está inactivo. |
| `update_client` | Contexto y `client_id, changes jsonb` | `client.update`. Devuelve `UPDATE` o `NOOP`. |
| `deactivate_client` | Contexto y `client_id` | `client.deactivate`. Devuelve `DEACTIVATE` o `NOOP`. |
| `reactivate_client` | Contexto y `client_id` | `client.reactivate`. Revalida el documento facturable. Devuelve `REACTIVATE` o `NOOP`. |

En `create_client`, cada empresa debe proporcionar su propio teléfono de contacto (`phone`), incluso si la persona ya existe. El teléfono se guarda en `client`. El campo opcional `app_user.phone` pertenece a la cuenta y queda en `NULL` al registrarla. Los dos números se mantienen independientes. Usar argumentos con nombre para distinguir las modalidades.

- **Identidad conocida.** Enviar `person_id` y `default_billing_identification_id bigint`. Omitir los datos de creación de persona.
- **Resolución por documento.** Enviar `type_code, identification, person_type` y, según el tipo, `first_name, middle_name, last_name, legal_name, trade_name`. Una persona natural nueva requiere nombre y apellido. Las organizaciones y el consumidor final requieren nombre legal. Si la identidad existe, se conserva su información local.
- **Condiciones comerciales opcionales.** `credit_limit numeric, payment_term_days integer, accounts_receivable, remarks`.

En `update_client` se admiten `billing_address, phone, email, credit_limit, payment_term_days, accounts_receivable, remarks, default_billing_identification_id`. Omitir una clave conserva el dato. Enviar `null` limpia un campo opcional. La base exige números JSON para crédito, plazo e identificador de facturación cuando se suministran valores. La [tabla de clientes](../../../database/tables/20-create-table-client.sql) fija crédito no negativo con dos decimales y plazos de 0 a 3650 días.

[Accesos locales y sucursales](../../../database/postgresql/06-company-access.sql) y [jerarquía](../../../database/postgresql/07-company-hierarchy.sql).

| Función | Entradas | Permiso y resultado |
| --- | --- | --- |
| `list_company_branches` | Contexto | `company.read`. Filas con `company_branch_id, establishment_code, branch_name, company_emission_point_id, emission_point_code, emission_point_name, is_main`. Sin puntos activos, los tres campos del punto son nulos. `is_main` identifica la matriz de la empresa con independencia del nombre y del código. |
| `revoke_company_access` | Contexto y `target_user_id, reason` | `company.access.revoke` y `profile.revoke`. `REVOKE` o `NOOP`. Requiere motivo, desactiva los perfiles y revoca la sesión local. |
| `set_company_access_blocked` | Contexto y `target_user_id, blocked, reason?` | `company.access.revoke` al bloquear con motivo y `company.access.assign` al desbloquear. `BLOCK`, `UNBLOCK` o `NOOP`. |
| `set_company_parent` | Contexto y `parent_company_id, parent_profile_id?, previous_parent_profile_id?` | `company.hierarchy.manage` en la filial y cada matriz afectada. `LINK`, `REPARENT`, `UNLINK` o `NOOP`. Para desvincular, matriz nueva nula. |
| `get_company_hierarchy` | Contexto y `descendant_profile_ids uuid[]` opcional, vacío por defecto | `company.hierarchy.read` en cada nivel visible. Filas con `company_id, parent_company_id, business_name, depth`. La raíz tiene profundidad cero y matriz nula en la respuesta. |

Las operaciones de acceso sobre otra cuenta requieren un actor distinto. Los perfiles adicionales de la jerarquía deben pertenecer al mismo actor y autorizar el nivel consultado. Una relación corporativa no transmite acceso a otras empresas. Los cambios efectivos alimentan los historiales correspondientes.

[Perfiles e invitaciones](../../../database/postgresql/14-invitations.sql). Cada operación recibe primero el contexto. Se aplican los controles de las secciones 1.3 y 3.

| Función | Entradas adicionales | Resultado |
| --- | --- | --- |
| `set_profile_delegation` | `grantor_profile_id, target_profile_id, enabled` | `ASSIGN`, `REACTIVATE`, `REVOKE` o `NOOP`. |
| `list_profile_delegations` | `grantor_profile_id?` | Delegaciones activas con ambos perfiles, nombres y estado. Requiere `profile.delegation.manage`. |
| `assign_user_profile` | `target_user_id, target_profile_id` | `action, recipient_email`. En `NOOP` el correo es nulo. |
| `revoke_user_profile` | `target_user_id, target_profile_id` | `REVOKE` o `NOOP`. Conserva el vínculo. |
| `create_company_invitation` | `target_profile_id, email, type_code, identification, first_name, last_name, token_hash, middle_name?` | `company_invitation_id, status, expires_at, duplicate`. |
| `resend_company_invitation` | `company_invitation_id, new_token_hash, new_target_profile_id?` | Identificador, estado y vencimiento. El reenvío válido sustituye la huella. |
| `cancel_company_invitation` | `company_invitation_id` | `CANCELLED`, `EXPIRED` o `NOOP`. Requiere `user.create` o `company.access.revoke`. |
| `list_company_invitations` | `status?` | Filas de la empresa con el estado efectivo de cada invitación. Requiere `user.read` o `user.create`. |

[Consultas y mantenimiento](../../../database/postgresql/management.md). Cada función recibe primero el contexto. Se exige configuración finalizada y permiso efectivo en ese perfil.

| Función | Parámetros tras el contexto | Permiso y resultado |
| --- | --- | --- |
| `list_clients` | `search?, status?, page integer?, page_size integer?` | `client.read`. Filas con total de coincidencias, desde la página 1. |
| `get_client` | `client_id` | `client.read`. Ficha local, identificación y datos comerciales. |
| `list_company_members` | — | `user.read`. Vínculos locales, bloqueo y asignaciones. |
| `get_company_member` | `target_user_id` | `user.read`. Ficha local del miembro con sus perfiles. |
| `list_profiles` | — | `profile.read`. Perfiles de la empresa. |
| `get_profile` | `target_profile_id` | `profile.read`. Datos del perfil, fechas y número de asignaciones. |
| `list_permissions` | `target_profile_id?` | `permission.read`. Catálogo ERP con asignación y vigencia si se indica destino local. |
| `create_profile` | `name, description?` | `profile.create`. UUID de un perfil sin asignaciones ni delegaciones. |
| `update_profile` | `target_profile_id, changes jsonb` | `profile.update`. `UPDATE` o `NOOP`. |
| `set_profile_permission` | `target_profile_id, code, enabled boolean` | `permission.assign`. `ASSIGN`, `REACTIVATE`, `REVOKE` o `NOOP`. |
| `get_company` | — | `company.read`. Detalle empresarial en `jsonb`, con representante y tributos. |
| `update_company` | `changes jsonb` | `company.update`. `UPDATE` o `NOOP`. Las modificaciones quedan en `company_audit`. |

### Resultados y errores de PostgreSQL

| Resultado | Interpretación según la función |
| --- | --- |
| Cero filas | Ausencia local en `resolve_person` o credencial sin contexto válido en `validate_session`. También se aplica a búsquedas sin coincidencias y a destinos ajenos en las consultas locales. |
| `NOOP` | Ninguna transición efectiva. Se evita duplicar el evento. |
| `N1001`, `N1002` | Entrada inválida o tipo de identificación desconocido. |
| `N2001`, `N2002` | Recurso no encontrado o referencia inactiva. |
| `N3001` | Acceso denegado por el contexto, permiso o delegación. |
| `N4001`, `N4002`, `N4003` | Duplicidad, conflicto de identidad o incompatibilidad de estado o referencia según la operación. |
| `23505`, `23503`, `23514`, `23502` | Violación de unicidad, clave foránea, restricción de comprobación u obligatoriedad. |
| `22001`, `22003` | Longitud o rango numérico excedidos. |

### Priorización de operaciones y catálogos (1.4)

Las [funciones del bloque 8](../../../database/postgresql/management.md) cubren las prioridades P1 y P2. Los catálogos anidados de `get_company_setup` se mantienen disponibles con `company.setup`.

| Prioridad | Área | Cobertura SQL | Permiso | Sesión requerida |
| --- | --- | --- | --- | --- |
| **P1 · Alta** | Catálogos públicos | `IDENTIFICATION` (persona natural, sin `CONSUMIDOR_FINAL`), `PROVINCE`, `CANTON` (por provincia), `TAXPAYER_TYPE` y `TAX_REGIME` (filtrado por `taxpayer_type_regime`) | Ninguno | **No** |
| **P1 · Alta** | Catálogos del ERP | `PERSON_TYPE` y `STATUS` | Ninguno | **Sí** (`PERSONAL` o `COMPANY`, datos confirmados) |
| **P1 · Alta** | Clientes | Listado paginado con búsqueda y detalle dentro de la empresa activa | `client.read` | **Sí** (`COMPANY`) |
| **P2 · Media** | Usuarios (locales) | Listado y detalle de miembros (`user_company` + `person` local + perfiles asignados), sin exponer otras empresas | `user.read` | **Sí** (`COMPANY`) |
| **P2 · Media** | Perfiles | Listado/detalle, creación y actualización de perfiles locales | `profile.read`, `profile.create`, `profile.update` | **Sí** (`COMPANY`) |
| **P2 · Media** | Permisos | Catálogo de permisos del ERP y asignación/retiro en un perfil con auditoría | `permission.read`, `permission.assign` | **Sí** (`COMPANY`) |
| **P2 · Media** | Empresa | Detalle completo de la empresa activa y edición posterior a la configuración inicial | `company.read`, `company.update` | **Sí** (`COMPANY`) |
| **Excluidas de empresa** | Cuenta global | `user.update` y `user.deactivate` no tendrán funciones de empresa | — | — |

`user.update` y `user.deactivate` no tendrán operaciones de empresa sobre la cuenta global. La administración local usa `user_company` y las correcciones de personas usan `person.update`.

## Risks / Trade-offs

- Una oferta vigente puede perder autorización. Revalidar al responsable y la delegación al aceptar, incluso si el perfil ofrecido es `ADMIN`.
- Dos operaciones simultáneas pueden disputar una invitación. Bloquear el registro y verificar la vigencia en la transición. Comprobar con dos conexiones que solo se confirma un resultado terminal.
- Una sesión no acredita por sí sola un permiso. Volver a comprobar la asignación efectiva para la empresa y el perfil de cada operación protegida.
- Los controles de [instalación](../../../database/README-bootstrap.md) esperan 39 archivos de tablas y 18 de funciones. Ante cambios del lote, actualizar el inventario y comprobarlo contra el catálogo real.

## Migration Plan

Instalación nueva en una base desechable de PostgreSQL 18. Mantener intacta `nicole_db`. Crear tablas e índices, cargar las tres semillas, instalar las funciones del 01 al 18 y aplicar los roles y permisos. Revertir el lote ante un fallo y corregir el origen. Comparar el catálogo con los scripts y repetir las pruebas indicadas en la sección 7 y la evidencia del bloque 8 de [tareas](tasks.md).
