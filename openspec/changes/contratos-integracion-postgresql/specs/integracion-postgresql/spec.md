## ADDED Requirements

### Requirement: Identidad de la cuenta y separación de servicios

El backend MUST usar una conexión del grupo autorizado para cada operación y derivar la identidad del actor desde la autenticación o la sesión validada. La contraseña solo se compara en el backend.

#### Scenario: Alta de la primera cuenta de una persona
- **WHEN** una persona nueva registra su propia empresa con tipo y número de identificación, nombres, apellidos, correo, contraseña, RUC y razón social
- **THEN** el servicio de registro recibe el hash de contraseña y obtiene los identificadores del alta atómica
- **AND** el servicio de autenticación solicita la verificación del correo una vez confirmada el alta
- **AND** la cuenta permanece sin acceso operativo hasta la verificación
- **AND** el titular figura inicialmente como representante y administrador, con `must_update = false` y sin cambio de contraseña exigido por el alta

#### Scenario: Cuentas independientes con correos diferentes
- **WHEN** otra empresa invita a un correo libre y el destinatario verifica su correo, confirma el vínculo y acepta
- **THEN** se admite otro `user_id` con contraseña propia y la ficha de la empresa que invita
- **AND** cada cuenta mantiene su verificación, bloqueo, recuperación, sesión, invitaciones y selector independientes
- **AND** entrar en la otra cuenta exige autenticarse con ella

#### Scenario: Una misma cuenta en varias empresas
- **WHEN** una cuenta verificada acepta invitaciones válidas de dos empresas distintas
- **THEN** se utiliza el mismo `user_id` con dos vínculos `user_company` con `person_id` distintos y los perfiles autorizados en cada una
- **AND** el selector de esa cuenta no muestra empresas ni perfiles asignados exclusivamente a otra cuenta del mismo titular

#### Scenario: Segunda vinculación local
- **WHEN** la misma persona ya tiene un vínculo activo en la empresa e intentan incorporarla con otra cuenta, incluso sin perfiles o durante un bloqueo local
- **THEN** se impide el segundo vínculo y se conserva la cuenta vinculada
- **AND** dos aceptaciones concurrentes tampoco pueden dejar dos cuentas activas para la misma persona y empresa

#### Scenario: El formulario aporta datos internos
- **WHEN** el navegador intenta determinar el usuario actor, la versión de credenciales, el resultado de la comparación o la confirmación de identidad
- **THEN** esos valores no se usan como evidencia de autenticación ni autorización

### Requirement: Registro y resolución privada de coincidencias

Nicole MUST mantener una persona por documento dentro de cada empresa y una sola empresa operadora por RUC en Nicole. El correo de acceso normalizado es único en la plataforma. Cada ficha admite como máximo una cuenta vinculada activamente en su empresa. El registro público evita revelar la existencia de personas, correos, cuentas y empresas.

#### Scenario: Alta propia de alguien que ya es cliente en otra empresa
- **WHEN** un titular registra una nueva empresa con un documento que otra empresa tiene registrado como cliente
- **THEN** se crea una ficha en la nueva empresa con otro `person_id` sin consultar, revelar ni modificar la del cliente
- **AND** el titular no obtiene acceso a la empresa anterior y la coincidencia no activa `must_update` ni impone videollamada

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
- **WHEN** el titular intenta registrarse de nuevo desde la entrada pública
- **THEN** se envían instrucciones al correo registrado para autenticarse y continuar
- **AND** se conservan su cuenta, contraseña y accesos sin crear automáticamente otra empresa

#### Scenario: El correo pertenece a otra persona
- **WHEN** el registro usa un correo ocupado por una identidad distinta
- **THEN** se conserva intacta la cuenta anterior y se impide la duplicación
- **AND** el estado y el mensaje públicos son los mismos que para una solicitud aceptada, con orientación para revisar los datos, intentar otro correo, iniciar sesión, recuperar acceso o contactar a soporte

#### Scenario: El titular perdió acceso a su correo
- **WHEN** el titular solicita recuperar el acceso a una cuenta específica y ha perdido el control de su correo
- **THEN** se ofrece recuperación mediante el correo original o mediante soporte autorizado de Nicole con acreditación de identidad
- **AND** se conservan las fichas locales, la cuenta, el historial y las vinculaciones vigentes sin otorgar a un administrador local la facultad de sustituir el correo global

#### Scenario: Nueva empresa desde el espacio personal
- **WHEN** una cuenta habilitada y verificada registra un RUC nuevo con su razón social
- **THEN** se crea una empresa independiente con su administrador inicial, reutilizando la cuenta y creando una nueva persona local sin exigir permisos en otra empresa
- **AND** se preservan los accesos, la contraseña y el estado de actualización personal de la cuenta
- **AND** si falta el documento local, el titular puede completar su primera identificación sin importar identificaciones de otras empresas

#### Scenario: RUC ya registrado
- **WHEN** se presenta el RUC de una empresa existente
- **THEN** se evita una segunda empresa y se conserva la respuesta pública uniforme
- **AND** tras autenticarse, quien ya tiene acceso puede ingresar y quien carece de acceso puede solicitar una invitación autorizada
- **AND** un establecimiento adicional corresponde a una sucursal de la misma empresa

#### Scenario: Pérdida del acceso administrativo a la empresa
- **WHEN** falta un administrador disponible para recuperar el control de una empresa
- **THEN** la recuperación corresponde a soporte autorizado de Nicole previa acreditación de la representación
- **AND** se conserva la empresa, sus establecimientos, clientes, documentos e historial y se distingue al representante legal del creador y del administrador

### Requirement: Confirmación de cuenta y correcciones por empresa

Nicole MUST aplicar `must_update` por cuenta, separado del cambio obligatorio de contraseña y de la configuración de cada empresa. Los nombres de la cuenta se mantienen separados de los nombres legales locales y de los contactos comerciales.

#### Scenario: Confirmación personal pendiente
- **WHEN** una cuenta autenticada tiene `mustUpdate = true`, incluso si su perfil carece de permisos
- **THEN** el usuario puede consultar y confirmar sus datos propios, gestionar su contraseña y cerrar sesión
- **AND** se impiden las operaciones del ERP hasta que el servidor confirme la actualización personal
- **AND** se requieren nombre y apellido, el segundo nombre es opcional y el formulario no cambia documento ni correo de acceso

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

#### Scenario: Desbloqueo desde el listado de Nicole
- **WHEN** el superadministrador de Nicole inicia sesión y consulta la pantalla de empresas registradas
- **THEN** puede identificar las empresas bloqueadas y desbloquear la seleccionada después de comprobar la representación legal sin tener que cargar documentos en Nicole
- **AND** la acción conserva el estado de verificación del correo, deja pendiente la configuración inicial y mantiene intactas las demás empresas

#### Scenario: Administrador de una empresa sin autorización de plataforma
- **WHEN** un administrador empresarial intenta consultar el listado global o desbloquear una empresa con sus permisos empresariales
- **THEN** se rechaza la operación y la empresa conserva su estado

### Requirement: Configuración inicial por empresa

Nicole MUST controlar el pendiente empresarial mediante `company.setup_completed_at`. El servidor impide operar en la empresa pendiente hasta que se complete su configuración.

#### Scenario: Alta y primera configuración
- **WHEN** se registra una empresa con su primera sucursal y punto de emisión
- **THEN** la sucursal inicial es la única matriz activa por `is_main`, independientemente de su nombre y código, y la empresa comienza con `setup_completed_at` nulo
- **AND** tras el desbloqueo de la empresa, la verificación del correo y la confirmación personal que corresponda, el responsable autorizado recibe un formulario con datos generales, representante, información tributaria, matriz, punto de emisión y parámetros regionales

#### Scenario: Borrador manual y compartido
- **WHEN** un usuario con `company.setup` en el perfil activo guarda un formulario incompleto con datos de formato válido
- **THEN** se conserva como borrador de esa empresa con `setup_completed_at` nulo y otro usuario autorizado de la empresa puede retomarlo
- **AND** se rechazan formatos incorrectos y el acceso al borrador desde otra empresa

#### Scenario: Permiso de configuración y bloqueo operativo
- **WHEN** la empresa está desbloqueada y pendiente de configuración
- **THEN** el administrador inicial recibe `company.setup` y solo los perfiles con ese permiso efectivo pueden consultar, guardar o finalizar el borrador
- **AND** `company.update` por sí solo es insuficiente y `must_update` se atiende antes
- **AND** la interfaz, el backend y PostgreSQL impiden crear clientes, invitar, administrar perfiles o permisos, abrir más sucursales y operar inventario, facturación o contabilidad en esa empresa
- **AND** una vez atendido el pendiente personal se permiten acciones personales, contraseña, invitaciones recibidas, registro de otras empresas, cambio a empresas habilitadas y cierre

#### Scenario: Finalización incompleta o fallida
- **WHEN** falta un dato obligatorio, se pierde el permiso o falla una escritura al finalizar
- **THEN** ninguna parte de la configuración final queda aplicada y se conserva el último borrador guardado con el bloqueo operativo

#### Scenario: Finalización e independencia de direcciones
- **WHEN** se completa correctamente la configuración con una sola dirección inicial
- **THEN** se confirman juntos los datos de empresa, matriz y punto de emisión, con la dirección inicial en empresa y matriz, la fecha y el usuario responsable de finalizar
- **AND** se habilitan las operaciones autorizadas por el perfil activo y `company.setup` deja de habilitar el formulario inicial
- **AND** las ediciones posteriores de cada dirección son independientes

#### Scenario: Interrupción y múltiples empresas
- **WHEN** se abandona la configuración de una empresa mientras otra ya está configurada
- **THEN** se retoma el pendiente al volver a la primera sin bloquear la operación autorizada en la segunda

### Requirement: Datos generales, representante y matriz

El formulario de Nicole MUST aplicar las validaciones acordadas antes de finalizar. Las modificaciones posteriores requieren `company.update` y los permisos específicos que correspondan.

#### Scenario: Identificación y contacto empresarial
- **WHEN** el responsable completa los datos generales
- **THEN** el RUC registrado permanece bloqueado y la razón social precargada es editable y obligatoria
- **AND** se admite omitir el nombre comercial y se exige dirección y correo empresarial válido, precargado del correo de acceso
- **AND** editar el correo empresarial deja intactas las credenciales

#### Scenario: Representante diferente del creador
- **WHEN** el titular inicial confirma su representación o designa a otra persona acreditando identidad y representación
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
- **AND** se mantienen `USD` y `es` fijos, se permite `America/Guayaquil` por defecto o `Pacific/Galapagos` y se presentan los instantes según la zona elegida
- **AND** finalizar no exige secuenciales, firma, certificado, contraseña del certificado ni configuración del ambiente de emisión

### Requirement: Información tributaria compatible

Nicole MUST validar los nueve campos tributarios aplicables, mantener `taxpayer_type` separado de `person_type` y limitar la selección de `tax_regime` a los pares de `taxpayer_type_regime`.

#### Scenario: Seis combinaciones tributarias iniciales
- **WHEN** se eligen el tipo de contribuyente y el régimen, ambos obligatorios
- **THEN** `N` y `S` admiten `GENERAL` y `RIMPE_EM`, solo `N` admite `RIMPE_NP` y solo `S` admite `SIMPLIFIED`
- **AND** el formulario filtra las opciones y la FK compuesta de la empresa rechaza pares incompatibles aunque se omita el formulario

#### Scenario: Datos tributarios pendientes al registrar
- **WHEN** se registra una empresa y aún faltan respuestas tributarias
- **THEN** el alta conserva `setup_completed_at` nulo y al abrir el contexto tras el desbloqueo se indica `requires_setup = true`
- **AND** se admite un borrador incompleto y se rechaza cualquier par incompatible de tipo y régimen que se haya indicado
- **AND** al finalizar se exigen ambos valores y las cuatro respuestas explícitas, sin interpretar el valor predeterminado de obligación contable como una respuesta del titular

#### Scenario: Condiciones y resoluciones
- **WHEN** se confirma la información tributaria
- **THEN** se exige respuesta explícita para obligación contable, contribuyente especial, agente de retención y artesano calificado
- **AND** cada una de las tres últimas respuestas afirmativas exige su propio número de resolución o calificación
- **AND** cada respuesta negativa oculta el número correspondiente y lo guarda como `NULL`
- **AND** todo cambio posterior requiere autorización y auditoría

### Requirement: Incorporación mediante invitación y aceptación explícita

Toda incorporación de otra persona a una empresa MUST requerir una invitación en `company_invitation` y consentimiento explícito del destinatario. El administrador usa el mismo formulario y recibe una respuesta uniforme para personas con y sin cuenta.

#### Scenario: Destinatario sin cuenta
- **WHEN** un administrador autorizado invita a un nuevo usuario indicando su identidad, correo y perfil
- **THEN** se envía la invitación por correo sin solicitar una clave al administrador ni distribuir contraseñas temporales
- **AND** el destinatario acepta, verifica su correo, elige su contraseña y completa la confirmación personal obligatoria antes de operar

#### Scenario: Destinatario con cuenta
- **WHEN** la invitación corresponde a una cuenta existente
- **THEN** se notifica por correo y se muestra en su espacio personal con la empresa y el perfil ofrecido
- **AND** la persona autenticada puede aceptar o rechazar sin revelar sus demás vínculos al administrador

#### Scenario: Concesión del acceso autorizado
- **WHEN** se confirma la aceptación y se comprueban vigencia, identidad del destinatario, autorización y perfil de destino
- **THEN** se registran en una transacción la aceptación, su auditoría, la vinculación con la persona de esa empresa y la asignación del perfil
- **AND** se conservan la contraseña de la cuenta existente, sus demás accesos y el contexto activo
- **AND** un fallo revierte la concesión completa

#### Scenario: Invitación pendiente o rechazada
- **WHEN** se abre el enlace sin aceptar o el destinatario rechaza la invitación
- **THEN** no se habilita acceso ni se modifican las asignaciones previas
- **AND** ante rechazo explícito se registra el resultado para la empresa que invitó

### Requirement: Vigencia e historial de invitaciones

Nicole MUST admitir una sola invitación `PENDING` vigente por empresa y persona, con siete días de vigencia, y conservar para cada acción el actor, la fecha y el historial.

#### Scenario: Oferta duplicada
- **WHEN** se intenta duplicar la oferta pendiente, incluso desde otro perfil o al mismo tiempo
- **THEN** se conserva la original y el operador autorizado de esa empresa puede reenviar, modificar el perfil o cancelar
- **AND** otra empresa puede invitar de forma independiente

#### Scenario: Correo de otro titular al invitar
- **WHEN** el vínculo local o una comprobación de titularidad detectan que el correo pertenece a otra persona
- **THEN** se impide el envío y se solicita otro correo sin identificar al titular ni reasignar la cuenta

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
- **WHEN** se crea la empresa o se modifican delegaciones
- **THEN** el administrador inicial recibe `profile.delegation.manage` y se exige ese permiso en el perfil activo para gestionar la matriz local
- **AND** los perfiles nuevos inician sin delegaciones, se impide ampliar las facultades propias y se auditan las modificaciones

#### Scenario: Asignación a un miembro activo
- **WHEN** el actor asigna a otra cuenta vinculada un perfil activo de esa empresa con `profile.assign` y delegación expresa desde su perfil activo
- **THEN** se ofrece el perfil en el selector sin nueva aceptación, se audita el cambio y se notifica por correo y en Nicole
- **AND** la sesión y los permisos del perfil actual permanecen iguales
- **AND** se rechaza la autoasignación, el destino ajeno a la empresa y la delegación inexistente o disponible solo en otro perfil

#### Scenario: Pérdida de autorización antes de aceptar
- **WHEN** el destinatario acepta y el responsable de la oferta ya no conserva vínculo, perfil, permisos o delegación vigentes
- **THEN** se deniega la vinculación, se mantiene `PENDING` con el vencimiento original y se pide contactar a la empresa sin revelar el motivo interno
- **AND** otro responsable autorizado puede revalidarla mediante reenvío, renovando enlace y plazo y registrando tanto al creador como al nuevo responsable
- **AND** al aceptar se revalida la autorización de ese responsable aunque esté desconectado
- **AND** la pérdida de delegación no retira perfiles ya concedidos

### Requirement: Revocación, bloqueo y reincorporación

Nicole MUST distinguir la asignación individual del vínculo empresarial. Las decisiones locales conservan la cuenta, su historial y los accesos a otras empresas.

#### Scenario: Retiro del perfil en uso
- **WHEN** se retira el perfil activo de una cuenta autenticada
- **THEN** se impide su uso inmediatamente, se avisa al titular y se descarta el contexto empresarial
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
- **AND** la reincorporación requiere una nueva invitación aceptada y auditada, reutilizando persona, cuenta y vínculo cuando corresponda
- **AND** solo queda habilitado el perfil ofrecido y la sesión revocada no vuelve a ser válida

### Requirement: Inicio de sesión por correo y contraseña

El servicio de autenticación MUST registrar una sola resolución por intento y preservar los fallos confirmados. El navegador solo recibe el resultado público y el siguiente paso permitido.

#### Scenario: Correo desconocido, bloqueo o contraseña incorrecta
- **WHEN** las credenciales se rechazan por cualquiera de estas causas
- **THEN** el backend confirma el resultado de `finish_login` con la auditoría correspondiente y entrega el mismo rechazo público
- **AND** la respuesta excluye hashes, comprobantes internos, versiones, contadores y detalles del bloqueo

#### Scenario: Quinto fallo consecutivo
- **WHEN** la cuenta alcanza cinco intentos fallidos consecutivos
- **THEN** el bloqueo dura 15 minutos y otro intento durante ese intervalo conserva el vencimiento original

#### Scenario: Requisitos previos al acceso
- **WHEN** la contraseña es válida y el correo está pendiente de verificación
- **THEN** se indica `VERIFY_EMAIL` sin abrir sesión
- **AND** una vez confirmado el correo, si se exige cambiar la contraseña se indica `PASSWORD_CHANGE` antes de ofrecer perfiles

### Requirement: Selección y apertura de una sola sesión

El backend MUST mantener una sola sesión vigente por cuenta entre los ámbitos personal y empresarial. Debe contar los pares empresa/perfil disponibles, revalidar el par al abrir el contexto empresarial y sustituir cualquier sesión anterior únicamente al confirmar la transacción.

#### Scenario: Integridad de los ámbitos
- **WHEN** se abre o cambia una sesión en `user_session`
- **THEN** `session_scope = PERSONAL` requiere empresa y perfil nulos y `session_scope = COMPANY` exige ambos valores con una asignación vigente de esa cuenta y empresa
- **AND** se rechazan otros ámbitos y las combinaciones incompletas

#### Scenario: Una combinación
- **WHEN** la lista contiene exactamente una empresa con un solo perfil autorizado
- **THEN** el backend abre la sesión con ese par sin mostrar el selector
- **AND** entrega la credencial solo tras confirmar el éxito

#### Scenario: Varias combinaciones
- **WHEN** hay varias empresas o hay más de un perfil elegible en una misma empresa
- **THEN** el selector inicial muestra los nombres y permite elegir un par de la lista sin repetir la contraseña recién verificada
- **AND** la comprobación de contraseña y la presentación del selector conservan la sesión anterior

#### Scenario: Ningún perfil disponible
- **WHEN** una cuenta habilitada completa la autenticación y carece de pares elegibles, incluso tras perder su último acceso
- **THEN** `finish_login` emite el comprobante de un solo uso `SELECT_PROFILE` y `open_session` vuelve a comprobar la ausencia de pares al recibir ambos UUID nulos
- **AND** tras confirmar la apertura accede a su espacio personal, sin empresa ni perfil activos, y puede administrar su cuenta, registrar una empresa o responder invitaciones
- **AND** se rechazan las operaciones del ERP sin inventar una empresa ni otorgar permisos empresariales

#### Scenario: Apertura personal sin confirmar
- **WHEN** una cuenta supera la comprobación de credenciales sin perfiles disponibles pero la apertura de la sesión personal no se confirma
- **THEN** el backend no comunica una sesión autenticada ni entrega una credencial nueva por el solo resultado `SELECT_PROFILE` o por la ausencia de perfiles
- **AND** si se revierte la apertura, la sesión anterior conserva su vigencia original siempre que siga siendo válida

#### Scenario: Selección inválida o vencida
- **WHEN** el comprobante expiró, se consumió o la combinación ya no está autorizada
- **THEN** no se entrega una nueva sesión ni se revoca la anterior como consecuencia de esa selección

#### Scenario: Apertura exitosa en un segundo dispositivo
- **WHEN** se confirma la apertura de una sesión en otra empresa de la misma cuenta
- **THEN** la credencial anterior deja de validar, solo la nueva sesión queda vigente y el comprobante usado no se puede reutilizar

### Requirement: Contexto visible y permisos efectivos

`GET /api/auth/me` MUST resolver la sesión sin aceptar identificadores del actor desde el cliente. Debe identificar el ámbito, el usuario, el vencimiento absoluto y `mustUpdate`. En el ámbito empresarial se entregan también los identificadores y nombres de empresa y perfil, `requiresSetup` y los códigos efectivos del perfil elegido.

#### Scenario: Consulta del espacio personal
- **WHEN** se consulta una sesión personal válida
- **THEN** se devuelven los nombres de `app_user`, el vencimiento y `mustUpdate` de la cuenta, con empresa y perfil nulos y una lista vacía de permisos
- **AND** después de volver desde una empresa, la respuesta excluye los datos de su ficha local y los pendientes de configuración de esa empresa

#### Scenario: Restauración con varios perfiles asignados
- **WHEN** el usuario restaura una sesión válida y solo otro perfil posee un permiso determinado
- **THEN** la respuesta excluye ese permiso y toda información de otras empresas
- **AND** el usuario recibe únicamente los permisos activos con asignación activa dentro de su perfil actual

#### Scenario: Perfil vigente sin permisos efectivos
- **WHEN** existe una sesión válida y el perfil elegido carece de permisos activos
- **THEN** el contexto incluye una lista de permisos vacía y conserva el perfil elegido
- **AND** después de atender los pendientes personales, se ofrece una pantalla informativa con acciones personales, actualización de permisos, cambio a otro contexto disponible y cierre, sin habilitar módulos empresariales

#### Scenario: Permiso retirado durante la sesión
- **WHEN** un permiso se retira después de cargar el menú
- **THEN** la operación protegida comprueba de nuevo el permiso y rechaza el acceso
- **AND** la siguiente consulta de contexto omite el código retirado

#### Scenario: Sesión vencida o revocada
- **WHEN** la sesión alcanza ocho horas de vigencia, acumula 30 minutos de inactividad o se revoca la sesión misma
- **THEN** se rechaza la consulta sin devolver contexto y el cliente descarta la credencial rechazada
- **AND** se impide la operación de negocio solicitada

### Requirement: Cambio de empresa o perfil con contraseña

El ingreso al ERP desde una sesión personal ya abierta y el cambio de empresa o perfil MUST comprobar la contraseña de la misma cuenta de la sesión vigente y conservar la sesión anterior ante una selección fallida, siempre que continúe siendo válida.

#### Scenario: Regreso al espacio personal y nueva entrada
- **WHEN** se vuelve voluntariamente al espacio personal desde la empresa
- **THEN** se rota la credencial sin pedir contraseña, se audita la transición y se conserva el vencimiento absoluto original
- **AND** regresar al ERP requiere la contraseña de la misma cuenta incluso para el último perfil utilizado

#### Scenario: Pestaña con datos anteriores
- **WHEN** se cambia la empresa, el perfil o el ámbito mientras otra pestaña conserva el contexto anterior
- **THEN** esa pestaña queda bloqueada, advierte sobre cambios sin guardar y solicita actualizar sin trasladar formularios al nuevo contexto
- **AND** el backend rechaza antes de escribir cualquier discrepancia entre el contexto esperado y la sesión, incluso si el usuario tiene permisos en ambos

#### Scenario: Cambio exitoso
- **WHEN** la contraseña es correcta, la sesión origen sigue vigente y el destino está autorizado
- **THEN** se abre una única sesión de destino con una credencial nueva, se invalida la anterior y se audita la transición sin ampliar el vencimiento absoluto original
- **AND** el frontend descarta el contexto anterior y carga los nombres y permisos del destino

#### Scenario: El perfil de destino pierde su asignación
- **WHEN** la contraseña es correcta y la asignación de destino deja de estar disponible antes de abrir la nueva sesión
- **THEN** se informa el rechazo sin cerrar ni reemplazar la sesión origen válida
- **AND** no se entrega un comprobante reutilizable al navegador

#### Scenario: Contraseña incorrecta al cambiar
- **WHEN** la comparación falla
- **THEN** se registra un único intento fallido y no se cambia de contexto
- **AND** se mantienen los límites de bloqueo de la cuenta

#### Scenario: La sesión origen se cierra durante la comparación
- **WHEN** se revoca la sesión de origen antes de confirmar el cambio
- **THEN** el cambio se rechaza sin sustituir otra sesión vigente mediante la solicitud anterior

### Requirement: Verificación, recuperación y cierre

El backend MUST respetar la finalidad, vigencia y consumo único de los comprobantes. La recuperación y el reenvío de verificación deben mantener una respuesta uniforme.

#### Scenario: Solicitud de enlace
- **WHEN** se solicita un enlace para un correo habilitado o uno inexistente
- **THEN** se devuelve el mismo estado y cuerpo públicos en ambos casos
- **AND** solo se envía correo al destinatario devuelto por la función después de confirmar la emisión

#### Scenario: Enlace renovado o de otra finalidad
- **WHEN** se presenta el enlace anterior tras un reenvío, un token usado, uno vencido o uno de otra finalidad
- **THEN** la operación se rechaza sin verificar el correo ni cambiar la contraseña

#### Scenario: Contraseña reemplazada
- **WHEN** se confirma un cambio o recuperación válido
- **THEN** se invalidan las demás credenciales pendientes y la sesión anterior
- **AND** se exige volver a iniciar sesión y se conserva el requisito de verificar el correo

#### Scenario: Cierre repetido
- **WHEN** se solicita el cierre dos veces con la misma credencial
- **THEN** se descarta la credencial del navegador y solo el primer cierre efectivo registra el evento

### Requirement: Operaciones y errores del ERP

El contrato MUST distinguir resultados válidos sin datos, falta de permisos, conflictos de negocio y fallos internos. El backend debe clasificar por operación y señales estructuradas sin enviar al navegador los mensajes de PostgreSQL.

#### Scenario: Resolución de cédula o RUC en la empresa activa
- **WHEN** el operador autorizado busca un documento válido
- **THEN** el backend usa la ficha local si existe y consulta al servicio externo solo ante ausencia local
- **AND** si recibe datos compatibles del documento solicitado, los usa para el alta en esa empresa sin sobrescribir otra ficha
- **AND** si no hay resultado, permite captura manual y valida los campos obligatorios antes de guardar
- **AND** un rechazo de permisos no provoca consultas externas ni habilita captura alternativa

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
- **THEN** se comunica que no hubo cambios sin inventar una modificación ni duplicar eventos
