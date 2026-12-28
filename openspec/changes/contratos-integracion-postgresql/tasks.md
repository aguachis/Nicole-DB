## 1. Revisar el contrato antes de implementar

- [ ] 1.1 Acordar el significado de `mustUpdate` y la pantalla para un perfil sin permisos. Mantener separado el cambio obligatorio de contraseña.
- [ ] 1.2 Definir la respuesta pública ante altas duplicadas, la entrega inicial de acceso y la acreditación de consentimiento al vincular cuentas existentes.
- [ ] 1.3 Revisar con backend y frontend las rutas, los formatos de datos, las cookies, la protección CSRF y los códigos del [diseño](design.md). Acordar cómo evitar escrituras desde una pestaña que muestra otra empresa.
- [ ] 1.4 Priorizar por separado las consultas de catálogos, clientes, usuarios, perfiles y permisos que aún no tienen función. Identificar cuáles requieren sesión.

## 2. Preparar las funciones de autenticación acordadas

- [ ] 2.1 Incorporar al lote de instalación nueva la consulta de contexto de sesión con nombres y permisos efectivos, reutilizando la validación de actividad una sola vez.
- [ ] 2.2 Incorporar la consulta interna de credenciales para la misma cuenta de una sesión vigente y cubrir el cambio voluntario de contraseña y de contexto.
- [ ] 2.3 Restringir la ejecución a `nicole_auth` entre los servicios y actualizar la lista permitida de `database/tests/security/roles.sql`. Verificar el retiro de permisos públicos y el `search_path`.
- [ ] 2.4 Actualizar la guía de autenticación, los recuentos de funciones por servicio y el orden del bootstrap si cambia el lote de archivos.

## 3. Especificar la integración para las aplicaciones

- [ ] 3.1 Publicar en la documentación de PostgreSQL los contratos revisados de registro, verificación, inicio, selección automática o manual, cambio de contexto, consulta de sesión y cierre.
- [ ] 3.2 Documentar los dos caminos de cambio de contraseña, la recuperación por correo y el tratamiento de respuestas negativas con efectos de auditoría.
- [ ] 3.3 Documentar las operaciones autorizadas de personas, clientes, accesos y jerarquía con parámetros de sesión y de destino diferenciados, tipos, valores nulos, permisos y errores.
- [ ] 3.4 Entregar ejemplos de solicitud y respuesta para éxito, selección pendiente, rechazo de contraseña, sesión inválida, falta de permiso, conflicto y operación sin cambios.

## 4. Preparar pruebas de contrato

- [ ] 4.1 Ampliar las pruebas de autenticación para verificar los nombres, el perfil sin permisos, las asignaciones inactivas y la exclusión de permisos de otros perfiles o empresas.
- [ ] 4.2 Probar la apertura automática con una opción y el selector con varias, incluidos dos perfiles de una sola empresa. Comprobar que la mera selección pendiente conserva la sesión previa.
- [ ] 4.3 Probar cambio correcto, contraseña errónea, quinto fallo, destino revocado y cierre concurrente de la sesión origen. Verificar el resultado desde una segunda conexión después de confirmar la transacción.
- [ ] 4.4 Probar con el backend y frontend las respuestas uniformes de correo, el consumo único de comprobantes, los rechazos sin pérdida de una sesión válida y el descarte de datos del contexto anterior.
- [ ] 4.5 Contrastar los resultados HTTP y los errores públicos con los [escenarios de aceptación](specs/integracion-postgresql/spec.md), incluidos los resultados sin filas y `NOOP`.

## 5. Verificación del DBA en una base desechable nueva

- [ ] 5.1 Instalar según la [guía de bootstrap](../../../database/README-bootstrap.md) y cotejar las 24 tablas, 238 columnas, 64 índices, 16 triggers y las firmas finales con el lote aprobado.
- [ ] 5.2 Comprobar claves foráneas compuestas, unicidad de cuenta, correo, RUC y sesión sin revocar, además de los índices secundarios.
- [ ] 5.3 Ejecutar las siete pruebas del propietario y la prueba de roles con el administrador de pruebas. Comprobar aislamiento entre grupos, ausencia de acceso directo a tablas y autorización efectiva por empresa y perfil.
- [ ] 5.4 Verificar que un rechazo confirmado conserva el intento y que una apertura revertida conserva la sesión previa. Registrar evidencia sin credenciales ni datos personales.
