## Continuidad

**68 de 68 tareas verificadas en PostgreSQL 18.7.** El bloque 8 incorpora las [consultas y el mantenimiento de empresas](../../../database/postgresql/management.md). El [diseño](design.md#inventario-sql) detalla las funciones y la [especificación](specs/integracion-postgresql/spec.md) recoge las reglas acordadas.

- La empresa empieza bloqueada, con un solo perfil `ADMIN` y una sola asignación al representante legal que la registra. La aprobación de `SUPERADMIN` y la verificación del correo son independientes.
- La delegación explícita permite asignar el mismo `ADMIN` a otro miembro activo. Ambos administradores pueden bloquear, desbloquear y desvincular a otros miembros de la empresa. La incorporación o reincorporación requiere el enlace de invitación enviado al correo.
- El [archivo 14](../../../database/postgresql/14-invitations.sql) contiene las operaciones de delegación e invitaciones. Las [pruebas de invitaciones](../../../database/tests/invitations.sql) comprueban la asignación compartida, el consentimiento, la revalidación y la reversión de la concesión ante un fallo.
- La instalación y las pruebas se limitan a una base nueva desechable de PostgreSQL 18. Conservar intacta `nicole_db`.

### Evidencia del bloque 8

La instalación en una base nueva de PostgreSQL 18.7 coincidió con las 39 tablas del [inventario](../../../TABLAS_PROYECTO.md) y las 64 firmas declaradas en `public`. Se verificaron 365 columnas, 92 índices (72 únicos y 20 secundarios), 29 triggers de aplicación, 32 claves foráneas compuestas y ninguna restricción pendiente de validar. Los grupos pueden ejecutar 63 funciones en total.

Pasaron las once pruebas del propietario, [roles](../../../database/tests/security/roles.sql) y [transacciones de sesión](../../../database/tests/security/session-transactions.sql). La [prueba del bloque 8](../../../database/tests/management.sql) cubre los siete catálogos, paginación y búsqueda, aislamiento de empresa y perfil, protección de `ADMIN`, permisos auditados y cambio de representante sin conceder accesos. Se repitieron los cinco casos concurrentes del bloque 6.3 y se comprobaron dos casos adicionales.

| Operaciones simultáneas | Resultado observado |
| --- | --- |
| Dos concesiones del mismo permiso al mismo perfil | `ASSIGN` y `NOOP` con un solo evento. |
| Actualización del nombre comercial y la dirección en transacciones distintas | Dos resultados `UPDATE`. Se conservaron ambos valores y dos eventos de auditoría. |

### Evidencia del bloque 6.3

Se repitió la instalación en un clúster temporal de PostgreSQL 18.7 con base vacía. El catálogo coincidió con las 38 tablas del inventario y las 50 firmas de `public`. Se comprobaron 358 columnas, 90 índices (71 únicos y 19 secundarios), 27 triggers de aplicación y 32 claves foráneas compuestas. Los tres grupos tienen acceso a 49 funciones. La función interna de auditoría de intentos desconocidos queda fuera de sus permisos.

Pasaron las diez pruebas del propietario, [roles](../../../database/tests/security/roles.sql) y [transacciones de sesión](../../../database/tests/security/session-transactions.sql). Las pruebas incluyen correcciones locales, borrador, aislamiento entre empresas, permisos de ambos administradores, vigencia de la invitación y rechazo de la credencial del contexto anterior.

En conexiones independientes se comprobó la espera por bloqueo antes de confirmar la primera transacción.

| Operaciones simultáneas | Resultado observado |
| --- | --- |
| Cierre y cambio de sesión | El cambio recibió `SESSION_INVALID` y no quedó una sesión de destino. |
| Dos aprobaciones | La primera devolvió `APPROVED` y la segunda `NOOP`. |
| Dos finalizaciones de configuración | La primera devolvió `COMPLETED` y la segunda `N3001`. |
| Cancelación seguida de aceptación del mismo enlace | `CANCELLED` y luego `N4003`, sin crear la cuenta invitada. |
| Aceptación seguida de cancelación | `ACCEPTED` y luego `N4003`, con una sola asignación activa del perfil ofrecido. |

## 1. Contratos de PostgreSQL

- [x] 1.1 Separar `must_update`, cambio de contraseña y configuración empresarial. Definir el contexto de las cuentas sin perfiles y el de perfiles sin permisos.
- [x] 1.2 Acordar unicidad del correo y RUC, alta de empresas adicionales, recuperación de cuenta y consentimiento para incorporaciones.
- [x] 1.3 Identificar firmas, retornos, cero filas, `NOOP`, códigos `SQLSTATE`, contexto de sesión y separación de los roles `nicole_registration`, `nicole_auth` y `nicole_api`.
- [x] 1.4 Priorizar por separado las consultas de catálogos, clientes, usuarios, perfiles y permisos. Identificar cuáles requieren sesión.

## 2. Reglas acordadas

- [x] 2.1 Exigir el enlace enviado al correo del invitado. Definir siete días de vigencia, reenvío, cambio de perfil, duplicados, estados terminales, cancelación e historial.
- [x] 2.2 Conservar correo único y una cuenta activa por persona y empresa. Impedir vínculos locales contradictorios.
- [x] 2.3 Crear solo `ADMIN` al registrar, asignarlo únicamente al representante legal y permitir después asignar ese mismo perfil a otros usuarios con iguales permisos. Mantener delegación y revalidación.
- [x] 2.4 Permitir a `ADMIN` bloquear, desbloquear y desvincular a otros usuarios de su empresa. Distinguir esas acciones del retiro individual de perfiles.
- [x] 2.5 Conservar cuentas multiempresa, los dos ámbitos de sesión, la rotación de credencial y el vencimiento original.
- [x] 2.6 Acordar catálogos, restricciones, borrador compartido y finalización con `company.setup`.
- [x] 2.7 Limitar la resolución de cédula o RUC en BD a la empresa activa. Distinguir ausencia local, conflicto y denegación de permiso.
- [x] 2.8 Mantener cuenta global, fichas locales por empresa mediante `user_company` y correcciones auditadas.
- [x] 2.9 Definir la aprobación independiente de `SUPERADMIN` por empresa. Registrar el responsable, la fecha y el usuario SQL en `company_approval`.

## 3. Esquema, permisos y operaciones

- [x] 3.1 Aplicar el aislamiento a `person`, `person_identification`, representantes y clientes. Desacoplar `app_user`, enlazar `user_company.person_id` y garantizar una sola cuenta activa por ficha incluso con bloqueo, concurrencia o reactivación. Mantener el correo único.
- [x] 3.2 Definir el alta y la confirmación de `must_update` según el origen de la cuenta, incluida la confirmación sin cambios. Mantener aparte la contraseña y el teléfono opcional de cuenta.
- [x] 3.3 Incorporar `person.update`, la corrección autorizada en la empresa activa y `person_audit` por empresa. Preservar las demás fichas, la cuenta y el historial documental.
- [x] 3.4 Registrar bloqueadas las empresas nuevas y adicionales. Reservar el listado y la aprobación independiente de la empresa seleccionada a `SUPERADMIN`. Excluir empresas sin aprobar del acceso empresarial y la configuración.
- [x] 3.5 Incorporar `company_invitation`, consultas, notificaciones, aceptación y rechazo por huella del enlace, historial y consentimiento. Retirar las funciones públicas de alta directa de terceros.
- [x] 3.6 Revisar claves foráneas, integridad por empresa, índices justificados, auditoría y atomicidad al conceder el acceso y asignar el perfil.
- [x] 3.7 Incorporar vigencia de siete días, unicidad de la invitación pendiente por empresa y persona, reenvío, cambio de perfil, cancelación, vencimiento e historial.
- [x] 3.8 Ajustar [set_profile_delegation](../../../database/postgresql/14-invitations.sql) para que `company.setup` deje de impedir la delegación de `ADMIN` hacia `ADMIN` tras finalizar la configuración. Comparar permisos aplicables a la misma etapa. Mantener la delegación explícita y prohibir la autoasignación y la ampliación de facultades propias.
- [x] 3.9 Comprobar la matriz al invitar, modificar, reenviar y asignar. Revalidar al último responsable al aceptar y conservar al creador original.
- [x] 3.10 Incorporar asignación individual con `profile.assign`, notificación interna, auditoría y retiro con `profile.revoke` sin desactivar el vínculo al perder el último perfil.
- [x] 3.11 Añadir `company.access.assign` y `company.access.revoke` a la lista de [permisos iniciales](../../../database/postgresql/04-registration.sql). Mantener `profile.revoke` y excluir los permisos de jerarquía y plataforma. Conservar el motivo de bloqueo o desvinculación y la reincorporación por invitación.
- [x] 3.12 Crear `taxpayer_type`, `tax_regime` y `taxpayer_type_regime` con seis combinaciones, FK compuesta y validación de los nueve campos tributarios.
- [x] 3.13 Relacionar la empresa con su representante local, matriz y punto de emisión. Incluir direcciones de 500 caracteres, cantón activo, contactos, códigos de tres dígitos, unicidad local y parámetros regionales.
- [x] 3.14 Incorporar `company.setup` al administrador inicial y habilitar consulta y guardado manual del borrador por empresa. Validar formatos y mantener `company.setup_completed_at` nulo.
- [x] 3.15 Finalizar en una transacción con responsable y fecha, copia inicial de dirección a la matriz `is_main` y control de permisos posteriores. Restringir los módulos solo en la empresa pendiente, con prioridad de `must_update`.
- [x] 3.16 Actualizar las guías de personas, clientes, empresa y seguridad para la identidad local por empresa.

## 4. Autenticación y sesiones

- [x] 4.1 Incorporar `user_session.session_scope` y restricciones para `PERSONAL` sin empresa ni perfil y `COMPANY` con par vigente. Adaptar inicio, apertura y validación. Mantener una sesión por cuenta y rechazar operaciones empresariales desde el ámbito personal.
- [x] 4.2 Incorporar al lote de instalación nueva la consulta de contexto de sesión con ámbito, nombres, pendientes y permisos efectivos, reutilizando la validación de actividad una sola vez.
- [x] 4.3 Incorporar la consulta interna de credenciales para la misma cuenta de una sesión vigente y cubrir el cambio voluntario de contraseña y de contexto.
- [x] 4.4 Restringir las funciones de autenticación a `nicole_auth` entre los roles de PostgreSQL y mantener su lista en `database/tests/security/roles.sql`. Verificar la revocación de permisos públicos y el `search_path`.
- [x] 4.5 Incorporar al orden de instalación y a la guía las funciones de autenticación del bloque 6.1.
- [x] 4.6 Renovar la credencial y auditar las transiciones conservando el vencimiento original. Exigir contraseña al volver al ERP y al cambiar de par, con excepción de la selección inicial.
- [x] 4.7 Preservar la autenticación personal al retirar el perfil en uso sin admitir operaciones con la credencial empresarial anterior ni recuperar sesiones caducadas o revocadas.

## 5. Documentación de BD

- [x] 5.1 Documentar las funciones SQL de registro, verificación, inicio, apertura, cambio de contexto, consulta de sesión y cierre.
- [x] 5.2 Documentar el cambio y la recuperación de contraseña y el tratamiento transaccional de resultados negativos con auditoría.
- [x] 5.3 Actualizar las guías de [registro](../../../database/postgresql/README.md), [autenticación](../../../database/postgresql/authentication.md) y [accesos](../../../database/postgresql/corporate.md) para retirar ejemplos de altas directas obsoletas e incluir los parámetros, permisos, resultados y motivos obligatorios vigentes.
- [x] 5.4 Ajustar el [bootstrap](../../../database/README-bootstrap.md), inventario, índices y roles al lote de 39 scripts de tablas y 18 de funciones. Contabilizar los 25 permisos ERP y las 63 funciones autorizadas, distribuidas en 3 de registro, 21 de autenticación y 39 de plataforma y ERP.
- [x] 5.7 Documentar en las guías SQL la delegación del perfil compartido, el uso obligatorio de la huella del enlace, la revalidación y los efectos de bloqueo, retiro, desvinculación y retorno.
- [x] 5.8 Documentar catálogos filtrados, borrador y operaciones permitidas durante la configuración.

## 6. Pruebas de contrato SQL

- [x] 6.1 Ampliar las pruebas de autenticación para verificar los nombres, el perfil sin permisos, las asignaciones inactivas y la exclusión de permisos de otros perfiles o empresas.
- [x] 6.2 Probar el par único y las opciones múltiples, incluidos dos perfiles de una misma empresa. Comprobar que una selección pendiente conserva la sesión previa.
- [x] 6.3 Probar cambio correcto, contraseña errónea, quinto fallo, destino revocado y cierre concurrente de la sesión origen. Verificar el resultado desde una segunda conexión después de confirmar la transacción.
- [x] 6.4 Probar que una empresa nueva y una adicional nacen con un solo perfil `ADMIN`, una sola asignación al representante y sin aprobación. Verificar que una segunda asignación comparte `profile_id` y permisos, conserva al representante y no otorga roles globales.
- [x] 6.5 Ajustar las expectativas de 21 a 23 asignaciones iniciales con la semilla completa en `audit.sql`, `person-client.sql` y `security/roles.sql`. Revisar las inserciones de permisos en `access-integrity.sql`, `schema-integrity.sql` y `corporate.sql` para evitar duplicados y mantener las pruebas negativas.
- [x] 6.6 Probar el caso sin perfiles, el perfil sin permisos, la sesión única entre contextos y la imposibilidad de operar en otra empresa o desde el espacio personal.
- [x] 6.7 Probar confirmación personal, corrección auditada y configuración por empresa, incluidas la persistencia del borrador y la independencia posterior de las direcciones.
- [x] 6.8 Probar duplicados de correo y RUC sin altas parciales, verificación de correo sin desbloqueo, denegación a `ADMIN` y aprobación independiente de una sola empresa sin finalizar su configuración.
- [x] 6.9 Probar aceptación y rechazo con la huella del enlace. Cubrir cuentas nuevas y existentes, sesión ajena, huella ausente o sustituida, consulta sin consentimiento y reversión completa ante fallo.
- [x] 6.10 Cubrir fichas independientes para el mismo documento, acceso multiempresa, FK cruzadas, unicidad durante bloqueo, reactivación y dos altas simultáneas. Ver `schema-integrity.sql`, `person-client.sql` y `corporate.sql`.
- [x] 6.11 Corregir la preparación del vencimiento en `invitations.sql` respetando `created_at <= sent_at < expires_at`. Probar el límite exacto, duplicados, reenvío, cancelación por otro operador, nueva invitación tras cierre y aceptación simultánea con cancelación.
- [x] 6.12 Probar la delegación al mismo perfil `ADMIN` para otro usuario, asignación directa a un miembro activo y oferta mediante enlace a uno nuevo. Cubrir autoasignación, pérdida de autorización, revalidación por otro responsable y notificación sin cambio de sesión.
- [x] 6.13 Verificar que ambos administradores pueden bloquear, desbloquear y desvincular a otros miembros únicamente en su empresa. Probar los motivos, el retiro durante el bloqueo, el último perfil y la reincorporación sin recuperar los demás perfiles.
- [x] 6.14 Verificar transiciones de ida y vuelta, vencimiento sin prórroga, cuentas independientes y rechazo de la credencial del contexto anterior.
- [x] 6.15 Probar borrador compartido e incompleto, finalización sin permiso o con fallo, representante distinto, dirección de 500 caracteres, ubicación, códigos, zonas y bloqueo exclusivo de la empresa pendiente.
- [x] 6.16 Verificar las seis combinaciones tributarias, pares incompatibles y campos condicionales nulos. Completar el alta sin configurar facturación electrónica.
- [x] 6.17 Verificar la recuperación independiente por correo sin alterar las fichas locales.

## 7. Verificación del DBA en una base desechable nueva

- [x] 7.1 Instalar tablas e índices, semillas, funciones, roles y permisos según la guía corregida. Comparar el catálogo real con el inventario y las firmas del lote completo.
- [x] 7.2 Comprobar claves foráneas compuestas, unicidad del correo, del RUC, de la cuenta activa por persona y empresa, de la invitación pendiente por empresa y persona y de la sesión sin revocar por cuenta, además de los índices secundarios.
- [x] 7.3 Ejecutar las once pruebas del propietario, incluidas `invitations.sql` y `management.sql`, y la [prueba de roles](../../../database/tests/security/roles.sql). Comprobar aislamiento de grupos, ausencia de acceso directo a tablas y autorización efectiva por empresa y perfil.
- [x] 7.4 Repetir la [prueba de transacciones](../../../database/tests/security/session-transactions.sql) y los casos concurrentes de aprobación, configuración e invitaciones. Registrar evidencia sin credenciales ni datos personales.

## 8. Consultas y mantenimiento de PostgreSQL

- [x] 8.1 Implementar las consultas P1 de catálogos según su requisito de sesión y los filtros de [priorización](design.md#priorización-de-operaciones-y-catálogos-14).
- [x] 8.2 Incorporar la consulta paginada y el detalle de clientes de la empresa activa con `client.read`.
- [x] 8.3 Incorporar las consultas P2 de miembros, perfiles y permisos con aislamiento por empresa.
- [x] 8.4 Incorporar la creación y edición de perfiles y la asignación y retiro auditados de permisos.
- [x] 8.5 Incorporar el detalle y la edición autorizada de la empresa después de completar su configuración.
