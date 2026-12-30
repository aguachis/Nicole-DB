# Fase 6 · Contratos entre PostgreSQL, backend y frontend

## Context

La [propuesta](proposal.md) parte de la instalación nueva de PostgreSQL 18. La referencia son los [trece archivos de funciones](../../../database/postgresql/), el [orden de instalación](../../../database/README-bootstrap.md) y los [permisos de los servicios](../../../database/security/01-service-grants.sql). Los contratos históricos con `dbo`, `username`, empresa única y varios conjuntos de resultados pertenecen a otra instalación.

**Decisión vigente 12.1, opción B.** La cuenta es global. La persona, sus identificaciones y las correcciones son locales a una empresa. Esta decisión sustituye la identidad compartida de las preguntas anteriores. La sección 1 reúne las reglas funcionales. Las secciones 2, 3 y 5 describen propuestas de integración y la sección 4 recoge el SQL vigente. La [especificación](specs/integracion-postgresql/spec.md) define los casos de aceptación.

### Continuidad

**Estado al 29 de diciembre de 2026.** La instalación nueva aplica la opción B para la identidad local y la opción A para el superadministrador. Incluye las sesiones del bloque 6.1, el desbloqueo manual, la configuración inicial del bloque 6.2 y la corrección auditada de fichas locales (`person.update`, `update_person` y `person_audit`, tarea 3.3). Las nueve pruebas del propietario y la prueba de roles pasaron en un clúster temporal aislado de PostgreSQL 18. Se verificaron 33 tablas, 303 columnas, 76 índices, 24 triggers de aplicación y 38 funciones de servicio (24 permisos ERP). La base existente `nicole_db` quedó intacta. La verificación final de la sección 7 de [tareas](tasks.md#continuidad) se repetirá con el lote ampliado.

**Contratos vigentes.** Ver [autenticación](../../../database/postgresql/authentication.md) y [permisos de servicio](../../../database/security/01-service-grants.sql). El lote termina con el archivo 13 de [plataforma](../../../database/postgresql/13-platform.sql) antes de aplicar los permisos.

| Componente | Resultado comprobado |
| --- | --- |
| [Inicio](../../../database/postgresql/10-login.sql) y [apertura](../../../database/postgresql/11-sessions.sql) | `SELECT_PROFILE` acredita el inicio durante cinco minutos también con cero opciones. En ese caso `open_session` exige ambos UUID nulos y vuelve a comprobar la ausencia de perfiles. Una sesión anterior solo se sustituye al confirmar la apertura. |
| [Autorización](../../../database/postgresql/01-authorization.sql) y [sesiones](../../../database/tables/18-create-table-user-session.sql) | Una sesión por cuenta. El ERP exige `COMPANY`, el par activo exacto, datos personales confirmados y permiso vigente. `get_session_context` valida una vez y `get_session_credentials` queda dentro de autenticación. |
| Cambios de contexto y retiro | `switch_session` rota la credencial y conserva el vencimiento original de ocho horas. El límite de inactividad es de 30 minutos. `profile_withdrawn` impide reutilizar la credencial de un perfil retirado, incluso tras reasignarlo. El canje personal conserva la autenticación si sigue vigente. |
| [Confirmación](../../../database/postgresql/11-sessions.sql) | `confirm_account_data` libera `must_update` con o sin cambios. Solo modifica la cuenta. `create_user` marca la cuenta nueva para revisión. Al incorporar invitaciones conservar esa regla en la aceptación de un titular nuevo. |

**Prueba con dos conexiones.** La [prueba transaccional](../../../database/tests/security/session-transactions.sql) verificó la apertura revertida, el cambio confirmado, el rechazo de destino, la persistencia del intento fallido y el quinto fallo. El cambio quedó esperando el cierre concurrente y devolvió `SESSION_INVALID` al confirmarse el cierre. La segunda conexión comprobó que el intento de cambio no dejó sesión ni comprobante nuevos.

#### Bloque 6.2 · Desbloqueo y configuración verificados en PostgreSQL

El [registro](../../../database/postgresql/04-registration.sql) deja `company.setup_completed_at` nulo. [`get_session_context`](../../../database/postgresql/11-sessions.sql) devuelve `requires_setup` y filtra los permisos igual que el ERP. Mientras falte confirmar datos personales, la lista queda vacía. Después solo se habilita `company.setup` en el perfil que lo tenga hasta finalizar esa empresa.

| Tarea | Resultado en la instalación nueva |
| --- | --- |
| 3.4 y 6.8 (parcial) | La [prueba de plataforma](../../../database/tests/platform.sql) cubre el bloqueo inicial, la independencia del correo, los permisos globales, el desbloqueo y la conservación del responsable. Quedan pendientes las respuestas públicas de los seis casos. |
| 3.12 y 6.16 | Los [catálogos](../../../database/seeds/00-seed-base-catalogs.sql) cargan dos tipos, cuatro regímenes y seis pares. [Empresa](../../../database/tables/04-create-table-company.sql) exige referencias individuales y compuesta, cuatro respuestas explícitas al finalizar y tres números condicionales. Ver [integridad](../../../database/tests/schema-integrity.sql). |
| 3.13 | La [matriz](../../../database/tables/05-create-table-company-branch.sql) y la empresa admiten 500 caracteres. Los códigos conservan tres dígitos. La configuración comprueba el cantón y la provincia activos, los contactos y la zona. |
| 3.14 y 3.15 | [Funciones de configuración](../../../database/postgresql/12-company-setup.sql) disponibles para `nicole_api`. El borrador guarda la propuesta de identidad sin alterar fichas. La finalización confirma la matriz, punto, representante, dirección, responsable y fecha en una transacción. |
| 5.8 y 6.15 | Ver [contrato y ejemplo](../../../database/postgresql/company-setup.md), [pruebas de configuración](../../../database/tests/company-setup.sql) y [contexto](../../../database/tests/authentication.sql). La aplicación todavía debe integrar el formulario y las restricciones. |

**Siguiente paso, 3.4.** Integrar en el backend la verificación por correo, las respuestas privadas ante coincidencias y la recuperación de los seis casos de 1.3. Conectar la pantalla de empresas registradas con las dos funciones de plataforma. Para cambiar de representante o añadir el primer documento local, el contrato SQL compara el formulario con el tipo y número acreditados que entrega el servidor por separado. Falta definir cómo se obtiene esa acreditación. Mantener estos casos restringidos en la aplicación mientras no exista ese procedimiento. Los contratos HTTP y las pruebas de interfaz dependen de la [elección del backend](#proyecto-de-backend).

## Goals / Non-Goals

Separar la cuenta global, las fichas de cada empresa, las acciones personales y la autorización empresarial. Dar a cada pantalla una respuesta que permita continuar sin revelar cuentas o relaciones de terceros.

La opción B se aplica a la instalación nueva de PostgreSQL, con pruebas de aislamiento. Se conservan las decisiones sobre correo, invitaciones, perfiles y sesiones. Siguen fuera de alcance las migraciones, la modificación de bases existentes y la facturación electrónica. Se aplazan el procedimiento de soporte y las evidencias para situaciones excepcionales.

## Decisions

### 1. Acuerdos funcionales revisados

#### 1.1. Datos personales y configuración inicial

El registro propio de una empresa nueva solicita ocho datos. El formulario recoge tipo y número de identificación, nombres, apellidos, correo, contraseña, RUC y razón social. La confirmación de contraseña es local al formulario. El backend calcula el hash. El registro crea la empresa, la sucursal matriz, el punto de emisión, el perfil inicial y su asignación. El titular figura inicialmente como representante y administrador. El registro propio requiere verificación de correo y desbloqueo de la empresa antes de acceder a su configuración.

| Origen | Actualización personal | Configuración empresarial |
| --- | --- | --- |
| Registro propio de una cuenta nueva | `must_update = false`. Los datos se capturaron durante el registro. La posible existencia de un cliente en otra empresa es irrelevante. | La empresa nueva empieza pendiente y crea su propia ficha del representante. |
| Usuario nuevo invitado por un administrador | `must_update = true` hasta confirmar sus datos en el primer acceso. | Se respeta el estado de la empresa que invita. |
| Cuenta existente que crea otra empresa o acepta una invitación | Conserva su estado personal y contraseña. | Solo una empresa nueva inicia su propia configuración. |

**Datos personales.** `mustUpdate` procede de [app_user.must_update](../../../database/tables/07-create-table-app-user.sql). `requires_new_password` sigue un flujo independiente. Mientras esté pendiente la confirmación personal se puede consultar la sesión, revisar y confirmar datos propios, gestionar la contraseña y cerrar sesión. El backend impide operar en el ERP aunque el menú se abra por otra vía. La confirmación admite nombres, segundo nombre opcional y apellidos. Documento y correo de acceso tienen procesos separados. Confirmar sin cambios también libera el pendiente y evita una modificación ficticia de la persona.

**Personas por empresa (12.1).** Cada empresa mantiene su propia `person` y sus documentos en `person_identification`. Una ficha puede ser simultáneamente cliente, representante y miembro de la empresa. No se comparten los nombres legales ni se sincronizan cambios, incluso entre matriz y filial. El correo y los nombres personales de `app_user` pertenecen a la cuenta. La confirmación personal actualiza esa cuenta. Una corrección de la ficha local exigirá `person.update` y auditoría en `person_audit` con empresa, persona, actor, fecha y valores anteriores y nuevos. `client.update` se limita a la relación comercial. Conservar la [identidad histórica del comprador](../../specs/invoice-buyer-snapshot-contract/spec.md).

**Consulta y alta local (11.1).** El backend deriva la empresa de la sesión y consulta por tipo y documento normalizado. Si existe, reutiliza solo esa ficha compatible. Ante ausencia local de cédula o RUC consulta el servicio externo fuera de la transacción. Valida el resultado, el documento solicitado, el tipo de persona y los campos obligatorios. Para cédula usa `identification` y `name`, para RUC usa `ruc` y `businessName`. El nombre completo no se separa por posiciones. Si faltan componentes requeridos se completan en el formulario. Cuando el servicio no devuelve resultados se permite captura manual. Un error de autorización, un documento incompatible o una posible coincidencia local no autorizan una segunda ficha. El servicio externo aporta datos y no concede acceso ni acredita representación.

La escritura autorizada vuelve a resolver el documento bajo bloqueo local. Guarda los datos válidos en `person` y `person_identification` sin archivar la respuesta completa. El alta comercial conserva aparte dirección, teléfono y correo confirmados por la empresa. El SQL actual admite resolver y crear al registrar al cliente. La integración externa y la persistencia independiente del alta comercial quedan para el backend y su contrato de escritura.

**Teléfonos.** El esquema actual separa el teléfono opcional de la cuenta, el contacto obligatorio de cada cliente por empresa y el teléfono de sucursal. [Person](../../../database/tables/03-create-table-person.sql) carece de teléfono. Ninguno de los contactos comerciales alimenta la cuenta. El registro inicial y la confirmación de identidad funcionan sin teléfono. Autenticación y recuperación siguen usando el correo.

**Empresa.** El esquema incluye `company.setup_completed_at`. Un valor nulo implica `requiresSetup = true` para esa empresa. Si coinciden ambos pendientes se atiende primero la identidad personal. Al abrir o restaurar el contexto de la empresa pendiente, el responsable autorizado debe completar un solo formulario con datos precargados del representante, información general, tributaria y del establecimiento matriz. El acceso operativo permanece restringido hasta guardar correctamente la configuración y su fecha. Si se interrumpe el proceso, el siguiente ingreso lo retoma. El estado es común a los administradores de esa empresa y deja intactas las demás.

El registro usa inicialmente el correo de la cuenta para empresa y matriz. Los contactos empresariales pueden modificarse por separado. Se captura una dirección y se copia inicialmente a `company.main_address` y a `company_branch.address` de la matriz. Las ediciones posteriores son independientes. Identificar la [matriz](../../../database/docs/db/entities/company.md) mediante `is_main`, incluso si cambia el nombre o el código. El esquema actual exige una única matriz activa al confirmar la transacción. Los códigos de establecimiento y punto de emisión iniciales tienen por defecto `001`.

#### 1.2. Espacio personal y contexto empresarial

El espacio personal pertenece a la cuenta. Permite consultar o actualizar datos propios autorizados, gestionar la contraseña, ver las empresas disponibles, registrar otra empresa y responder invitaciones. El usuario puede volver a él desde el ERP. Una cuenta habilitada que perdió todos sus accesos empresariales conserva esas funciones una vez autenticada. La falta de perfiles se distingue de una cuenta bloqueada, inactiva o sin verificar.

| Situación después de autenticar | Destino acordado |
| --- | --- |
| Ningún par empresa/perfil disponible | Espacio personal con lista vacía, registro de empresa e invitaciones. Sin permisos empresariales ni empresa ficticia. |
| Un solo par elegible | Apertura automática del contexto empresarial, sujeta a los pendientes de la sección 1.1. |
| Varios pares elegibles | Mostrar el selector inicial de empresa y perfil. Dos perfiles en una misma empresa cuentan como dos opciones. La selección pendiente no sustituye la sesión previa. |
| Perfil activo con cero permisos efectivos | Conservar la sesión y `permissions = []`. Mostrar pantalla informativa, permitir consulta de permisos, acciones personales, cambio a otro contexto disponible y cierre. Bloquear módulos del ERP. |

Cada cuenta mantiene una sola sesión vigente entre todos los contextos y dispositivos. El cambio de empresa o perfil requiere contraseña. Un intento fallido preserva la sesión anterior si sigue válida. Cada operación empresarial comprueba la asignación vigente y los permisos del perfil elegido. Los permisos de otros perfiles no se acumulan.

#### 1.3. Coincidencias, segunda empresa y recuperación

La entrada ofrece «Soy nuevo en Nicole» y «Ya tengo una cuenta». Se recomienda un correo personal de acceso permanente. Para una solicitud pública válida, el mensaje es uniforme ante altas y coincidencias. El usuario recibe orientación para revisar su correo, verificar lo escrito, iniciar sesión, recuperar acceso o contactar a soporte. Se evita confirmar qué correo, identificación o RUC existe. Los resultados internos guían el proceso.

| Caso | Tratamiento acordado |
| --- | --- |
| 3.1. Persona ya registrada como cliente en otra empresa | Crear una ficha independiente en la nueva empresa. El formulario público nunca consulta las fichas de otros negocios. No exigir videollamada por la coincidencia ni otorgar acceso a las demás empresas. |
| 3.2. Correo de cuenta existente | Orientar mediante el correo registrado para iniciar sesión y continuar. Conservar la cuenta y la clave originales. |
| 3.3. Otro correo libre | Admitir una cuenta independiente, sin buscar al titular en todas las empresas por documento. Recuperar una cuenta anterior requiere su correo original o soporte autorizado, sin trasladar sus accesos. |
| 3.4. Correo ocupado por otra persona | Conservar la cuenta existente. Pedir al solicitante que revise los datos por un canal privado. El administrador local no puede sustituir un correo de acceso ajeno. |
| 3.5. RUC ya registrado | Una empresa por RUC. Tras autenticarse, ingresar si se tiene acceso o solicitar vinculación mediante invitación autorizada. Sin administrador disponible, soporte de Nicole verifica la representación antes de recuperar el control y conserva la empresa, documentos e historial. Un establecimiento adicional es una sucursal. Cambiar de representante es un trámite independiente del creador y del administrador. |
| 3.6. Otra empresa con RUC nuevo | Desde su espacio personal, cualquier cuenta habilitada y verificada puede aportar RUC y razón social, incluso sin perfiles. Conservar cuenta y accesos. Crear una nueva ficha local para el titular y su vínculo inicial en la empresa nueva, sin importar documentos anteriores. |

**Desbloqueo manual de empresas registradas (3.4).** Toda empresa nueva, incluida una adicional, queda registrada y bloqueada. Tras confirmar el alta de una cuenta nueva se envía el enlace de verificación. Verificar el correo habilita las acciones personales que correspondan y conserva el bloqueo de la empresa. Las demás empresas mantienen sus propios accesos.

El superadministrador de Nicole inicia sesión en la plataforma, consulta la lista de empresas registradas y usa la acción «Desbloquear» en la empresa seleccionada una vez que ha verificado la representación legal. El perfil empresarial `ADMIN` carece de esta facultad global. El desbloqueo solo afecta a la empresa elegida. La solicitud, carga y revisión de documentación dentro de Nicole se reservan para un módulo posterior.

**Superadministrador de Nicole, opción A.** Se reutilizan `app_user`, la autenticación normal y la sesión `PERSONAL` con datos confirmados. El propietario asigna expresamente `SUPERADMIN`. Sus permisos son independientes de los perfiles del ERP. Una cuenta vinculada a la empresa requiere la intervención de otro superadministrador para desbloquearla. La primera aprobación conserva el actor y la fecha en `company_approval`. Su ausencia mantiene el bloqueo independientemente de `company.status` y `setup_completed_at`. Ver [aprovisionamiento y contrato de plataforma](../../../database/postgresql/platform.md).

Mientras siga bloqueada, la empresa queda fuera de los destinos elegibles del ERP, incluido el formulario inicial. El desbloqueo conserva la verificación de correo como requisito de la cuenta y deja `setup_completed_at` nulo. Con acceso vigente, el responsable atiende primero `must_update` si corresponde y después completa la configuración de 1.10.

#### 1.4. Invitaciones y consentimiento

Toda incorporación de otra persona a una empresa requiere invitación y aceptación explícita. El registro de una empresa propia crea la asignación inicial del titular. El administrador usa un formulario común con identificación, nombres, correo y perfil de destino. Ante una solicitud válida recibe una respuesta uniforme y desconoce si el destinatario tiene cuenta o pertenece a otras empresas.

1. Registrar la invitación en la entidad acordada `company_invitation` y enviarla por correo. Informar al destinatario la empresa y el perfil ofrecido. Una invitación pendiente o la mera apertura del enlace nunca conceden acceso.
2. **Cuenta nueva.** El destinatario acepta, verifica su correo, establece su propia contraseña y confirma su información personal antes de operar. El administrador no elige ni recibe una contraseña temporal.
3. **Cuenta existente.** Si el correo identifica una cuenta del destinatario, mostrar también la invitación en el espacio personal de esa cuenta. El destinatario autenticado puede aceptarla o rechazarla. Mantener la contraseña, los datos personales y los accesos anteriores. Una actualización personal solo procede si ya estaba pendiente.
4. Antes de conceder acceso, comprobar vigencia, identidad del destinatario, autorización y perfil de destino. Registrar la aceptación y su evidencia junto con la vinculación en `user_company` y la asignación en `user_profile` de forma atómica. Si falla, evitar accesos parciales. Aceptar no cambia la empresa activa. Un rechazo registrado deja intactos los accesos y la empresa puede conocer el resultado de su invitación.

#### 1.5. Invitaciones y plazos (5.1 a 5.5)

La empresa y la ficha local del destinatario determinan la invitación pendiente, con independencia del administrador, perfil y correo. Una segunda solicitud, incluso simultánea, deja intacta la oferta. Mostrar al operador autorizado de esa empresa las acciones de reenviar, modificar el perfil o cancelar. Otra empresa puede invitar a la misma persona independientemente.

| Acción | Resultado en `company_invitation` |
| --- | --- |
| Crear | Una invitación `PENDING` por empresa y persona, vigente siete días desde el envío. Informar a la cuenta correcta sin exponer sus otras relaciones. |
| Reenviar o modificar el perfil | Solo si sigue pendiente y vigente. Conservar registro e historial, emitir un enlace nuevo, invalidar el anterior y contar siete días desde el nuevo envío. |
| Cancelar | Cualquier usuario con autorización vigente de esa empresa puede cancelar una pendiente, incluso si la creó otro. Pasar a `CANCELLED`, invalidar el enlace de inmediato y retirarla de la lista personal de pendientes. |
| Aceptar o rechazar | El destinatario decide expresamente. `ACCEPTED` acredita la concesión atómica de 1.4. `REJECTED` deja los accesos intactos. Una aceptación ya confirmada requiere revocación para retirar el acceso. |
| Vencer | Al alcanzar el vencimiento, `EXPIRED` impide aceptar o reenviar, aunque todavía no se haya actualizado la pantalla. |

Registrar actor, acción y fecha, incluido el perfil de quien autorizó cada oferta. La invitación debe identificar empresa, destinatario, perfil ofrecido, usuario y perfil de origen, creación, vencimiento y estado. Distinguir al creador del responsable vigente al revalidar. Conservar su historial. Una oferta rechazada, vencida o cancelada solo admite una nueva invitación por iniciativa explícita de un operador autorizado, con otro registro, enlace y siete días. Resolver en la misma transacción las operaciones que compiten por la misma oferta para evitar dos efectos incompatibles.

#### 1.6. Persona, cuentas y discrepancias de invitación (6 y 9.1)

Cada correo de acceso normalizado identifica una cuenta global. Una cuenta puede tener acceso a varias empresas con el mismo `user_id`. Cada vínculo usa una ficha de esa empresa y admite varios perfiles. Dos correos corresponden a cuentas independientes, con autenticación, recuperación, sesiones y permisos separados. El documento de un cliente nunca identifica por sí solo una cuenta de Nicole.

| Caso al invitar | Decisión |
| --- | --- |
| El correo ya tiene cuenta | Notificar al titular de esa cuenta. Confirmar destinatario y aceptación antes de asociar la ficha local. No consultar sus fichas de otras empresas. |
| Correo libre | El destinatario acepta, verifica su correo y crea su cuenta. Resolver la ficha de la empresa que invita, sin sobrescribirla. |
| El vínculo local o la comprobación de titularidad contradicen los datos de la invitación | Detener la vinculación y pedir corrección sin identificar a otro titular. Nunca reasignar el buzón ni sustituir una ficha existente. |
| Persona local con vínculo activo, incluso sin perfiles o con bloqueo local | Impedir una segunda vinculación aunque cambie el correo. Gestionar los perfiles de la cuenta vinculada o tramitar por separado el cambio de correo. |

**Integridad aplicada.** `app_user` carece de `person_id`. La clave única `(user_id, company_id)` de `user_company` conserva el vínculo al revocarlo. La FK `(company_id, person_id)` garantiza su pertenencia. El índice único parcial `uq_user_company_active_person` sobre `(company_id, person_id)` con `status = 'A'` impide dos cuentas activas incluso al reactivar. Un bloqueo no libera la ficha. Las identificaciones son únicas por empresa, tipo y valor normalizado. El bloqueo transaccional de cédula/RUC incluye la empresa. El representante y la identificación de facturación también se validan por claves compuestas de la misma empresa.

#### 1.7. Asignaciones y delegación (7.1 a 7.4.2)

| Operación | Regla acordada |
| --- | --- |
| Añadir un perfil a un miembro activo de la misma empresa | Actor distinto del destinatario, permiso efectivo `profile.assign` y delegación expresa al perfil de destino activo. Asignación directa, sin nueva aceptación. Auditar el cambio y notificar por correo y dentro de Nicole. El selector añade la opción sin modificar la sesión ni sumar permisos al perfil actual. |
| Administrar `profile_delegation` | La matriz de cada empresa relaciona el perfil que asigna con los perfiles que puede ofrecer. Requiere `profile.delegation.manage`, incluido en el administrador inicial. Los perfiles nuevos parten sin delegaciones. Auditar cambios e impedir que el actor amplíe sus propias facultades. |
| Invitar, reenviar o cambiar el perfil ofrecido | Aplicar la misma matriz que en la asignación directa, junto con los permisos de la operación. Comprobar siempre el perfil activo del actor en la empresa. La delegación permite asignar, por ejemplo, Contador sin obtener sus permisos contables. |
| Aceptar | Revalidar empresa, destinatario, perfil ofrecido y autorización del último responsable de la oferta. Comprobar su cuenta, vínculo, perfil de origen, permisos y delegación actuales, aunque esté desconectado. Conservar la identidad del creador original. |

Si el responsable pierde acceso, perfil o delegación, la oferta sigue `PENDING` con el vencimiento original. Impedir la aceptación mientras falte autorización y pedir al destinatario que contacte con la empresa sin revelar la causa interna. Otro responsable autorizado puede revisar y reenviar bajo su propia responsabilidad, con enlace y vigencia renovados. Conservar la trazabilidad de ambos. Retirar una delegación no revoca los perfiles que ya se concedieron.

#### 1.8. Retiro de perfiles, bloqueo y reincorporación (8.1 a 8.4)

| Operación | Vínculo local y perfiles | Efecto sobre la sesión y el retorno |
| --- | --- | --- |
| Retirar un perfil | Inactivar solo la asignación elegida y auditar. Aun sin perfiles, `user_company.status = 'A'`. El vínculo permite asignar de nuevo sin invitación. | Al retirar el perfil en uso, impedir de inmediato toda operación con él, descartar el contexto y avisar al titular. Conservar la autenticación en `PERSONAL`. Entrar a otro perfil exige contraseña. Retirar un perfil distinto deja la sesión actual intacta. |
| Bloquear temporalmente | `user_company.is_blocked = true`. Conservar las asignaciones y permitir retiros durante el bloqueo. Registrar actor, fecha y motivo. | Interrumpir de inmediato el acceso empresarial afectado. Al desbloquear, ofrecer solo los perfiles aún vigentes, sin nueva invitación. |
| Desvincular expresamente | `user_company.status = 'I'` e inactivación de todas las asignaciones locales. Conservar la cuenta e historial, con motivo y auditoría. | Invalidar el acceso empresarial local. La reincorporación exige una nueva invitación aceptada. Reutilizar persona, cuenta y vínculo cuando corresponda, habilitar solo el perfil ofrecido y auditar. La sesión revocada sigue inválida. |

Ninguna de estas acciones modifica accesos en otras empresas. Un vínculo sin perfiles impide operar en esa empresa. El titular aún puede usar el espacio personal y los demás pares elegibles de su cuenta.

#### 1.9. Ámbitos, credenciales y pestañas (9.2 a 9.5)

Una única tabla `user_session` con el campo obligatorio `session_scope` permite mantener una sola sesión vigente por `user_id` entre dispositivos. Otras cuentas de la misma persona tienen sesiones independientes. PostgreSQL exige exactamente una de estas formas.

| `session_scope` | `company_id` y `profile_id` | Acceso |
| --- | --- | --- |
| `PERSONAL` | Ambos nulos | Acciones de la cuenta, sin permisos del ERP. |
| `COMPANY` | Ambos presentes, par vigente de la cuenta en la misma empresa | Solo los permisos efectivos del perfil activo, sujetos a los pendientes personales y empresariales. |

En el inicio recién autenticado se aplica 1.2. La primera selección válida consume el comprobante sin repetir la contraseña. Desde `COMPANY` se vuelve a `PERSONAL` sin pedirla. Desde una sesión personal ya abierta se exige contraseña para entrar al ERP, incluso para volver al último par. También se exige para cambiar de empresa o perfil. Las acciones personales sensibles conservan sus propias comprobaciones.

En cada transición exitosa, auditar, rotar la credencial, invalidar la anterior y conservar el vencimiento absoluto del inicio original. Actualizar el contexto y los permisos. Una transición fallida conserva la sesión de origen si sigue válida, respetando los límites de intentos y bloqueos.

**Varias pestañas.** Al cambiar de ámbito, empresa o perfil, bloquear las pestañas que muestran el contexto anterior. Advertir de cambios sin guardar y solicitar una actualización explícita. Nunca trasladar formularios entre contextos. Antes de escribir, el backend compara el contexto esperado de la pantalla con la sesión vigente y rechaza diferencias sin modificar datos. El contexto esperado solo detecta discrepancias. La sesión validada y los permisos efectivos determinan la autorización.

#### 1.10. Configuración inicial de empresa (10.1 a 10.8)

**Un formulario por empresa.** Una vez desbloqueada la empresa, el permiso efectivo `company.setup` permite consultar, guardar y finalizar la configuración mientras `company.setup_completed_at IS NULL`. Lo recibe el administrador inicial. Después rigen `company.update` y las autorizaciones adicionales aplicables. El creador, el representante legal y el administrador tienen responsabilidades independientes.

| Sección | Datos y validaciones al finalizar |
| --- | --- |
| 10.1. Empresa | RUC precargado, obligatorio y bloqueado. Su corrección se tramita por separado. Razón social precargada, obligatoria y editable. Nombre comercial opcional. Dirección principal obligatoria. Correo empresarial obligatorio, editable y precargado desde la cuenta, sin alterar el inicio de sesión. |
| 10.2. Representante | Confirmar al titular inicial o identificar a otra persona previa acreditación de identidad y representación. Requerir tipo y número de identificación, primer nombre y apellidos. Segundo nombre opcional. Reutilizar la ficha de esta empresa o registrar una nueva. Completar el documento local si el alta adicional solo aportó RUC y razón social. El representante es obligatorio, puede carecer de cuenta y nunca obtiene acceso por el cargo. El creador conserva su administración inicial. Todo cambio posterior requiere autorización y auditoría. |
| 10.4.1. Matriz | Nombre obligatorio y editable, inicialmente «Matriz». Provincia obligatoria y cantón activo de esa provincia. Guardar solo `canton_code` y obtener la provincia del [catálogo](../../../database/tables/03-create-table-canton.sql). Teléfono propio obligatorio y correo obligatorio editable precargado del empresarial. Mostrar la dirección de la empresa sin otra captura. Homologar ambas direcciones a 500 caracteres y copiar la dirección una sola vez al finalizar. Mantener `is_main` interno. |
| 10.4.2. Establecimiento y punto de emisión | Precargar `001` y `001`, permitir su edición inicial y conservar ceros con `varchar(3)` y validación de tres dígitos exactos. El código de establecimiento es único en la empresa y el del punto es único en el establecimiento. Una vez usados los códigos en comprobantes emitidos, impedir su modificación directa. Nombre del punto obligatorio, inicialmente «Punto de emisión principal», editable después. |
| 10.5.1. Configuración regional | Moneda `USD` e idioma `es` precargados y de solo lectura. Permitir `America/Guayaquil` por defecto o `Pacific/Galapagos`. Almacenar instantes en `timestamptz` y mostrarlos en la zona de la empresa. |

**10.3. Información tributaria.** La obligatoriedad de estos nueve campos es una regla funcional de Nicole. Mantener la actualización posterior autorizada y auditada.

| Campo | Regla |
| --- | --- |
| 1. Tipo de contribuyente | Selección obligatoria en `taxpayer_type`, independiente de `person_type` y del representante. |
| 2. Régimen tributario | Selección obligatoria en `tax_regime` conforme al certificado del RUC y a la compatibilidad con el tipo. |
| 3. Obligado a llevar contabilidad | Respuesta sí/no explícita. El valor inicial de `is_accounting_required` no acredita la respuesta. |
| 4 y 5. Contribuyente especial y resolución | Respuesta sí/no explícita. Requerir el número de resolución solo al responder sí. |
| 6 y 7. Agente de retención y resolución | Respuesta sí/no independiente. Requerir su propio número de resolución solo al responder sí. |
| 8 y 9. Artesano calificado y calificación | Respuesta sí/no explícita. Requerir el número de calificación solo al responder sí. |

Ocultar los números que no correspondan y persistirlos como `NULL`. El [SRI distingue las dos calificaciones tributarias](https://www.sri.gob.ec/web/intersri/normativa-para-agentes-de-retencion-y-contribuyentes-especiales). Para los catálogos, usar los siguientes códigos internos y las seis combinaciones iniciales de la [guía de actualización del RUC, página 26](https://www.sri.gob.ec/o/sri-portlet-biblioteca-alfresco-internet/descargar/960ce2a0-c184-4b6a-a66c-1aa41b43377c/Gu%C3%ADa%20para%20el%20contribuyente-Actualizaci%C3%B3n%20de%20RUC%20en%20l%C3%ADnea.pdf#page=26).

| Régimen | Código | Persona natural (`N`) | Sociedad (`S`) |
| --- | --- | --- | --- |
| Régimen general | `GENERAL` | Sí | Sí |
| RIMPE Negocio Popular | `RIMPE_NP` | Sí | No |
| RIMPE Emprendedor | `RIMPE_EM` | Sí | Sí |
| Régimen simplificado de sociedades | `SIMPLIFIED` | No | Sí |

`taxpayer_type` usa `taxpayer_type_id char(1)` como clave, nombre, descripción, estado y fechas de creación y actualización. `tax_regime` identifica cada régimen con una clave propia y un código único. `taxpayer_type_regime` relaciona los pares admitidos, de modo que el selector se filtre por tipo y una FK compuesta en `company` impida guardar combinaciones incompatibles.

**10.4.3. Facturación posterior.** Configurar los secuenciales por empresa, establecimiento, punto, tipo de comprobante y ambiente al habilitar facturación electrónica. También se difieren firma, contraseña del certificado y ambiente de emisión (`TEST` inicialmente). Ninguno condiciona la finalización general. La fase futura deberá prever continuidad de numeración, documentos pendientes del sistema anterior y concurrencia.

**10.6 a 10.8. Acciones y persistencia**

- Atender antes `must_update`. Mientras falte la configuración, mantener las acciones personales autorizadas, gestión de contraseña, invitaciones recibidas, registro de otras empresas, cambio a empresas disponibles y cierre. Restringir únicamente la empresa pendiente en frontend, backend y PostgreSQL. Impedir altas de clientes, invitaciones salientes, administración de perfiles y permisos, otras sucursales, inventario, facturación y contabilidad.
- **Guardar borrador** es manual. Validar el formato de lo aportado y admitir faltantes. El borrador pertenece a la empresa. Otro responsable con `company.setup` puede retomarlo. Mantener `setup_completed_at` nulo y el bloqueo operativo.
- **Finalizar configuración** exige datos completos, integridad y autorización vigente. Confirmar en una transacción los datos, la matriz, el punto, el responsable y la fecha. Un error conserva el pendiente y el último borrador guardado. Tras el éxito, `requiresSetup = false` para toda la empresa. Solo se habilitan las operaciones del perfil activo. `company.setup` deja de servir para ese formulario.

#### 1.11. Responsabilidades y transporte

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
| `POST /api/auth/register` | `email`, `password`, `companyIdentification`, `businessName`, `typeCode`, `identification`, `firstName` y `lastName`. Los códigos iniciales se completan en el servidor. | Se propone `202 REQUEST_ACCEPTED` sin sesión, con la misma orientación pública ante coincidencias. Aplicar la sección 1.3 y solicitar verificación tras confirmar un alta nueva. |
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
| `SELECT_PROFILE` | `200` con `status = SELECT_PROFILE` y opciones si hay varios pares, o `status = AUTHENTICATED` tras confirmar una apertura automática | Sin pares, abrir `PERSONAL` con ambos UUID nulos. Con un par, abrir `COMPANY`. Con varios, esperar la elección. El comprobante vence en cinco minutos. |

Cada elemento de `options` contiene `companyId`, `businessName`, `profileId` y `profileName`. Contar pares, incluso cuando dos perfiles pertenezcan a la misma empresa. Al abrir un contexto empresarial, `open_session` comprueba el par una vez más. Solo se responde `AUTHENTICATED` tras confirmar la apertura correspondiente. El frontend pide entonces `/me`. La apertura sustituye la sesión anterior de la misma cuenta en cualquier empresa o dispositivo y cancela los demás comprobantes de selección y cambio pendientes.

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

**Correo y recuperación.** Tras confirmar el registro propio, el backend solicita el enlace con `nicole_auth`. Las invitaciones se rigen por las secciones 1.4 a 1.7 y tienen una vigencia propia de siete días. Envía el mensaje después de confirmar la emisión y solo a la dirección que retorna la función. Un fallo de envío deja disponible el reenvío y no requiere repetir el alta. El enlace más reciente de cada finalidad sustituye al anterior. La verificación dura 24 horas y la recuperación 15 minutos. Ambas solicitudes conservan el mismo estado y cuerpo cuando la cuenta no existe, con tiempos comparables y límites de reintentos según [OWASP](https://cheatsheetseries.owasp.org/cheatsheets/Forgot_Password_Cheat_Sheet.html).

### 3. Contexto de sesión y cambio de empresa

El contexto debe distinguir la cuenta personal de la empresa activa. En ambos casos se devuelve la identidad de la cuenta, el vencimiento y `mustUpdate`. En el ámbito personal no hay empresa ni perfil activos y la lista de permisos empresariales está vacía. En el empresarial se incluyen identificadores, nombres, permisos efectivos y el estado de configuración de la empresa. El formato siguiente es ilustrativo. El discriminador de PostgreSQL es `session_scope`. El ejemplo conserva `sessionType` como nombre provisional del campo en JSON.

**Ejemplo personal de `GET /api/auth/me`**

```json
{
  "sessionType": "PERSONAL",
  "user": { "id": "018f1085-b100-7000-8000-000000000001", "displayName": "Ana Paz" },
  "company": null,
  "profile": null,
  "permissions": [],
  "platformPermissions": [],
  "expiresAt": "2026-12-28T21:00:00.000Z",
  "mustUpdate": false
}
```

**Ejemplo empresarial de `GET /api/auth/me`**

```json
{
  "sessionType": "COMPANY",
  "user": { "id": "018f1085-b100-7000-8000-000000000001", "displayName": "Ana Paz" },
  "company": { "id": "018f1085-b100-7000-8000-000000000002", "businessName": "Empresa Andina", "requiresSetup": false },
  "profile": { "id": "018f1085-b100-7000-8000-000000000003", "name": "Ventas" },
  "permissions": ["client.create", "client.read"],
  "platformPermissions": [],
  "expiresAt": "2026-12-28T21:00:00.000Z",
  "mustUpdate": false
}
```

**Consultas de `nicole_auth` instaladas en el bloque 6.1**

| Función | Resultado interno | Motivo |
| --- | --- | --- |
| `get_session_context(p_session_hash bytea)` | Cero o una fila con `user_id uuid`, `session_scope text`, `display_name text`, `company_id uuid`, `business_name text`, `profile_id uuid`, `profile_name text`, `expires_at timestamptz`, `must_update boolean`, `requires_setup boolean`, `permissions text[]` y `platform_permissions text[]`. Este último solo devuelve permisos en `PERSONAL` con datos confirmados. En ámbito personal, empresa, perfil, sus nombres y el pendiente empresarial se devuelven nulos. | `validate_session` ya actualiza la actividad. Reutilizarla una sola vez dentro de esta consulta permite reservar la validación ligera para las demás solicitudes. |
| `get_session_credentials(p_session_hash bytea)` | Cero o una fila con `user_id uuid`, `credential_version uuid` y `password_hash text`, exclusivamente para el verificador. | `get_login_credentials` requiere correo. Resolver la cuenta de la sesión vigente permite pedir solo la contraseña al cambiar de contexto o realizar un cambio voluntario de clave. |

Para `/me` se propone formar `displayName` con los nombres de `app_user` en ambos ámbitos. En el contexto empresarial agregar `company.business_name` y `profile.name`. Obtener los códigos activos de `profile_permission` y `permission` para el perfil de la empresa validada. Ordenarlos sin duplicados. Un perfil vigente sin permisos devuelve `[]`. Comprobar cada código por separado exigiría conocer de antemano el catálogo y multiplicaría las llamadas. Los permisos que recibe el navegador solo orientan la interfaz. Las funciones de negocio vuelven a autorizar al actor.

Mantener ambas funciones con los mismos límites de [seguridad de los servicios](../../../database/security/README.md), `SECURITY DEFINER`, referencias calificadas, `search_path = pg_catalog, pg_temp` y retiro de ejecución pública dentro del lote de instalación. La credencial de sesión nunca aparece en la salida. El rol de API tampoco recibe acceso a las credenciales.

**Regreso al espacio personal**

La ruta HTTP específica está por definir. `switch_session` con las huellas de origen y destino sustituye una sesión empresarial por una personal sin contraseña. Si la validación queda sin filas después de retirar el perfil, intentar el canje antes de descartar la cookie. Confirmar el retorno automático solo con `PROFILE_WITHDRAWN` y avisar al titular. La caducidad, el cierre o la revocación de la sesión impiden el canje.

**Entrada al ERP y cambio de empresa o perfil con contraseña**

1. Validar la sesión y obtener las opciones de `list_session_profiles` para ese usuario. El destino se describe mediante el par de UUID elegido. Mostrar nombres de empresa y perfil antes de solicitar la contraseña.
2. Al confirmar, obtener las credenciales de la sesión vigente y comparar la contraseña en el backend. Si la sesión ya no es válida, responder `401 SESSION_INVALID`.
3. Llamar a `switch_session` con origen, huella nueva, par de destino, versión comprobada, resultado del verificador y huella de selección. La función bloquea la cuenta y revalida el origen. Solo la cuenta de la sesión puede aportar la comprobación. La función llama internamente a `finish_login` una vez. Confirmar `DENIED` para conservar el intento y responder `401 AUTH_LOGIN_INVALID_CREDENTIALS`.
4. La función consume el comprobante y hereda `expires_at` al rotar. Ante `SESSION_INVALID` o `CONTEXT_UNAVAILABLE` revertir la transacción. Resolver el primero según el retorno por retiro o responder `401 SESSION_INVALID`. Para el segundo responder `409 CONTEXT_UNAVAILABLE` y conservar la sesión anterior válida.
5. Confirmar la transición y su auditoría `CONTEXT_CHANGED`, reemplazar la cookie, descartar la información del contexto anterior y cargar `/me`. Renovar la credencial impide seguir usando la anterior después del cambio de perfil. La [guía sobre sesiones de OWASP](https://cheatsheetseries.owasp.org/cheatsheets/Session_Management_Cheat_Sheet.html#renew-the-session-id-after-any-privilege-level-change) recomienda esta renovación.

Para un cambio voluntario de contraseña, comprobar la clave actual para la misma cuenta y usar `finish_login` con `p_for_password_change = true`. El resultado habilitante es `PASSWORD_CHANGE`. Una selección de perfil nunca habilita un cambio de clave.

### 4. Inventario SQL vigente

**Diferencias con los acuerdos.** Las firmas siguientes describen la instalación actual. Deben revisarse antes de usarlas como contratos finales.

| Área | Situación actual y cambio necesario |
| --- | --- |
| Sesiones | [Inicio](../../../database/postgresql/10-login.sql) y [sesiones](../../../database/postgresql/11-sessions.sql) admiten `PERSONAL` y `COMPANY` con una sola sesión por cuenta. Queda la integración en las aplicaciones. |
| Cuentas | [Cuenta global](../../../database/tables/07-create-table-app-user.sql) con nombres y correo propios. [Vínculo local](../../../database/tables/07-create-table-user-company.sql) con una persona de la misma empresa. Ver [pruebas de integridad](../../../database/tests/schema-integrity.sql). |
| Perfiles y baja | La comprobación actual de permisos corporativos no implementa la matriz de 1.7. Adaptar la asignación individual, la revocación y los avisos al titular. |
| Datos de empresa | El [esquema](../../../database/tables/04-create-table-company.sql) incluye los tres catálogos tributarios y las reglas de 1.10. La [matriz](../../../database/tables/05-create-table-company-branch.sql) admite 500 caracteres y ambos códigos requieren tres dígitos. |
| Registro y configuración | El registro crea la empresa con `setup_completed_at` nulo, su ficha y su vínculo en una transacción. La empresa queda fuera de los perfiles disponibles hasta que el superadministrador de Nicole la desbloquee desde el listado. |
| Correcciones por empresa | Implementadas `person.update`, `public.update_person` y `person_audit` (tarea 3.3). El permiso de cliente mantiene alcance comercial. |
| Invitaciones | Hoy `create_user` recibe el hash y asigna el perfil inmediatamente. `assign_company_access` recibe `identity_confirmed`. El flujo acordado requiere `company_invitation` y evidencia de aceptación antes de habilitar el acceso. Revisar las dos vías para impedir que omitan el consentimiento. |

El [script de permisos](../../../database/security/01-service-grants.sql) y la [prueba de roles](../../../database/tests/security/roles.sql) enumeran las mismas 38 funciones ejecutables. La función adicional `public.record_unknown_login_failure` queda reservada al flujo interno de `finish_login`.

En las tablas siguientes se omite el prefijo `p_` de los parámetros. Salvo que se indique otro tipo, los identificadores de entidades son `uuid`, las huellas de tokens y sesiones son `bytea`, los indicadores son `boolean` y los demás campos de entrada son `text`. El signo `?` indica un argumento opcional. El contexto del actor comprende `user_id`, `company_id` y `profile_id` en ese orden, siempre tomados de la sesión validada. Los identificadores de destino son parámetros independientes.

#### Registro · 2 funciones de `nicole_registration`

[Registro de cuentas y empresas](../../../database/postgresql/04-registration.sql). Ambas altas crean empresa, sucursal, punto de emisión, perfil inicial, permisos y asignación de manera atómica. Devuelven una fila con `company_id`, `company_branch_id`, `company_emission_point_id`, `person_id`, `user_id` y `profile_id`.

| Función | Entradas | Condiciones |
| --- | --- | --- |
| `register_company` | `company_identification, business_name, email, password_hash, type_code, identification, first_name, last_name, middle_name?, establishment_code?, emission_point_code?` | Cuenta nueva y ficha de persona natural propia de la empresa nueva. Correo normalizado y pendiente de verificación. El backend calcula el hash. |
| `register_company_for_user` | `user_id, company_identification, business_name, establishment_code?, emission_point_code?, type_code?, identification?` | Reutiliza la cuenta verificada. Crea una ficha nueva con sus nombres. El par de identificación es opcional y local. La empresa se crea independiente. |

RUC de 13 dígitos tras quitar espacios, puntos y guiones. Códigos de establecimiento y emisión con valor predeterminado `001`. El perfil inicial `ADMIN` recibe los códigos activos de una lista explícita de 19, incluido `company.setup`. Los cuatro permisos corporativos requieren asignación expresa. No se concede acceso por el nombre del perfil.

#### Autenticación · 15 funciones de `nicole_auth`

Fuentes de las firmas y efectos en [autorización](../../../database/postgresql/01-authorization.sql), [tokens](../../../database/postgresql/09-account-tokens.sql), [inicio](../../../database/postgresql/10-login.sql) y [sesiones](../../../database/postgresql/11-sessions.sql).

| Función | Entradas | Retorno SQL e interpretación |
| --- | --- | --- |
| `get_login_credentials` | `email` | Cero o una fila con `user_id, credential_version, password_hash`. Hash nulo si la cuenta está bloqueada o inactiva. |
| `finish_login` | `user_id, credential_version uuid, password_valid, token_hash, for_password_change?` | Uno de los cuatro estados de inicio. El último parámetro vale `false` por defecto. Afecta cuenta, tokens y auditoría. |
| `list_session_profiles` | `user_id` | Una fila por par elegible con `company_id, business_name, profile_id, profile_name`. El servidor aporta el usuario autenticado. |
| `open_session` | `selection_hash, company_id, profile_id, session_hash` | Cero o una fila con `user_id, session_scope, company_id, profile_id, expires_at`. Exige una huella de sesión nueva. |
| `validate_session` | `session_hash` | Cero o una fila con `user_id, session_scope, company_id, profile_id, expires_at, must_update`. Actualiza `last_seen_at`. |
| `get_session_context` | `session_hash` | Cero o una fila con los campos de la sección 3, incluidos nombres, pendientes y permisos. |
| `get_session_credentials` | `session_hash` | Cero o una fila con `user_id, credential_version, password_hash` para el verificador de la sesión vigente. |
| `confirm_account_data` | `session_hash, first_name?, last_name?, middle_name?` | Booleano. Sin nombres confirma los actuales. Al editar exige nombre y apellido. |
| `switch_session` | `source_hash, session_hash, company_id?, profile_id?, credential_version uuid?, password_valid?, selection_hash?` | `PERSONAL`, `PROFILE_WITHDRAWN` o `COMPANY` al rotar. Rechazos según la sección 3. |
| `logout_session` | `session_hash` | `true` si la revoca y `false` si ya no hay sesión que cerrar. Funciona durante el bloqueo temporal. |
| `request_email_verification` | `email, token_hash` | Correo normalizado o `NULL`. Solo para cuentas habilitadas pendientes de confirmación. |
| `verify_email` | `token_hash` | Booleano. Al confirmar consume el token y registra la verificación en `app_user`. |
| `request_password_reset` | `email, token_hash` | Correo normalizado o `NULL`. Genera un comprobante de recuperación y su auditoría si procede. |
| `reset_password` | `token_hash, new_password_hash` | Booleano. Admite salir del bloqueo temporal. Conserva la exigencia de verificar correo y respeta el bloqueo administrativo. |
| `change_password` | `token_hash, new_password_hash` | Booleano. Exige un comprobante de cambio vigente y cuenta habilitada. |

Ambas sustituciones exitosas de contraseña reinician intentos, invalidan otros tokens y cierran la sesión. Los triggers de [credenciales](../../../database/postgresql/09-account-tokens.sql) y [auditoría](../../../database/postgresql/08-audit.sql) participan en la misma transacción. Un `false` de cambio o recuperación indica rechazo y no identifica por sí solo la causa exacta.

#### Plataforma y ERP · 21 funciones de `nicole_api`

[Plataforma](../../../database/postgresql/platform.md). El servidor entrega la huella de la sesión personal. PostgreSQL determina el actor y comprueba su permiso vigente en cada llamada.

| Función | Entradas | Permiso y resultado |
| --- | --- | --- |
| `list_registered_companies` | `session_hash bytea` | `platform.company.list`. Devuelve `company_id, identification, business_name, registered_at, approval_pending, approved_at`, con las pendientes primero. |
| `approve_company` | `session_hash bytea, target_company_id uuid` | `platform.company.approve`. Devuelve `APPROVED` al desbloquear o `NOOP` si ya se aprobó. |

[Configuración inicial](../../../database/postgresql/company-setup.md). Las tres funciones exigen `company.setup` efectivo con la empresa pendiente.

| Función | Entradas | Retorno SQL |
| --- | --- | --- |
| `get_company_setup` | Contexto | `jsonb` con los datos de solo lectura, formulario y opciones activas. |
| `save_company_setup` | Contexto y `changes jsonb` | `DRAFT`. Guarda los cambios parciales para la empresa. |
| `complete_company_setup` | Contexto y `changes jsonb?`, `accredited_type_code?`, `accredited_identification?` | `COMPLETED`. Exige el documento acreditado por el servidor al designar otra persona o completar el primer documento del titular. |

[Documentos](../../../database/postgresql/02-identification.sql), [personas](../../../database/postgresql/03-person.sql), [cuentas](../../../database/postgresql/04-registration.sql) y [clientes](../../../database/postgresql/05-client.sql).

| Función | Entradas | Permiso y resultado |
| --- | --- | --- |
| `has_effective_permission` | Contexto y `code` | Booleano para ese perfil, empresa y código. Consulta del backend. |
| `validate_identification` | `type_code, identification, person_type?` | Sin contexto en la firma. Devuelve `identification_type_id` y `normalized_identification`. Comprueba catálogo y formato. |
| `resolve_person` | Contexto y `type_code, identification` | `client.create`. Cero filas indica ausencia en esta empresa. Aplicar 1.1. Una fila contiene `person_id, person_type, legal_name, trade_name, person_identification_id, identification_type_code, identification, is_billing_allowed`. |
| `add_person_identification` | Contexto y `person_id, known_type_code, known_identification, new_type_code, new_identification, ownership_confirmed` | `client.create`. Devuelve el `bigint` del documento, también si ya pertenece a la persona. El servidor verifica titularidad. Solo en la primera identificación de la ficha propia sin documentos se omiten ambos datos conocidos mediante `NULL`. |
| `update_person` | Contexto y `person_id, changes jsonb` | `person.update`. PATCH local (`first_name`, `middle_name`, `last_name`, `legal_name`, `trade_name`). Recalcula `legal_name` en personas naturales si se omitió al editar nombres. Devuelve `UPDATE` o `NOOP`. El trigger registra `person_audit` solo ante cambios efectivos. |
| `create_user` | Contexto y `target_profile_id, email, password_hash, type_code, identification, first_name, last_name, middle_name?` | `user.create` y `profile.assign`. Crea cuenta y asignación. Devuelve `user_id, person_id`. Exige nombre y apellido para una persona nueva. |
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
| `assign_company_access` | Contexto y `target_user_id, target_profile_id, identity_confirmed, type_code?, identification?` | `company.access.assign` y `profile.assign`. `ASSIGN`, `REACTIVATE` o `NOOP`. El servidor comprueba identidad y consentimiento. El primer vínculo requiere tipo y documento locales. Para añadir perfiles o reactivar se conserva la ficha vinculada. |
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
| `validate_session` o contexto sin filas | `401 SESSION_INVALID` | Intentar antes el canje por retiro descrito en la sección 3. Si falla, borrar la sesión inválida y solicitar acceso. La base no distingue en esta salida entre expiración, revocación y bloqueo. |
| `resolve_person` sin filas | `200` con `found = false` | Continuar al alta. No comunicar datos de otras empresas. |
| `NOOP` en una escritura | `200` con `action = NOOP` | Indicar que no hubo cambios. No inferir que el recurso existía. |
| `N1001`, `N1002` | `400 INVALID_INPUT`, `400 UNKNOWN_IDENTIFICATION_TYPE` | Datos de entrada o código de documento. Una huella inválida generada por el servicio es un error interno. |
| `N2001` | `404 CLIENT_NOT_FOUND` | Cliente ausente en la empresa actual, incluido un UUID de otra empresa. |
| `N2002` | `409 INACTIVE_REFERENCE` | Persona o tipo de documento no disponible. |
| `N3001` | `403 ACCESS_DENIED` | Permisos, acceso local o delegación rechazados. Mantener separada la sesión inválida. |
| `N4001` | `409 CLIENT_ALREADY_EXISTS` o `409 DOCUMENT_IN_USE` | Distinguir por operación. |
| `N4002` | `409 IDENTITY_REVIEW_REQUIRED` | Revisar titularidad, posible coincidencia o consentimiento. No vincular automáticamente. |
| `N4003` | `409 INCOMPATIBLE_REFERENCE` cuando corresponda a una regla de negocio identificable | También incluye fallos de configuración y protección de auditoría. Si no se puede clasificar con certeza, registrar internamente y devolver un error genérico. |
| `23505` | `409` en conflictos de negocio reconocidos | Revisar `uq_app_user_email`, `uq_company_identification`, `uq_profile_company_name` y `uq_user_company_active_person`. Proteger la existencia de cuentas en rutas públicas. Una colisión de huellas del servidor no es un duplicado de negocio. |
| `23514`, `23502`, `22001`, `22003` | `400 INVALID_INPUT` cuando sea atribuible a un campo del formulario | Por ejemplo, crédito negativo, dato obligatorio ausente o longitud excesiva. |
| `23503` | `409 INCOMPATIBLE_REFERENCE` si la referencia de negocio es conocida | No exponer nombres de tablas, restricciones ni valores internos. |
| Fallo sin clasificación segura | `500 INTERNAL_SERVER_ERROR` | Conservar el identificador de seguimiento. Evitar reintentos automáticos si se desconoce si se confirmó una escritura. |

En el registro público, las coincidencias de identidad, correo y RUC reciben la respuesta uniforme de la sección 1.3, aun cuando internamente exista un conflicto. Para los rechazos en `/login` y las solicitudes de correo se priorizan las respuestas uniformes descritas en la sección 2, siguiendo las [recomendaciones de autenticación de OWASP](https://cheatsheetseries.owasp.org/cheatsheets/Authentication_Cheat_Sheet.html#authentication-responses). El frontend debe distinguir un rechazo de selección, un rechazo de contraseña y un rechazo de la sesión vigente. Un interceptor que elimine todas las cookies ante cualquier `401` rompería el cambio de contexto.

## Risks / Trade-offs

| Riesgo | Tratamiento propuesto |
| --- | --- |
| Un temporizador del frontend renueva la sesión sin actividad humana | `validate_session` actualiza la actividad. Consultar `/me` al entrar, restaurar o cambiar contexto. Evitar consultas periódicas que impidan alcanzar los 30 minutos de inactividad. Las 8 horas absolutas se cuentan desde el inicio original y se conservan al cambiar de contexto. |
| Otra pestaña mantiene un formulario anterior | Aplicar el bloqueo y la actualización manual de 1.9. Definir el transporte del contexto esperado y rechazar diferencias antes de escribir. |
| Cambia un permiso después de cargar el menú | Autorizar cada operación en el servidor y actualizar el menú tras un rechazo. La validación de sesión y la operación de negocio en conexiones distintas no forman una transacción única. |
| Una cuenta tiene perfil pero carece de permisos activos | Conservar el perfil y mostrar la pantalla informativa con acciones personales y actualización de permisos. |
| Un tercero intenta vincular una identidad ya registrada | Conservar los datos existentes hasta acreditar titularidad. La verificación del correo por sí sola no prueba la identidad. |
| Direcciones internas más largas que el formato de emisión | Las dos columnas admiten 500 caracteres. En facturación revisar el límite de 300 de la [ficha del SRI, sección 9.5](https://www.sri.gob.ec/o/sri-portlet-biblioteca-alfresco-internet/descargar/0865b7a7-b224-4c7f-9356-36d43d77179f/FICHA%20TE%CC%81CNICA%20COMPROBANTES%20ELECTRO%CC%81NICOS%20ESQUEMA%20OFFLINE%20Versio%CC%81n%202.35.pdf#page=27) y evitar truncamientos silenciosos. |
| Se interpreta un permiso sembrado como una operación disponible | Verificar la existencia y el permiso de ejecución de la función antes de habilitar cada pantalla. |

## Migration Plan

Instalación nueva sin migraciones. En una fase posterior, instalar el lote revisado en una base vacía desechable según el [bootstrap](../../../database/README-bootstrap.md), ajustar las listas de ejecución y pruebas y comprobarlas antes de conectar las aplicaciones. Si falla el lote de funciones, revertir la transacción y corregir el origen. No aplicar la instalación sobre bases existentes.

## Open Questions

### Proyecto de backend

Queda por elegir entre iniciar un proyecto en `D:\Tecsolec\NicoleBackend`, carpeta vacía en la revisión, y adaptar `D:\Tecsolec\NicoleErp-backend`, que usa ASP.NET Core 8, Dapper, `Microsoft.Data.SqlClient` para SQL Server, JWT y `/api/auth/getToken`. Al implementar backend y frontend se revisarán las rutas, el formato de las respuestas y la propuesta de cookies, CSRF y transporte del contexto esperado; en este repositorio de BD (tarea 1.3) solo se cierra el contrato de PostgreSQL.

### Acreditación excepcional y soporte

Se descarta la videollamada obligatoria para las altas ordinarias. La revisión previa al desbloqueo queda a cargo del superadministrador de Nicole. El procedimiento y el módulo de documentación se definirán después, junto con la gestión de disputas y la recuperación excepcional de cuentas o empresas. La verificación del correo y la consulta por RUC no sustituyen esa autorización. El backend deberá distinguir la ausencia de resultados de la indisponibilidad técnica del proveedor.

### Priorización de operaciones y catálogos (1.4)

Los [23 permisos iniciales](../../../database/seeds/01-seed-base-permissions.sql) incluyen diez que aún carecen de una operación específica en los grupos de servicio. Con base en el acuerdo de la tarea 1.4, se establece esta priorización para el desarrollo en PostgreSQL (siguiendo el [estándar unificado de catálogos](../../specs/catalog-lookup-contract-standardization/spec.md) para los lookups):

| Prioridad | Área | Funciones / consultas faltantes | Permiso | ¿Requiere sesión? |
| --- | --- | --- | --- | --- |
| **P1 · Alta** | Catálogos públicos | `IDENTIFICATION` (persona natural, sin `CONSUMIDOR_FINAL`), `PROVINCE`, `CANTON` (por provincia), `TAXPAYER_TYPE` y `TAX_REGIME` (filtrado por `taxpayer_type_regime`) | Ninguno | **No** |
| **P1 · Alta** | Catálogos del ERP | `PERSON_TYPE` y `STATUS` | Ninguno | **Sí** (`PERSONAL` o `COMPANY`) |
| **P1 · Alta** | Clientes | Listado paginado/buscable y detalle dentro de la empresa activa | `client.read` | **Sí** (`COMPANY`) |
| **P2 · Media** | Usuarios (locales) | Listado y detalle de miembros (`user_company` + `person` local + perfiles asignados), sin exponer otras empresas | `user.read` | **Sí** (`COMPANY`) |
| **P2 · Media** | Perfiles | Listado/detalle, creación y actualización de perfiles locales | `profile.read`, `profile.create`, `profile.update` | **Sí** (`COMPANY`) |
| **P2 · Media** | Permisos | Catálogo de permisos del ERP y asignación/retiro en un perfil con auditoría | `permission.read`, `permission.assign` | **Sí** (`COMPANY`) |
| **P2 · Media** | Empresa | Detalle completo de la empresa activa y edición posterior a la configuración inicial | `company.read`, `company.update` | **Sí** (`COMPANY`) |
| **Excluidas de empresa** | Cuenta global | `user.update` y `user.deactivate` no tendrán funciones de empresa | — | — |

- **`user.update` y `user.deactivate`:** no se implementan como operaciones de empresa porque `app_user` es global (decisión 12.1). Desvincular o bloquear localmente se maneja mediante `user_company` (`revoke_company_access` con `status = 'I'` sin borrado físico, y `set_company_access_blocked`); corregir la ficha local corresponde a `person.update` (tarea 3.3).
- **Ya planificadas en otras tareas (sin duplicar aquí):** `person.update` + `person_audit` (3.3), consultas de `company_invitation` (3.5–3.7), matriz `profile_delegation` + `profile.delegation.manage` (3.8–3.9), y asignación/retiro individual con `profile.assign` / `profile.revoke` (3.10).
- El inventario actual de permisos aún no incluye `person.update` ni `profile.delegation.manage`. Los nombres de rutas HTTP, la forma exacta del JSON y la clasificación pública de errores ambiguos quedan para la etapa de backend/frontend.
