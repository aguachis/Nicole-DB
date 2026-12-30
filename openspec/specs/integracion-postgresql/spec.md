# integracion-postgresql Specification

## Purpose

Definir cómo protege PostgreSQL las cuentas globales y los datos de cada empresa del ERP Nicole al registrar, autenticar, autorizar y auditar operaciones.

## Requirements

### Requirement: Identidad de la cuenta y permisos de PostgreSQL

PostgreSQL MUST separar los permisos de ejecución de los roles `nicole_registration`, `nicole_auth` y `nicole_api`, mantener un correo normalizado único por cuenta y validar las operaciones empresariales con el perfil efectivo de la empresa activa.

#### Scenario: Alta de la primera cuenta de una persona
- **WHEN** el representante legal registra una empresa mediante `register_company` con identificación, nombres, apellidos, correo, hash de contraseña, RUC y razón social
- **THEN** la empresa, persona, cuenta, matriz, punto de emisión, vínculo, perfil y asignación se crean en una transacción
- **AND** `company.representative_id` referencia la ficha local del titular, que recibe la única asignación del único perfil creado, `ADMIN`
- **AND** la cuenta comienza con `must_update = false`, sin cambio obligatorio de contraseña y con el correo pendiente de verificación
- **AND** la empresa queda sin aprobación ni configuración finalizada y el alta no asigna `SUPERADMIN`

#### Scenario: Cuentas independientes con correos diferentes
- **WHEN** se acepta una invitación válida mediante el enlace enviado a un correo libre y la nueva cuenta verifica su correo
- **THEN** se admite otro `user_id` con contraseña propia y la ficha de la empresa que invita
- **AND** cada cuenta mantiene su verificación, bloqueo, recuperación, sesión, invitaciones y perfiles independientes
- **AND** entrar en la otra cuenta exige autenticarse con ella

#### Scenario: Una misma cuenta en varias empresas
- **WHEN** una cuenta verificada acepta invitaciones válidas de dos empresas distintas
- **THEN** se utiliza el mismo `user_id` con dos vínculos `user_company` con `person_id` distintos y los perfiles autorizados en cada una
- **AND** `list_session_profiles` excluye los perfiles y empresas de otras cuentas del mismo titular

#### Scenario: Segunda vinculación local
- **WHEN** la misma persona ya tiene un vínculo activo en la empresa e intentan incorporarla con otra cuenta, incluso sin perfiles o durante un bloqueo local
- **THEN** se impide el segundo vínculo y se conserva la cuenta vinculada
- **AND** dos aceptaciones concurrentes tampoco pueden dejar dos cuentas activas para la misma persona y empresa

#### Scenario: Aislamiento de roles de PostgreSQL
- **WHEN** se aplican los permisos de ejecución sobre la instalación completa
- **THEN** cada rol solo puede ejecutar las funciones autorizadas para su grupo
- **AND** ninguno de los tres roles accede directamente a tablas, secuencias ni funciones privadas

### Requirement: Registro y unicidad de cuentas y empresas

PostgreSQL MUST mantener una persona por documento dentro de cada empresa y una sola empresa operadora por RUC en Nicole. Cada ficha admite como máximo una cuenta vinculada activamente en su empresa.

#### Scenario: Alta propia de alguien que ya es cliente en otra empresa
- **WHEN** un titular registra una nueva empresa con un documento que otra empresa tiene registrado como cliente
- **THEN** se crea una ficha en la nueva empresa con otro `person_id` sin consultar, revelar ni modificar la del cliente
- **AND** el titular no obtiene acceso a la empresa anterior y la coincidencia no activa `must_update`

#### Scenario: Aislamiento de la misma identificación
- **WHEN** dos empresas registran el mismo tipo y valor normalizado, incluso simultáneamente
- **THEN** se permiten fichas distintas, con nombres, estado y documentos independientes
- **AND** una segunda alta del mismo documento en la misma empresa reutiliza la ficha compatible o se rechaza ante conflicto
- **AND** la comparación de prefijos de cédula y RUC considera únicamente personas naturales de la empresa activa

#### Scenario: Referencias de otra empresa
- **WHEN** una operación intenta usar un identificador ajeno para el representante, el vínculo de cuenta, un documento o un cliente
- **THEN** PostgreSQL rechaza la referencia incluso si los identificadores existen y el actor trabaja en ambas empresas
- **AND** no quedan altas parciales ni se expone la ficha ajena

#### Scenario: Correo de una cuenta existente
- **WHEN** se intenta crear una cuenta con un correo ya registrado, incluso con diferencias de mayúsculas o espacios externos
- **THEN** la restricción de unicidad impide la segunda cuenta y el alta se revierte
- **AND** se conservan su cuenta, contraseña y accesos sin crear automáticamente otra empresa

#### Scenario: Datos locales y correo global
- **WHEN** un administrador actualiza la ficha de una persona de su empresa o modifica su acceso local
- **THEN** se mantienen intactos el correo global, la contraseña y los vínculos con otras empresas

#### Scenario: Empresa adicional del mismo titular
- **WHEN** una cuenta habilitada y verificada registra un RUC nuevo con su razón social
- **THEN** se crea una empresa independiente y bloqueada con un único perfil `ADMIN` y una única asignación a la cuenta existente, cuya nueva ficha local es la del representante legal
- **AND** se preservan los accesos, la contraseña y el estado de actualización personal de la cuenta
- **AND** si falta el documento local, el titular puede completar su primera identificación sin importar identificaciones de otras empresas

#### Scenario: RUC ya registrado
- **WHEN** se presenta el RUC de una empresa existente
- **THEN** se impide otra empresa con el mismo RUC y se revierte el alta sin modificar los accesos, sucursales, clientes o historial de la existente
- **AND** conocer el RUC no otorga una vinculación a esa empresa

### Requirement: Confirmación de cuenta y correcciones por empresa

Nicole MUST aplicar `must_update` por cuenta, separado del cambio obligatorio de contraseña y de la configuración de cada empresa. Los nombres de la cuenta se mantienen separados de los nombres legales locales y de los contactos comerciales.

#### Scenario: Confirmación personal pendiente
- **WHEN** una cuenta autenticada tiene `must_update = true`, incluso si su perfil carece de permisos
- **THEN** el usuario puede consultar y confirmar sus datos propios, gestionar su contraseña y cerrar sesión
- **AND** la BD impide las operaciones del ERP hasta confirmar los datos personales
- **AND** si se modifican los nombres son obligatorios nombre y apellido, el segundo nombre es opcional y la operación conserva el documento y el correo de acceso

#### Scenario: Confirmación sin cambios
- **WHEN** el titular confirma los datos correctos sin modificarlos
- **THEN** se desactiva `must_update` sin registrar una modificación ficticia en `person_audit`

#### Scenario: Corrección de una ficha local
- **WHEN** un operador autorizado con `person.update` corrige el nombre legal de una persona de su empresa
- **THEN** se conserva el `person_id` y se registran en `person_audit` la empresa, la persona, el actor, la fecha y los valores anteriores y nuevos
- **AND** permanecen intactas la cuenta, las fichas de otras empresas y la identidad histórica de documentos emitidos

#### Scenario: Confirmación de los nombres de la cuenta
- **WHEN** el titular confirma una modificación de sus nombres de acceso
- **THEN** se actualiza solo `app_user` sin sincronizar las personas locales ni modificar el correo

#### Scenario: Operador con permiso comercial
- **WHEN** el perfil solo dispone de `client.update` e intenta corregir el nombre legal de una ficha local
- **THEN** se rechaza la corrección y se mantienen privados la existencia de cuenta, los perfiles y las relaciones con otras empresas

### Requirement: Desbloqueo manual de empresas registradas

Nicole MUST registrar cada empresa nueva bloqueada y reservar el listado global y el desbloqueo inicial al superadministrador autenticado de Nicole.

#### Scenario: Administración con la cuenta habitual
- **WHEN** una cuenta con datos confirmados y rol global `SUPERADMIN` activo inicia sesión en su espacio personal
- **THEN** obtiene los permisos de plataforma vigentes sin requerir un perfil empresarial
- **AND** al entrar en una empresa, el contexto empresarial excluye los permisos de plataforma y se rechazan las acciones globales

#### Scenario: Revisión independiente
- **WHEN** un superadministrador intenta desbloquear una empresa a la que está vinculado
- **THEN** la empresa permanece bloqueada para que la revise otro superadministrador

#### Scenario: Solicitudes de desbloqueo repetidas
- **WHEN** dos superadministradores autorizados solicitan el desbloqueo de la misma empresa
- **THEN** se registra una única aprobación con la cuenta y la fecha del primer desbloqueo
- **AND** la solicitud posterior devuelve `NOOP` aunque ambas solicitudes hayan sido simultáneas

#### Scenario: Verificación de correo con la empresa bloqueada
- **WHEN** el titular confirma el correo de su cuenta nueva o registra otra empresa desde una cuenta ya verificada
- **THEN** la empresa recién registrada permanece bloqueada para la configuración y las operaciones del ERP
- **AND** se conservan el espacio personal y los accesos vigentes a otras empresas

#### Scenario: Aprobación tras la revisión externa
- **WHEN** el `SUPERADMIN` corrobora el RUC y los demás documentos con terceros fuera de Nicole y ejecuta `approve_company` para la empresa seleccionada
- **THEN** se registra en `company_approval` la empresa, el responsable y la fecha de aprobación sin pedir ni almacenar archivos justificativos
- **AND** la acción conserva el estado de verificación del correo, deja pendiente la configuración inicial y mantiene intactas las demás empresas

#### Scenario: Administrador de una empresa sin autorización de plataforma
- **WHEN** un administrador empresarial intenta consultar el listado global o desbloquear una empresa con sus permisos empresariales
- **THEN** se rechaza la operación y la empresa conserva su estado

### Requirement: Configuración inicial por empresa

PostgreSQL MUST controlar el estado de configuración mediante `company.setup_completed_at` e impedir operaciones empresariales ordinarias mientras sea nulo.

#### Scenario: Alta y primera configuración
- **WHEN** se registra una empresa con su primera sucursal y punto de emisión
- **THEN** la sucursal inicial es la única matriz activa por `is_main`, independientemente de su nombre y código, y la empresa comienza con `setup_completed_at` nulo
- **AND** tras la aprobación, verificación del correo y confirmación personal que corresponda, `get_company_setup` permite al titular autorizado consultar los datos de empresa, representante, tributos, matriz, punto y parámetros regionales

#### Scenario: Borrador manual y compartido
- **WHEN** un usuario con `company.setup` en el perfil activo guarda datos parciales con formato válido
- **THEN** se conserva como borrador de esa empresa con `setup_completed_at` nulo y otro usuario autorizado de la empresa puede retomarlo
- **AND** se rechazan formatos incorrectos y el acceso al borrador desde otra empresa

#### Scenario: Permiso de configuración y bloqueo operativo
- **WHEN** la empresa está desbloqueada y pendiente de configuración
- **THEN** el administrador inicial recibe `company.setup` y solo los perfiles con ese permiso efectivo pueden consultar, guardar o finalizar el borrador
- **AND** `company.update` por sí solo es insuficiente y `must_update` se atiende antes
- **AND** PostgreSQL impide crear clientes, invitar y administrar perfiles o permisos en esa empresa
- **AND** el pendiente empresarial conserva los accesos a otras empresas y las operaciones personales autorizadas

#### Scenario: Finalización incompleta o fallida
- **WHEN** falta un dato obligatorio, se pierde el permiso o falla una escritura al finalizar
- **THEN** ninguna parte de la configuración final queda aplicada y se conserva el último borrador guardado con el bloqueo operativo

#### Scenario: Finalización e independencia de direcciones
- **WHEN** se completa correctamente la configuración con una sola dirección inicial
- **THEN** se confirman juntos los datos de empresa, matriz y punto de emisión, con la dirección inicial en empresa y matriz, la fecha y el usuario responsable de finalizar
- **AND** se habilitan las operaciones autorizadas por el perfil activo y `company.setup` deja de ser efectivo
- **AND** las ediciones posteriores de cada dirección son independientes

#### Scenario: Interrupción y múltiples empresas
- **WHEN** se abandona la configuración de una empresa mientras otra ya está configurada
- **THEN** se retoma el pendiente al volver a la primera sin bloquear la operación autorizada en la segunda

### Requirement: Datos generales, representante y matriz

PostgreSQL MUST validar los datos de empresa, representante y matriz antes de finalizar. Las modificaciones posteriores requieren `company.update` y los permisos específicos que correspondan.

#### Scenario: Identificación y contacto empresarial
- **WHEN** el responsable completa los datos generales
- **THEN** el RUC registrado permanece bloqueado y la razón social precargada es editable y obligatoria
- **AND** se admite omitir el nombre comercial y se exige dirección y correo empresarial válido, precargado del correo de acceso
- **AND** editar el correo empresarial deja intactas las credenciales

#### Scenario: Identificación local del representante
- **WHEN** se finaliza la configuración con la ficha del titular inicial o con otra persona autorizada de esa empresa
- **THEN** se exige tipo y número de documento, primer nombre y apellidos, con segundo nombre opcional
- **AND** se reutiliza una persona de esa empresa o se registra una nueva allí sin exigir cuenta al representante ni concederle acceso por el cargo
- **AND** el creador conserva su perfil y todo cambio posterior de representante requiere autorización y auditoría

#### Scenario: Localización y contacto de la matriz
- **WHEN** se presenta el establecimiento marcado internamente con `is_main`
- **THEN** el nombre editable comienza en «Matriz» y se exigen nombre, provincia, cantón activo de esa provincia, teléfono propio y correo válido editable precargado del empresarial
- **AND** se guarda `canton_code` y se rechaza el cantón incompatible
- **AND** la dirección se captura una sola vez y las dos columnas admiten hasta 500 caracteres sin truncamiento

#### Scenario: Serie inicial y configuración regional
- **WHEN** se configura el primer establecimiento y su punto de emisión
- **THEN** los códigos parten de `001` por defecto, se editan como texto de exactamente tres dígitos y se conservan los ceros iniciales
- **AND** se rechazan duplicados de establecimiento en la empresa o de punto en el establecimiento y se impide cambiar directamente códigos usados en comprobantes emitidos
- **AND** el nombre del punto es obligatorio, inicialmente «Punto de emisión principal», y sigue siendo editable
- **AND** se mantienen `USD` y `es` fijos, se admite `America/Guayaquil` por defecto o `Pacific/Galapagos` y se almacenan los instantes en `timestamptz`
- **AND** finalizar no exige secuenciales, firma, certificado, contraseña del certificado ni configuración del ambiente de emisión

### Requirement: Información tributaria compatible

Nicole MUST validar los nueve campos tributarios aplicables, mantener `taxpayer_type` separado de `person_type` y limitar la selección de `tax_regime` a los pares de `taxpayer_type_regime`.

#### Scenario: Seis combinaciones tributarias iniciales
- **WHEN** se eligen el tipo de contribuyente y el régimen, ambos obligatorios
- **THEN** `N` y `S` admiten `GENERAL` y `RIMPE_EM`, solo `N` admite `RIMPE_NP` y solo `S` admite `SIMPLIFIED`
- **AND** la clave foránea compuesta de la empresa rechaza las dos combinaciones incompatibles

#### Scenario: Datos tributarios pendientes al registrar
- **WHEN** se registra una empresa y aún faltan respuestas tributarias
- **THEN** el alta conserva `setup_completed_at` nulo y al abrir el contexto tras el desbloqueo se indica `requires_setup = true`
- **AND** se admite un borrador incompleto y se rechaza cualquier par incompatible de tipo y régimen que se haya indicado
- **AND** al finalizar se exigen ambos valores y las cuatro respuestas explícitas, sin interpretar el valor predeterminado de obligación contable como una respuesta del titular

#### Scenario: Condiciones y resoluciones
- **WHEN** se confirma la información tributaria
- **THEN** se exige respuesta explícita para obligación contable, contribuyente especial, agente de retención y artesano calificado
- **AND** cada una de las tres últimas respuestas afirmativas exige su propio número de resolución o calificación
- **AND** cada respuesta negativa exige que el número correspondiente quede en `NULL`
- **AND** todo cambio posterior requiere autorización y auditoría

### Requirement: Catálogos públicos y de sesión

PostgreSQL MUST limitar las consultas sin sesión a `IDENTIFICATION`, `PROVINCE`, `CANTON`, `TAXPAYER_TYPE` y `TAX_REGIME`. Las opciones se ordenan de forma determinista y omiten los inactivos por defecto.

#### Scenario: Filtros de registro
- **WHEN** se consultan tipos de identificación, cantones o regímenes
- **THEN** solo se admiten identificaciones de persona natural distintas de `CONSUMIDOR_FINAL`, cantones de la provincia indicada y regímenes compatibles con el tipo de contribuyente indicado
- **AND** se rechaza omitir el filtro de provincia o de tipo de contribuyente cuando corresponde

#### Scenario: Catálogos de sesión
- **WHEN** se consultan `PERSON_TYPE` o `STATUS`
- **THEN** se exige una sesión vigente `PERSONAL` o `COMPANY` con los datos personales confirmados y se rechaza la huella de una sesión revocada

### Requirement: Consultas de la empresa activa

PostgreSQL MUST comprobar los permisos del perfil activo en la empresa configurada y limitar los resultados a esa empresa.

#### Scenario: Búsqueda paginada de clientes
- **WHEN** el perfil con `client.read` busca clientes por nombre, identificación o contacto
- **THEN** recibe una página con orden estable por fecha y UUID descendentes y el total de coincidencias en cada fila
- **AND** el detalle incluye la identificación de facturación y los datos comerciales del cliente local

#### Scenario: Consulta de miembros, perfiles y permisos
- **WHEN** el usuario consulta los miembros con `user.read`, los perfiles con `profile.read` o los permisos con `permission.read`
- **THEN** recibe respectivamente los vínculos y perfiles locales, los datos de perfiles de la empresa o el catálogo ERP con las asignaciones del perfil solicitado
- **AND** se excluyen credenciales globales y permisos de plataforma
- **AND** un destino de otra empresa devuelve cero filas y la falta de permiso produce `N3001`

### Requirement: Administración de perfiles y permisos

PostgreSQL MUST preservar el nombre, el estado y los permisos de `ADMIN` en las funciones empresariales y permitir asignarlo a otros usuarios según las reglas de delegación.

#### Scenario: Crear y editar perfiles locales
- **WHEN** se crea un perfil con `profile.create` y se edita con `profile.update`
- **THEN** el nuevo perfil empieza sin permisos, usuarios ni delegaciones y su nombre es único en la empresa sin distinguir mayúsculas
- **AND** se rechazan el cambio de nombre y la desactivación de `ADMIN`, y se admite modificar su descripción

#### Scenario: Otorgar y retirar un permiso
- **WHEN** un actor con `permission.assign` modifica los permisos de otro perfil de la empresa
- **THEN** solo puede conceder permisos efectivos de su perfil activo a un destino activo
- **AND** se impide modificar los permisos de `ADMIN` y de los perfiles del actor
- **AND** la concesión, el retiro y la reactivación conservan el vínculo y registran el actor y la transición una sola vez

### Requirement: Mantenimiento posterior de empresa

Después del cierre de configuración, PostgreSQL MUST exigir `company.read` para el detalle y `company.update` para editar la empresa activa. La edición conserva el RUC, la aprobación, la jerarquía y el cierre de configuración.

#### Scenario: Sustitución del representante
- **WHEN** se elige como representante a otra persona natural activa e identificada de la misma empresa
- **THEN** el cambio registra el representante anterior, el nuevo, el actor y la fecha sin modificar credenciales, vínculos, sesiones ni perfiles
- **AND** se rechaza una persona ajena, inactiva, sin identificación válida o que no sea natural

#### Scenario: Edición general o tributaria
- **WHEN** se modifican los datos generales, la zona horaria o los tributos después del cierre
- **THEN** se validan los campos y la compatibilidad tributaria y se conservan independientes la dirección de matriz y el correo de acceso
- **AND** solo se auditan los campos modificados y un fallo revierte la operación completa

### Requirement: Incorporación mediante invitación y aceptación explícita

PostgreSQL MUST exigir consentimiento explícito para incorporar o reincorporar a otra persona mediante el enlace enviado al correo de la invitación. Tanto la aceptación como el rechazo requieren la huella vigente del enlace.

#### Scenario: Destinatario sin cuenta
- **WHEN** la persona acepta con la huella del enlace vigente y el hash de su contraseña para un correo sin cuenta
- **THEN** se crea su cuenta con el correo de la invitación, verificación pendiente y `must_update = true`
- **AND** no puede operar antes de verificar su correo y confirmar sus datos personales

#### Scenario: Destinatario con cuenta
- **WHEN** la invitación corresponde a una cuenta existente
- **THEN** la aceptación exige la huella del enlace y una sesión válida con el mismo correo normalizado
- **AND** si falta la sesión o el correo no coincide, la invitación conserva su estado y no se concede acceso

#### Scenario: Consulta sin el enlace de correo
- **WHEN** el destinatario consulta las invitaciones o notificaciones de su cuenta
- **THEN** las consultas no devuelven la huella ni consumen la invitación
- **AND** ni el identificador de la invitación ni la sesión por sí solos permiten aceptar o rechazar
- **AND** presentar una huella ausente, incorrecta o sustituida no crea vínculos ni modifica perfiles

#### Scenario: Concesión del acceso autorizado
- **WHEN** se confirma la aceptación y se comprueban vigencia, identidad del destinatario, autorización y perfil de destino
- **THEN** se registran en una transacción la aceptación, su auditoría, la vinculación con la persona de esa empresa y la asignación del perfil
- **AND** se conservan la contraseña de la cuenta existente, sus demás accesos y el contexto activo
- **AND** un fallo revierte la concesión completa

#### Scenario: Invitación pendiente o rechazada
- **WHEN** se abre el enlace sin aceptar o el destinatario rechaza la invitación
- **THEN** no se habilita acceso ni se modifican las asignaciones previas
- **AND** ante rechazo explícito de una invitación pendiente y vigente se registra `REJECTED` en la invitación y en el historial

### Requirement: Vigencia e historial de invitaciones

Nicole MUST admitir una sola invitación `PENDING` vigente por empresa y persona, con siete días de vigencia, y conservar para cada acción el actor, la fecha y el historial.

#### Scenario: Oferta duplicada
- **WHEN** se intenta duplicar la oferta pendiente, incluso desde otro perfil o al mismo tiempo
- **THEN** se conserva la original y el operador autorizado de esa empresa puede reenviar, modificar el perfil o cancelar
- **AND** otra empresa puede invitar de forma independiente

#### Scenario: Correo de otro titular al invitar
- **WHEN** el vínculo local o una comprobación de titularidad detectan que el correo pertenece a otra persona
- **THEN** se rechaza la operación sin reasignar la cuenta ni modificar la ficha vinculada

#### Scenario: Reenvío o cambio de perfil
- **WHEN** un responsable autorizado reenvía una invitación pendiente y vigente o cambia el perfil ofrecido
- **THEN** se conserva el registro, se invalida el enlace anterior y el nuevo enlace vence siete días después del nuevo envío
- **AND** el destinatario solo puede aceptar la oferta vigente

#### Scenario: Cancelación por otro operador de la misma empresa
- **WHEN** un usuario autorizado de la empresa cancela una invitación pendiente creada por otro
- **THEN** queda `CANCELLED`, se invalida el enlace inmediatamente y desaparece de las pendientes del destinatario
- **AND** se impide cancelar una invitación ya aceptada o perteneciente a otra empresa

#### Scenario: Estado final y nueva invitación
- **WHEN** el destinatario acepta o rechaza, se cancela o se cumple el plazo
- **THEN** queda respectivamente `ACCEPTED`, `REJECTED`, `CANCELLED` o `EXPIRED` y el enlace ya no concede acceso
- **AND** tras rechazo, cancelación o vencimiento solo una acción expresa autorizada crea otra invitación con registro, enlace y plazo propios sin alterar la anterior

### Requirement: Delegación y perfiles adicionales

Nicole MUST aplicar `profile_delegation` en la empresa activa al invitar, modificar el perfil de una invitación, reenviar y asignar perfiles adicionales. La pertenencia activa permite añadir perfiles sin repetir el consentimiento de incorporación.

#### Scenario: Gestión de la matriz
- **WHEN** se crea la empresa y se completa su configuración
- **THEN** `ADMIN` dispone de `profile.delegation.manage` y puede habilitar expresamente la delegación de `ADMIN` hacia `ADMIN` para asignar el perfil a otras cuentas
- **AND** la asignación histórica de `company.setup`, ya sin efecto, no impide esa delegación
- **AND** los perfiles nuevos inician sin delegaciones, se impide ampliar las facultades propias y se auditan las modificaciones

#### Scenario: Segundo administrador entre los miembros activos
- **WHEN** un administrador autorizado con delegación vigente asigna `ADMIN` a otro miembro activo y sin bloqueo de la misma empresa
- **THEN** ambos usuarios quedan vinculados al mismo `profile_id` con los mismos permisos del perfil, sin crear otra fila en `profile`
- **AND** permanece el representante legal original, la asignación no concede `SUPERADMIN` ni cambia la sesión activa del destinatario
- **AND** una asignación repetida devuelve `NOOP` sin duplicar la asignación ni la notificación

#### Scenario: Nuevo integrante con perfil administrador
- **WHEN** se ofrece el perfil `ADMIN` a una persona sin vínculo activo en la empresa
- **THEN** el vínculo y la asignación del mismo `profile_id` solo se confirman tras aceptar la invitación mediante el enlace enviado al correo
- **AND** se rechaza la asignación directa antes de aceptar y se conserva la única asignación inicial si nadie más ha aceptado

#### Scenario: Asignación a un miembro activo
- **WHEN** el actor asigna a otra cuenta vinculada un perfil activo de esa empresa con `profile.assign` y delegación expresa desde su perfil activo
- **THEN** se habilita el perfil para esa cuenta sin nueva aceptación, se audita el cambio y se registra la notificación interna
- **AND** la sesión y los permisos del perfil actual permanecen iguales
- **AND** se rechaza la autoasignación, el destino ajeno a la empresa y la delegación inexistente o disponible solo en otro perfil

#### Scenario: Pérdida de autorización antes de aceptar
- **WHEN** el destinatario acepta y el responsable de la oferta ya no conserva vínculo, perfil, permisos o delegación vigentes
- **THEN** se deniega la vinculación y se mantiene `PENDING` con el vencimiento original
- **AND** otro responsable autorizado puede revalidarla mediante reenvío, renovando enlace y plazo y registrando tanto al creador como al nuevo responsable
- **AND** al aceptar se revalida la autorización de ese responsable aunque esté desconectado
- **AND** la pérdida de delegación no retira perfiles ya concedidos

### Requirement: Revocación, bloqueo y reincorporación

PostgreSQL MUST permitir que los administradores gestionen los accesos de otros usuarios de su propia empresa mediante permisos efectivos. Las decisiones locales conservan la cuenta, su historial y los accesos a otras empresas.

#### Scenario: Permisos de cada administrador
- **WHEN** el administrador inicial u otro usuario con el mismo perfil `ADMIN` opera en la empresa configurada
- **THEN** puede bloquear a otro usuario con `company.access.revoke`, desbloquearlo con `company.access.assign` y desvincularlo con `company.access.revoke` y `profile.revoke`
- **AND** la operación se rechaza si falta un permiso exigido en el perfil activo, aunque esté asignado en otro perfil
- **AND** estos permisos locales no permiten aprobar empresas ni administrar la jerarquía corporativa

#### Scenario: Límite de la administración local
- **WHEN** un administrador intenta bloquear, desbloquear o desvincular su propia cuenta
- **THEN** se rechaza la operación y se conservan su vínculo, perfiles y sesión

#### Scenario: Retiro del perfil en uso
- **WHEN** se retira el perfil activo de una cuenta autenticada
- **THEN** se marca la sesión con `profile_withdrawn` y se impide su uso empresarial inmediatamente
- **AND** se conserva la autenticación en el espacio personal y se exige contraseña para entrar a otro perfil
- **AND** si se retira un perfil distinto del activo se mantiene la sesión actual

#### Scenario: Perfil reasignado antes de la siguiente solicitud
- **WHEN** se retira el perfil en uso y se vuelve a conceder antes de que el titular consulte su sesión
- **THEN** la credencial anterior sigue sin autorizar operaciones del ERP
- **AND** si la sesión de origen sigue vigente, el canje por retiro devuelve `PROFILE_WITHDRAWN`, abre `PERSONAL` con una credencial nueva y conserva el vencimiento original
- **AND** una sesión revocada o vencida por tiempo absoluto o inactividad impide el canje

#### Scenario: Último perfil de la empresa
- **WHEN** se inactiva la última asignación local sin desvinculación expresa
- **THEN** el vínculo sigue activo, la cuenta no puede operar en esa empresa y se puede asignar otro perfil sin invitación

#### Scenario: Bloqueo y desbloqueo
- **WHEN** se activa `user_company.is_blocked`
- **THEN** se interrumpe inmediatamente el acceso local, se registran actor, fecha y motivo y se mantienen los perfiles hasta que sean retirados
- **AND** se permite retirar perfiles durante el bloqueo y al desbloquear solo vuelven a estar disponibles los vigentes sin otra invitación

#### Scenario: Desvinculación y retorno
- **WHEN** se revoca expresamente el acceso empresarial
- **THEN** se inactivan el vínculo y todos los perfiles locales, se invalida la sesión local y se conserva el motivo en auditoría
- **AND** la reincorporación requiere una nueva invitación aceptada mediante el enlace de correo y auditada, reutilizando persona, cuenta y vínculo cuando corresponda
- **AND** solo queda habilitado el perfil ofrecido y la sesión revocada no vuelve a ser válida

### Requirement: Inicio de sesión por correo y contraseña

`finish_login` MUST resolver cada intento una sola vez y preservar los fallos confirmados en la auditoría.

#### Scenario: Correo desconocido, bloqueo o contraseña incorrecta
- **WHEN** las credenciales se rechazan por cualquiera de estas causas
- **THEN** `finish_login` devuelve `DENIED` y se conserva el evento de auditoría al confirmar la transacción

#### Scenario: Quinto fallo consecutivo
- **WHEN** la cuenta alcanza cinco intentos fallidos consecutivos
- **THEN** el bloqueo dura 15 minutos y otro intento durante ese intervalo conserva el vencimiento original

#### Scenario: Requisitos previos al acceso
- **WHEN** la contraseña es válida y el correo está pendiente de verificación
- **THEN** se indica `VERIFY_EMAIL` sin abrir sesión
- **AND** una vez confirmado el correo, si se exige cambiar la contraseña se indica `PASSWORD_CHANGE` antes de ofrecer perfiles

### Requirement: Selección y apertura de una sola sesión

PostgreSQL MUST mantener una sola sesión vigente por cuenta entre los ámbitos personal y empresarial, revalidar el par seleccionado y sustituir la sesión anterior únicamente al confirmar la apertura.

#### Scenario: Integridad de los ámbitos
- **WHEN** se abre o cambia una sesión en `user_session`
- **THEN** `session_scope = PERSONAL` requiere empresa y perfil nulos y `session_scope = COMPANY` exige ambos valores con una asignación vigente de esa cuenta y empresa
- **AND** se rechazan otros ámbitos y las combinaciones incompletas

#### Scenario: Una combinación
- **WHEN** la lista contiene exactamente una empresa con un solo perfil autorizado
- **THEN** `open_session` admite ese par con un comprobante de selección vigente y vuelve a verificar la asignación

#### Scenario: Varias combinaciones
- **WHEN** hay varias empresas o hay más de un perfil elegible en una misma empresa
- **THEN** `list_session_profiles` devuelve una fila por par elegible con los nombres de empresa y perfil
- **AND** la consulta no consume el comprobante de selección ni sustituye la sesión anterior

#### Scenario: Ningún perfil disponible
- **WHEN** una cuenta habilitada completa la autenticación y carece de pares elegibles, incluso tras perder su último acceso
- **THEN** `finish_login` emite el comprobante de un solo uso `SELECT_PROFILE` y `open_session` vuelve a comprobar la ausencia de pares al recibir ambos UUID nulos
- **AND** tras confirmar la apertura se obtiene una sesión `PERSONAL` sin empresa ni perfil activos
- **AND** se rechazan las operaciones del ERP sin inventar una empresa ni otorgar permisos empresariales

#### Scenario: Apertura personal sin confirmar
- **WHEN** una cuenta supera la comprobación de credenciales sin perfiles disponibles pero la apertura de la sesión personal no se confirma
- **THEN** el comprobante `SELECT_PROFILE` y la lista vacía por sí solos no generan una sesión vigente
- **AND** si se revierte la apertura, la sesión anterior conserva su vigencia original siempre que siga siendo válida

#### Scenario: Selección inválida o vencida
- **WHEN** el comprobante expiró, se consumió o la combinación ya no está autorizada
- **THEN** no se entrega una nueva sesión ni se revoca la anterior como consecuencia de esa selección

#### Scenario: Apertura exitosa en un segundo dispositivo
- **WHEN** se confirma la apertura de una sesión en otra empresa de la misma cuenta
- **THEN** la credencial anterior deja de validar, solo la nueva sesión queda vigente y el comprobante usado no se puede reutilizar

### Requirement: Contexto visible y permisos efectivos

`get_session_context` MUST identificar por la huella de sesión el ámbito, el usuario, el vencimiento absoluto y `must_update`. En el ámbito empresarial devuelve también los identificadores y nombres de empresa y perfil, `requires_setup` y los códigos efectivos del perfil elegido.

#### Scenario: Consulta del espacio personal
- **WHEN** se consulta una sesión personal válida
- **THEN** se devuelven los nombres de `app_user`, el vencimiento y `must_update`, con empresa y perfil nulos y `permissions` vacío
- **AND** después de volver desde una empresa, la respuesta excluye los datos de su ficha local y los pendientes de configuración de esa empresa

#### Scenario: Restauración con varios perfiles asignados
- **WHEN** el usuario restaura una sesión válida y solo otro perfil posee un permiso determinado
- **THEN** la respuesta excluye ese permiso y toda información de otras empresas
- **AND** el usuario recibe únicamente los permisos activos con asignación activa dentro de su perfil actual

#### Scenario: Perfil vigente sin permisos efectivos
- **WHEN** existe una sesión válida y el perfil elegido carece de permisos activos
- **THEN** el contexto incluye una lista de permisos vacía y conserva el perfil elegido
- **AND** las operaciones que exigen permiso se deniegan sin impedir el cambio autorizado de contexto o el cierre

#### Scenario: Permiso retirado durante la sesión
- **WHEN** se retira un permiso tras consultar el contexto
- **THEN** la operación protegida comprueba de nuevo el permiso y rechaza el acceso
- **AND** la siguiente consulta de contexto omite el código retirado

#### Scenario: Sesión vencida o revocada
- **WHEN** la sesión alcanza ocho horas de vigencia, acumula 30 minutos de inactividad o se revoca la sesión misma
- **THEN** la consulta no devuelve filas
- **AND** se impide la operación de negocio solicitada

### Requirement: Cambio de empresa o perfil con contraseña

`switch_session` MUST exigir la comprobación de credenciales de la cuenta activa para entrar al ERP desde una sesión personal o cambiar de par y conservar la sesión anterior ante una selección fallida, siempre que continúe siendo válida.

#### Scenario: Regreso al espacio personal y nueva entrada
- **WHEN** se vuelve voluntariamente al espacio personal desde la empresa
- **THEN** se rota la credencial sin pedir contraseña, se audita la transición y se conserva el vencimiento absoluto original
- **AND** regresar al ERP requiere la contraseña de la misma cuenta incluso para el último perfil utilizado

#### Scenario: Credencial del contexto anterior
- **WHEN** se confirma una transición de ámbito, empresa o perfil
- **THEN** `validate_session` deja de devolver filas para la huella anterior aunque la cuenta mantenga ambos perfiles

#### Scenario: Cambio exitoso
- **WHEN** la contraseña es correcta, la sesión origen sigue vigente y el destino está autorizado
- **THEN** se abre una única sesión de destino con una credencial nueva, se invalida la anterior y se audita la transición sin ampliar el vencimiento absoluto original
- **AND** el nuevo contexto contiene exclusivamente los nombres y permisos del destino

#### Scenario: El perfil de destino pierde su asignación
- **WHEN** la contraseña es correcta y la asignación de destino deja de estar disponible antes de abrir la nueva sesión
- **THEN** se informa el rechazo sin cerrar ni reemplazar la sesión origen válida
- **AND** al revertir la transición no queda un comprobante nuevo reutilizable

#### Scenario: Contraseña incorrecta al cambiar
- **WHEN** la comparación falla
- **THEN** se registra un único intento fallido y no se cambia de contexto
- **AND** se mantienen los límites de bloqueo de la cuenta

#### Scenario: La sesión origen se cierra durante la comparación
- **WHEN** se revoca la sesión de origen antes de confirmar el cambio
- **THEN** el cambio se rechaza sin sustituir otra sesión vigente mediante la solicitud anterior

### Requirement: Verificación, recuperación y cierre

PostgreSQL MUST respetar la finalidad, la vigencia y el consumo único de los comprobantes de cuenta, independientes de las invitaciones.

#### Scenario: Solicitud de enlace
- **WHEN** se solicita un enlace para un correo habilitado o uno inexistente
- **THEN** la función devuelve el correo normalizado si procede la emisión o `NULL` si la cuenta no es elegible
- **AND** solo una emisión válida registra la huella y sustituye el comprobante anterior de la misma finalidad

#### Scenario: Enlace renovado o de otra finalidad
- **WHEN** se presenta el enlace anterior tras un reenvío, un token usado, uno vencido o uno de otra finalidad
- **THEN** la operación se rechaza sin verificar el correo ni cambiar la contraseña

#### Scenario: Contraseña reemplazada
- **WHEN** se confirma un cambio o recuperación válido
- **THEN** se invalidan las demás credenciales pendientes y la sesión anterior
- **AND** se exige volver a iniciar sesión y se conserva el requisito de verificar el correo

#### Scenario: Cierre repetido
- **WHEN** se solicita el cierre dos veces con la misma credencial
- **THEN** solo el primer cierre efectivo registra el evento y la segunda llamada devuelve `false`

### Requirement: Operaciones y errores del ERP

El contrato SQL MUST distinguir resultados válidos sin datos, falta de permisos, conflictos de negocio y fallos internos mediante los retornos y códigos `SQLSTATE` de cada función.

#### Scenario: Resolución de cédula o RUC en la empresa activa
- **WHEN** el operador autorizado busca un documento válido
- **THEN** `resolve_person` devuelve la ficha local compatible o cero filas si no existe en esa empresa
- **AND** el alta vuelve a validar el documento y los datos requeridos sin sobrescribir otra ficha
- **AND** un rechazo por falta de permiso produce `N3001` y se distingue de una búsqueda sin coincidencias

#### Scenario: Teléfono del cliente por empresa
- **WHEN** una empresa da de alta como cliente a una persona que ya tiene cuenta o es cliente de otra empresa
- **THEN** la empresa aporta un teléfono de contacto obligatorio para su propio registro de cliente
- **AND** la ficha local de persona se mantiene sin teléfono y cualquier cambio de contacto queda limitado a esa empresa

#### Scenario: Cliente de otra empresa
- **WHEN** se intenta editar un cliente ajeno al contexto activo
- **THEN** se devuelve el mismo resultado que para un cliente ausente en esa empresa y no se modifican datos

#### Scenario: Solicitud empresarial desde una sesión personal
- **WHEN** una sesión `PERSONAL` intenta operar enviando el identificador de una empresa y un perfil
- **THEN** se rechaza la operación sin sustituir el ámbito ni conceder permisos

#### Scenario: Operación repetida sin cambios
- **WHEN** una función de negocio devuelve `NOOP`
- **THEN** la operación conserva el estado anterior sin duplicar eventos de modificación
