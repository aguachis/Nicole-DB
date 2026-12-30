# Fase 6 · Contratos de integración de Nicole

## Why

Una persona puede trabajar en varias empresas, perder su último perfil o crear una empresa propia con la misma cuenta. La fase 6 define qué puede hacer en cada caso y cómo intercambian datos PostgreSQL 18, el backend y el frontend sin exponer relaciones entre empresas.

## What Changes

Los acuerdos de la fase 6 incorporan la decisión 12.1, opción B. Cada empresa mantiene sus personas e identificaciones. El [diseño](design.md#decisions) distingue los contratos vigentes del trabajo pendiente para backend y frontend. El registro ordinario prescinde de la videollamada obligatoria. La recuperación excepcional y la comprobación de representación se revisarán por separado.

El bloque 6.1 de autenticación y sesiones ya se verificó en PostgreSQL. El [bloque 6.2](tasks.md#continuidad) ya incluye los catálogos tributarios y la [configuración inicial](../../../database/postgresql/company-setup.md). La tarea 3.4 ya incluye el [desbloqueo manual en PostgreSQL](../../../database/postgresql/platform.md). Queda pendiente la integración con las aplicaciones. Antes de crear la base de desarrollo se verificará el lote ampliado en una base desechable.

### 1. Actualización personal y configuración de la empresa

- El registro propio solicita tipo y número de identificación, nombres, apellidos, correo, contraseña, RUC y razón social. El titular figura inicialmente como representante y recibe el perfil administrador. Se distinguen creador, representante legal y administrador.
- Toda empresa nueva queda registrada y bloqueada. El titular de una cuenta nueva recibe el enlace para verificar su correo. El superadministrador de Nicole usa su cuenta habitual con el rol global `SUPERADMIN` en el espacio personal, consulta el listado de empresas registradas y desbloquea la empresa seleccionada tras su revisión. La gestión de documentos queda para otro módulo.
- `app_user.must_update` exige confirmar los datos personales para un usuario nuevo por invitación. Parte en `false` en el registro propio de una persona nueva. El cambio obligatorio de contraseña tiene su propio indicador.
- Cada empresa empieza con `company.setup_completed_at` nulo y la consulta de sesión ya informa `requires_setup`. El bloque 6.2 incorpora `company.setup`, el borrador compartido y la finalización en una transacción. Se confirman representante, contactos, datos tributarios, matriz, punto de emisión y parámetros regionales. La dirección inicial se copia a la matriz una vez. El bloqueo operativo afecta solo a la empresa pendiente.
- **BREAKING** Cada `person` pertenece a una empresa y puede utilizarse como cliente, representante o persona asociada a una cuenta. Nombres, documentos y correcciones se gestionan en esa empresa. Los documentos emitidos conservan su identidad histórica.
- La búsqueda por cédula o RUC se hace en la empresa activa. Solo ante ausencia se consulta el servicio externo. Si no hay resultado se admite ingreso manual.

### 2. Espacio personal y acceso al ERP

- **BREAKING** Una cuenta habilitada y autenticada conserva su espacio personal aunque carezca de perfiles. Desde allí puede administrar su cuenta, consultar invitaciones y registrar empresas. Las operaciones del ERP requieren empresa, perfil y permisos efectivos.
- Una sesión vigente por cuenta distingue `PERSONAL` y `COMPANY`. Al iniciar se abre el único par elegible o se ofrece el selector. Un perfil sin permisos mantiene su contexto informativo. Volver al espacio personal conserva la autenticación. Entrar después al ERP o cambiar de empresa o perfil exige contraseña. Las transiciones renuevan la credencial, conservan el vencimiento original y bloquean las pestañas desactualizadas.

### 3. Registro, coincidencias y recuperación

- **BREAKING** Cada `app_user` mantiene nombres propios, correo único y credenciales independientes. No existe un directorio de personas compartido entre empresas. Una cuenta puede operar en varias empresas autorizadas mediante `user_company`, con una ficha local diferente en cada una. Cada empresa admite una sola cuenta activa por persona y varios perfiles. La pantalla distingue «Soy nuevo» y «Ya tengo cuenta». Se mantiene una empresa por RUC y una respuesta pública uniforme.
- Una cuenta verificada puede registrar otra empresa con RUC y razón social, incluso sin perfiles en otras empresas. Para un RUC existente se distingue el acceso vigente, la solicitud de invitación y la recuperación empresarial por soporte. La recuperación personal utiliza el correo original o soporte con acreditación de identidad.

### 4. Invitaciones y consentimiento

- **BREAKING** Toda incorporación o reincorporación de otra persona exige invitación y aceptación explícita. Una sola invitación pendiente por empresa y persona local vence a los siete días. El reenvío invalida el enlace anterior y reinicia el plazo. El titular nuevo define su contraseña. El existente recibe la oferta por correo y en su espacio personal.
- La matriz `profile_delegation` limita qué perfiles puede ofrecer o asignar el perfil activo. Un responsable autorizado puede revalidar una oferta pendiente. Añadir un perfil a un miembro activo requiere notificación y auditoría. Retirar un perfil, bloquear y desvincular tienen efectos diferentes sobre la sesión, el vínculo y las asignaciones.

## Capabilities

### New Capabilities

- `integracion-postgresql` reúne el [contrato y sus escenarios de aceptación](specs/integracion-postgresql/spec.md) para las cuentas, los accesos por empresa, la identidad, las invitaciones y los resultados del ERP.

### Modified Capabilities

## Impact

- **Base actual.** El [bootstrap](../../../database/README-bootstrap.md) tiene 32 tablas, 294 columnas, 74 índices y 22 triggers. Incluye [personas por empresa](../../../database/tables/03-create-table-person.sql), [vinculación local](../../../database/tables/07-create-table-user-company.sql), [matriz única activa](../../../database/tables/05-create-table-company-branch.sql), teléfono opcional de [cuenta](../../../database/tables/07-create-table-app-user.sql) y teléfono de [cliente](../../../database/tables/20-create-table-client.sql) por empresa. El inventario recoge las 37 funciones de los [tres servicios](../../../database/security/01-service-grants.sql).
- **Cambios pendientes.** Integrar las [sesiones](../../../database/postgresql/authentication.md) con las aplicaciones. Adaptar [registro](../../../database/postgresql/04-registration.sql) y [accesos](../../../database/postgresql/06-company-access.sql). Revisar los permisos para mantener las fichas locales. Integrar el formulario con las aplicaciones. Incorporar las invitaciones, las delegaciones y la auditoría de personas. Revisar firmas, restricciones, índices, permisos y totales al cerrar el diseño técnico.
- **Aplicaciones.** El backend valida el contexto y los permisos del perfil activo en cada operación empresarial. El frontend consulta `GET /api/auth/me`, aplica los pasos obligatorios y descarta los datos del contexto anterior. Las rutas y formatos adicionales siguen en revisión.
- **Alcance.** Esta revisión aplica la opción B y los contratos SQL de sesión y configuración al bootstrap nuevo y sus pruebas. Los demás contratos siguen en planificación. Quedan fuera las migraciones, las bases existentes y los contratos históricos de SQL Server. La configuración de secuenciales, firma, certificado y ambiente de emisión corresponde a la futura fase de facturación electrónica. El DBA verificará en una base vacía tablas, índices, semillas, funciones, roles y permisos en ese orden, y después el aislamiento, la sesión única y la auditoría según las [tareas](tasks.md).
