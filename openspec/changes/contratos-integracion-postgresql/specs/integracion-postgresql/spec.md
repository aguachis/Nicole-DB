## ADDED Requirements

### Requirement: Identidad de la cuenta y separación de servicios

El backend MUST usar una conexión del grupo autorizado para cada operación y derivar la identidad del actor desde la autenticación o la sesión validada. La contraseña solo se compara en el backend.

#### Scenario: Alta de una cuenta global
- **WHEN** se registra una empresa con una cuenta nueva
- **THEN** el servicio de registro recibe el hash de contraseña y obtiene los identificadores del alta atómica
- **AND** el servicio de autenticación solicita la verificación del correo una vez confirmada el alta
- **AND** la cuenta permanece sin acceso operativo hasta la verificación

#### Scenario: Una persona intenta crear otra cuenta
- **WHEN** la persona ya tiene cuenta y se intenta otra alta con un correo distinto
- **THEN** se rechaza la duplicación y se revierten las escrituras parciales de esa alta
- **AND** el acceso a otra empresa requiere reutilizar la cuenta original

#### Scenario: El formulario aporta datos internos
- **WHEN** el navegador intenta determinar el usuario actor, la versión de credenciales, el resultado de la comparación o la confirmación de identidad
- **THEN** esos valores no se usan como evidencia de autenticación ni autorización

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

El backend MUST contar combinaciones vigentes de empresa y perfil de la cuenta autenticada. La apertura debe verificar de nuevo la combinación y sustituir cualquier sesión anterior únicamente al confirmar la transacción.

#### Scenario: Una combinación
- **WHEN** la lista contiene exactamente una empresa con un solo perfil autorizado
- **THEN** el backend abre la sesión con ese par sin mostrar el selector
- **AND** entrega la credencial solo tras confirmar el éxito

#### Scenario: Varias combinaciones
- **WHEN** hay varias empresas o hay más de un perfil elegible en una misma empresa
- **THEN** el frontend muestra los nombres y permite elegir un par de la lista
- **AND** la comprobación de contraseña y la presentación del selector conservan la sesión anterior

#### Scenario: Ningún perfil disponible
- **WHEN** el inicio devuelve `NO_ACCESS` o ya no quedan opciones al consultarlas
- **THEN** se informa la falta de acceso sin crear una sesión ni inventar un perfil

#### Scenario: Selección inválida o vencida
- **WHEN** el comprobante expiró, se consumió o la combinación ya no está autorizada
- **THEN** no se entrega una nueva sesión ni se revoca la anterior como consecuencia de esa selección

#### Scenario: Apertura exitosa en un segundo dispositivo
- **WHEN** se confirma la apertura de una sesión en otra empresa de la misma cuenta
- **THEN** la credencial anterior deja de validar, solo la nueva sesión queda vigente y el comprobante usado no se puede reutilizar

### Requirement: Contexto visible y permisos efectivos

`GET /api/auth/me` MUST resolver la sesión sin aceptar identificadores del actor desde el cliente. Debe entregar los tres UUID, los nombres del usuario, empresa y perfil, el vencimiento absoluto, `mustUpdate` y los códigos activos del perfil elegido.

#### Scenario: Restauración con varios perfiles asignados
- **WHEN** el usuario restaura una sesión válida y solo otro perfil posee un permiso determinado
- **THEN** la respuesta excluye ese permiso y toda información de otras empresas
- **AND** el usuario recibe únicamente los permisos activos con asignación activa dentro de su perfil actual

#### Scenario: Perfil vigente sin permisos efectivos
- **WHEN** existe una sesión válida y el perfil elegido carece de permisos activos
- **THEN** el contexto incluye una lista de permisos vacía y conserva el perfil elegido

#### Scenario: Permiso retirado durante la sesión
- **WHEN** un permiso se retira después de cargar el menú
- **THEN** la operación protegida comprueba de nuevo el permiso y rechaza el acceso
- **AND** la siguiente consulta de contexto omite el código retirado

#### Scenario: Sesión vencida o revocada
- **WHEN** la sesión alcanza ocho horas de vigencia, acumula 30 minutos de inactividad, se revoca o pierde su asignación activa
- **THEN** se rechaza la consulta sin devolver contexto y el cliente descarta la credencial rechazada
- **AND** se impide la operación de negocio solicitada

### Requirement: Cambio de empresa o perfil con contraseña

El cambio de empresa o perfil MUST comprobar la contraseña de la misma cuenta de la sesión vigente y conservar la sesión anterior ante una selección fallida, siempre que continúe siendo válida.

#### Scenario: Cambio exitoso
- **WHEN** la contraseña es correcta, la sesión origen sigue vigente y el destino está autorizado
- **THEN** se abre una única sesión de destino con una credencial nueva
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

#### Scenario: Persona sin coincidencia
- **WHEN** `resolve_person` devuelve cero filas para un documento válido
- **THEN** el frontend puede continuar con el alta manual sin tratar la ausencia como fallo de sesión

#### Scenario: Cliente de otra empresa
- **WHEN** se intenta editar un cliente ajeno al contexto activo
- **THEN** se devuelve el mismo resultado que para un cliente ausente en esa empresa y no se modifican datos

#### Scenario: Revocación y posterior vinculación local
- **WHEN** se revoca el acceso de una cuenta a una empresa y después se la vincula a un perfil concreto de esa empresa
- **THEN** solo se reactiva el perfil elegido y la sesión revocada sigue inválida
- **AND** se conservan las asignaciones de las demás empresas

#### Scenario: Operación repetida sin cambios
- **WHEN** una función de negocio devuelve `NOOP`
- **THEN** se comunica que no hubo cambios sin inventar una modificación ni duplicar eventos
