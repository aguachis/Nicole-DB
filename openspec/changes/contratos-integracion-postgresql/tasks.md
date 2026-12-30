## Continuidad

**Retomar `contratos-integracion-postgresql` en el bloque 6.2 por la tarea 3.4.** Revisar los [seis casos de alta y recuperación](design.md#13-coincidencias-segunda-empresa-y-recuperación) y la [continuidad técnica](design.md#continuidad).

1. PostgreSQL ya bloquea las empresas nuevas y adicionales. La [opción A](../../../database/postgresql/platform.md) reutiliza la cuenta y la sesión personal con el rol global `SUPERADMIN`. Falta integrar el envío del correo, las respuestas privadas y la recuperación de los seis casos en el backend, y conectar la pantalla de listado y desbloqueo. La gestión de documentos se desarrollará después.
2. Mantener los casos de 6.8 pendientes hasta probar las respuestas públicas. Para 6.7 falta la corrección auditada de la ficha local de 3.3. La integración externa de 3.17 depende del [proyecto de backend](design.md#proyecto-de-backend).
3. Verificar cada ampliación en una instalación nueva de PostgreSQL 18 desechable. Conservar intacta `nicole_db`.

**Evidencia del bloque 6.2.** Las nueve pruebas del propietario y la de roles pasaron en PostgreSQL 18.7 desechable. Se repitió la carga de catálogos y permisos. [Plataforma](../../../database/tests/platform.sql) comprueba el bloqueo tras verificar el correo, el aislamiento de los permisos, la revisión por otra cuenta y la aprobación de una sola empresa. [Integridad](../../../database/tests/schema-integrity.sql) comprueba los seis pares válidos, los dos incompatibles y las respuestas tributarias. [Configuración](../../../database/tests/company-setup.sql) cubre el borrador compartido, la autorización, la reversión ante fallo y la finalización sin facturación electrónica. Ver [contrato para las aplicaciones](../../../database/postgresql/company-setup.md).

**Concurrencia.** Con dos conexiones y responsables distintos de la misma empresa, la segunda finalización esperó el bloqueo de la primera. Al confirmar la primera, la segunda recibió `N3001` y se conservó el primer responsable. En dos desbloqueos simultáneos, el primero devolvió `APPROVED` y el segundo `NOOP`, con una única aprobación y el primer responsable. También se repitió la prueba de transacciones de sesión con el lote ampliado.

Al 29 de diciembre de 2026 hay 38 de 66 tareas completadas. El SQL del bloque 6.1 incluye sesiones `PERSONAL` y `COMPANY`, confirmación de cuenta, contexto, verificación de credenciales y rotación sin prórroga. La tarea 3.3 agrega `person.update`, `update_person` y `person_audit` con verificación en PostgreSQL 18 desechable. Se mantienen la opción B para las fichas locales por empresa y la instalación nueva. La tarea 2.9 queda para después.

**Evidencia del bloque 6.1.** Las siete pruebas del propietario, la de roles y la [prueba de transacciones](../../../database/tests/security/session-transactions.sql) pasaron en un clúster desechable de PostgreSQL 18.7. En la tarea 6.2 se probó la decisión de apertura o selección desde SQL. Las pruebas HTTP y de pantallas de 6.4, 6.5 y 6.14 esperan a las aplicaciones. La 6.13 conserva la parte de bloqueo y reincorporación por invitación para el bloque 6.3. La sección 7 se repetirá al completar el lote.

### Orden propuesto para continuar

Los bloques indican el orden sugerido dentro de la fase 6. La última columna remite a las tareas originales, que conservan su numeración. Algunas pruebas y contratos abarcan varios bloques.

| Bloque | Resultado esperado | Tareas relacionadas |
| --- | --- | --- |
| 6.1 · Autenticación y sesiones | Admitir `PERSONAL` y `COMPANY`, confirmar los datos de la cuenta, consultar el contexto y cambiarlo sin prolongar la sesión. | 4.1–4.7, 3.2, 5.1–5.2, 6.1–6.6, 6.13–6.14, 6.17 |
| 6.2 · Registro y configuración | Resolver coincidencias y habilitar el desbloqueo manual de empresas registradas. Completar los catálogos tributarios, el borrador, la matriz y el punto de emisión. | 3.4, 3.12–3.15, 3.17, 5.8, 6.7–6.8, 6.15–6.16 |
| 6.3 · Invitaciones y accesos | Exigir aceptación para incorporar usuarios. Aplicar delegación, asignación, retiro, bloqueo y desvinculación por empresa. | 3.5–3.11, 5.5, 5.7, 6.9, 6.11–6.13 |
| 6.4 · Personas, clientes y consultas | Auditar correcciones locales y completar las consultas prioritarias. Buscar primero en la empresa, después en el proveedor para cédula o RUC y permitir captura manual sin resultado. | 1.4, 3.3, 3.17, 5.3, 6.7 |
| 6.5 · Contratos de aplicación | Revisar rutas, JSON, cookies, CSRF, errores, transacciones y protección contra escrituras desde otra pestaña con contexto anterior. | 1.3, 5.1–5.8 |
| 6.6 · Verificación | Repetir la instalación y las pruebas SQL en una base desechable. Completar las pruebas HTTP y de interfaz cuando existan los servicios y las pantallas. | Secciones 6 y 7 |

Tras verificar el lote SQL se propone crear una base de desarrollo vacía con los tres accesos de servicio separados según la [guía de instalación](../../../database/README-bootstrap.md). Se puede preparar el backend en paralelo una vez definidos los contratos de sesión y registro y [elegido el proyecto](design.md#proyecto-de-backend).

## 1. Acuerdos funcionales y revisión del contrato

- [x] 1.1 Acordar el significado de `mustUpdate`, su separación de contraseña y configuración empresarial, y el destino sin perfiles o sin permisos. Ver [acuerdos 1 y 2](design.md#decisions).
- [x] 1.2 Acordar el tratamiento público de coincidencias, la recuperación de acceso, el registro de otras empresas y el consentimiento mediante invitaciones. Ver [acuerdos 3 y 4](design.md#decisions).
- [x] 1.3 Revisar el contrato de PostgreSQL del [diseño](design.md): firmas, valores de retorno (incluidos cero filas y `NOOP`), códigos `SQLSTATE`, datos de contexto que entrega la sesión (`session_scope`, `company_id`, `profile_id`, `must_update`, `requires_setup`, `permissions`, `platform_permissions`) y separación entre `nicole_registration`, `nicole_auth` y `nicole_api`.
- [x] 1.4 Priorizar por separado las consultas de catálogos, clientes, usuarios, perfiles y permisos que aún no tienen función. Identificar cuáles requieren sesión.

> **Nota de alcance (1.3):** Se ajustó la tarea 1.3 para acotarla al contrato de PostgreSQL porque este repositorio tiene como objetivo diseñar y construir la base de datos. Las decisiones propias de la capa HTTP —rutas/URLs de servicios, formato JSON (`camelCase`), cookies, protección CSRF, headers y transporte del contexto esperado para detectar pestañas desactualizadas— quedan fuera del alcance de BD y se mantienen en el [diseño](design.md) solo como referencia para cuando se implementen el backend y el frontend.
>
> **Acuerdo de priorización (1.4):** Ver [priorización cerrada en el diseño](design.md#priorización-de-operaciones-y-catálogos-14). P1 incluye catálogos y `client.read`. P2 incluye `user.read`, `profile.read/create/update`, `permission.read/assign` y `company.read` (detalle) / `company.update`. Los catálogos públicos (sin sesión) son `IDENTIFICATION` (excluyendo `CONSUMIDOR_FINAL` para registro), `PROVINCE`, `CANTON`, `TAXPAYER_TYPE` y `TAX_REGIME` (con `taxpayer_type_regime`); `PERSON_TYPE` y `STATUS` requieren sesión. No se crearán funciones de empresa para `user.update` ni `user.deactivate` porque `app_user` es global y la gestión local ya se cubre con `user_company` (`revoke_company_access` / `set_company_access_blocked`, inactivando en vez de borrar) y `person.update` (3.3).

## 2. Preguntas complementarias de la fase 6

Las secciones 1 y 2 registran decisiones funcionales. La [decisión 12.1](design.md#decisions) reemplaza la identidad compartida de los acuerdos iniciales. El procedimiento de soporte se aplaza y no bloquea el trabajo ordinario del backend.

- [x] 2.1 Pregunta 5. Acordar siete días, reenvío, cambio de perfil, duplicados, estados terminales, cancelación e historial.
- [x] 2.2 Pregunta 6. Separar identidad y cuentas, mantener correo único y una cuenta activa por persona y empresa. Resolver discrepancias en las invitaciones.
- [x] 2.3 Pregunta 7. Acordar asignación directa con notificaciones, matriz de delegaciones y revalidación de la oferta pendiente.
- [x] 2.4 Pregunta 8. Diferenciar retiro del perfil, bloqueo temporal, desvinculación y reincorporación por invitación.
- [x] 2.5 Pregunta 9. Conservar cuentas multiempresa, definir `session_scope`, transiciones, vencimiento original y bloqueo de pestañas anteriores.
- [x] 2.6 Pregunta 10. Acordar formulario, catálogos, restricciones, borrador compartido, `company.setup` y separación de facturación electrónica.
- [x] 2.7 Pregunta 11.1. Suprimir la acreditación manual universal. Consultar primero en la empresa, después al proveedor para cédula o RUC y aceptar captura manual sin resultado.
- [x] 2.8 Pregunta 12.1. Adoptar la opción B. Personas, documentos y correcciones locales. Cuenta global con nombres propios y una ficha por empresa mediante `user_company`.
- [ ] 2.9 Más adelante, definir la acreditación de representación y el módulo de documentación, las disputas, la recuperación excepcional de cuentas y empresas y las evidencias de soporte.

## 3. Preparar los cambios de esquema y flujos acordados

- [x] 3.1 Aplicar el aislamiento a `person`, `person_identification`, representantes y clientes. Desacoplar `app_user`, enlazar `user_company.person_id` y garantizar una sola cuenta activa por ficha incluso con bloqueo, concurrencia o reactivación. Mantener el correo único.
- [x] 3.2 Definir el alta y la confirmación de `must_update` según el origen de la cuenta, incluida la confirmación sin cambios. Mantener aparte la contraseña y el teléfono opcional de cuenta.
- [x] 3.3 Incorporar `person.update`, la corrección autorizada en la empresa activa y `person_audit` por empresa. Preservar las demás fichas, la cuenta y el historial documental.
- [ ] 3.4 Registrar bloqueadas las empresas nuevas y adicionales. Reservar al superadministrador autenticado de Nicole el listado global y la acción de desbloquear la empresa seleccionada. Exigir el desbloqueo antes de la configuración inicial. Mantener el envío de verificación del correo, las coincidencias privadas y las recuperaciones de los casos 3.1 a 3.6 del diseño.
- [ ] 3.5 Incorporar `company_invitation`, consulta personal y administrativa, notificación, aceptación, rechazo y evidencia de consentimiento. Revisar las vías actuales de `create_user` y `assign_company_access` para evitar altas directas sin aceptación.
- [ ] 3.6 Revisar claves foráneas, integridad por empresa, índices justificados, auditoría y atomicidad al conceder el acceso y asignar el perfil.
- [ ] 3.7 Incorporar la vigencia de siete días, la unicidad por persona y empresa, reenvío, cambios de perfil, cancelación, estados finales e historial de responsables y enlaces invalidados.
- [ ] 3.8 Incorporar `profile_delegation` por empresa y `profile.delegation.manage` en el administrador inicial. Impedir autoasignación y ampliación de facultades propias. Revisar el control corporativo existente y definir la inicialización de la matriz.
- [ ] 3.9 Aplicar la matriz al invitar, modificar, reenviar y asignar. Revalidar al responsable antes de aceptar y admitir reenvío por otro autorizado sin perder la autoría.
- [ ] 3.10 Incorporar asignación individual con `profile.assign`, notificación en Nicole y por correo, auditoría y retiro individual con `profile.revoke` sin desactivar el vínculo al perder el último perfil.
- [ ] 3.11 Distinguir bloqueo, retiro durante el bloqueo, desbloqueo y desvinculación con motivo. Exigir nueva invitación en la reincorporación y habilitar solo el perfil aceptado.
- [x] 3.12 Crear `taxpayer_type`, `tax_regime` y `taxpayer_type_regime` con las seis combinaciones de la sección 1.10, FK compuesta y validación de los nueve campos tributarios.
- [x] 3.13 Adaptar empresa, representante acreditado, matriz y punto de emisión. Incluir direcciones de 500 caracteres, cantón activo, contactos, códigos de tres dígitos, unicidad local y parámetros regionales.
- [x] 3.14 Incorporar `company.setup` al administrador inicial y habilitar consulta y guardado manual del borrador por empresa. Validar formatos y mantener `company.setup_completed_at` nulo.
- [x] 3.15 Finalizar en una transacción con responsable y fecha, copia inicial de dirección a la matriz `is_main` y control de permisos posteriores. Restringir los módulos solo en la empresa pendiente, con prioridad de `must_update`.
- [x] 3.16 Actualizar el inventario y las guías de personas, clientes, empresa y seguridad para la opción B.
- [ ] 3.17 Integrar la consulta externa en el backend con validación del documento, nombres sin separación automática y captura manual cuando falte información. Mantener la consulta externa separada de la autorización para desbloquear empresas.

Los secuenciales, la firma, el certificado y el ambiente de emisión se reservan para la fase de facturación electrónica.

## 4. Preparar las funciones de autenticación acordadas

- [x] 4.1 Incorporar `user_session.session_scope` y restricciones para `PERSONAL` sin empresa ni perfil y `COMPANY` con par vigente. Adaptar inicio, apertura y validación. Mantener una sesión por cuenta y rechazar operaciones empresariales desde el ámbito personal.
- [x] 4.2 Incorporar al lote de instalación nueva la consulta de contexto de sesión con ámbito, nombres, pendientes y permisos efectivos, reutilizando la validación de actividad una sola vez.
- [x] 4.3 Incorporar la consulta interna de credenciales para la misma cuenta de una sesión vigente y cubrir el cambio voluntario de contraseña y de contexto.
- [x] 4.4 Restringir las consultas de autenticación a `nicole_auth` entre los servicios y actualizar la lista permitida de `database/tests/security/roles.sql`. Verificar el retiro de permisos públicos y el `search_path`.
- [x] 4.5 Actualizar la guía de autenticación, los recuentos de funciones por servicio y el orden del bootstrap si cambia el lote de archivos.
- [x] 4.6 Renovar la credencial y auditar las transiciones conservando el vencimiento original. Exigir contraseña al volver al ERP y al cambiar de par, con excepción de la selección inicial.
- [x] 4.7 Preservar la autenticación personal al retirar el perfil en uso sin admitir operaciones con la credencial empresarial anterior ni recuperar sesiones caducadas o revocadas.

## 5. Especificar la integración para las aplicaciones

- [x] 5.1 Publicar en la documentación de PostgreSQL los contratos revisados de registro, verificación, inicio, selección automática o manual, cambio de contexto, consulta de sesión y cierre.
- [x] 5.2 Documentar los dos caminos de cambio de contraseña, la recuperación por correo y el tratamiento de respuestas negativas con efectos de auditoría.
- [ ] 5.3 Documentar las operaciones autorizadas de personas, clientes, accesos y jerarquía con parámetros de sesión y de destino diferenciados, tipos, valores nulos, permisos y errores.
- [ ] 5.4 Entregar ejemplos de solicitud y respuesta para éxito, selección pendiente, rechazo de contraseña, sesión inválida, falta de permiso, conflicto y operación sin cambios.
- [ ] 5.5 Documentar la experiencia personal y empresarial, configuración inicial, altas duplicadas, recuperación asistida e invitaciones sin contraseña temporal.
- [ ] 5.6 Especificar bloqueo y actualización manual de pestañas, aviso de cambios sin guardar y rechazo de escrituras fuera de contexto en el backend.
- [ ] 5.7 Describir la matriz de delegaciones, las notificaciones de perfiles, la revalidación y los estados de acceso local para las aplicaciones.
- [x] 5.8 Documentar el formulario, los catálogos filtrados, el borrador manual y las acciones permitidas con configuración pendiente, incluidas las restricciones en las tres capas.

## 6. Preparar pruebas de contrato

- [x] 6.1 Ampliar las pruebas de autenticación para verificar los nombres, el perfil sin permisos, las asignaciones inactivas y la exclusión de permisos de otros perfiles o empresas.
- [x] 6.2 Probar la apertura automática con una opción y el selector con varias, incluidos dos perfiles de una sola empresa. Comprobar que la mera selección pendiente conserva la sesión previa.
- [x] 6.3 Probar cambio correcto, contraseña errónea, quinto fallo, destino revocado y cierre concurrente de la sesión origen. Verificar el resultado desde una segunda conexión después de confirmar la transacción.
- [ ] 6.4 Probar con el backend y frontend las respuestas uniformes de correo, el consumo único de comprobantes, los rechazos sin pérdida de una sesión válida y el descarte de datos del contexto anterior.
- [ ] 6.5 Contrastar los resultados HTTP y los errores públicos con los [escenarios de aceptación](specs/integracion-postgresql/spec.md), incluidos los resultados sin filas y `NOOP`.
- [x] 6.6 Probar el caso sin perfiles, el perfil sin permisos, la sesión única entre contextos y la imposibilidad de operar en otra empresa o desde el espacio personal.
- [ ] 6.7 Probar confirmación personal, corrección auditada y configuración por empresa, incluida la interrupción del formulario y la independencia posterior de las direcciones.
- [ ] 6.8 Cubrir los seis casos de registro y recuperación, con respuestas públicas uniformes y sin sobrescritura de identidad ni duplicación del correo de acceso. Probar que verificar el correo conserva el bloqueo, que el administrador empresarial carece de acceso al listado global y al desbloqueo y que el superadministrador desbloquea solo la empresa elegida sin completar su configuración.
- [ ] 6.9 Probar invitados nuevos y existentes, rechazo, aceptación explícita, aislamiento de información y reversión del vínculo ante un fallo.
- [x] 6.10 Cubrir fichas independientes para el mismo documento, acceso multiempresa, FK cruzadas, unicidad durante bloqueo, reactivación y dos altas simultáneas. Ver `schema-integrity.sql`, `person-client.sql` y `corporate.sql`.
- [ ] 6.11 Probar caducidad exacta, invalidación del enlace anterior, duplicados, reenvío, cancelación por otro operador, nueva invitación tras cierre y aceptación concurrente con cancelación.
- [ ] 6.12 Probar delegación local, pérdida de autorización, revalidación por otro responsable, rechazo de autoasignación y notificación de perfiles sin cambiar el contexto.
- [ ] 6.13 Probar retiro del perfil activo, de otro y del último, bloqueo con retiros intermedios y reincorporación sin recuperar los demás perfiles.
- [ ] 6.14 Verificar transiciones de ida y vuelta, vencimiento sin prórroga, dos cuentas con sesiones independientes y rechazo de formularios abiertos antes del cambio.
- [x] 6.15 Probar borrador compartido e incompleto, finalización sin permiso o con fallo, representante distinto, dirección de 500 caracteres, ubicación, códigos, zonas y bloqueo exclusivo de la empresa pendiente.
- [x] 6.16 Verificar las seis combinaciones tributarias, pares incompatibles y campos condicionales nulos. Completar el alta sin configurar facturación electrónica.
- [x] 6.17 Verificar la recuperación independiente por correo sin alterar las fichas locales.

## 7. Verificación del DBA en una base desechable nueva

- [ ] 7.1 Instalar según la [guía de bootstrap](../../../database/README-bootstrap.md) y comparar el inventario final y las firmas con el lote aprobado. La referencia previa a las ampliaciones es de 24 tablas, 244 columnas, 63 índices, 18 triggers y 28 funciones de servicio.
- [ ] 7.2 Comprobar claves foráneas compuestas, unicidad del correo, del RUC, de la cuenta activa por persona y empresa, de la invitación pendiente por empresa y persona y de la sesión sin revocar por cuenta, además de los índices secundarios.
- [ ] 7.3 Ejecutar las nueve pruebas del propietario y la prueba de roles con el administrador de pruebas. Comprobar aislamiento entre grupos, ausencia de acceso directo a tablas y autorización efectiva por empresa y perfil.
- [ ] 7.4 Verificar que un rechazo confirmado conserva el intento y que una apertura revertida conserva la sesión previa. Registrar evidencia sin credenciales ni datos personales.
