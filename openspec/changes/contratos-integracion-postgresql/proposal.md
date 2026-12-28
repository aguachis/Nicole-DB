# Fase 6 · Contratos de integración de Nicole

## Why

El [bootstrap de PostgreSQL 18](../../../database/README-bootstrap.md) ya contempla cuentas globales, varias empresas y una sesión por usuario. Los contratos anteriores de [inicio de sesión](../../../database/docs/db/integrations/INTEGRACION_API_AUTH_LOGIN.md) y [contexto](../../../database/docs/db/integrations/INTEGRACION_API_AUTH_ME.md) dependen de SQL Server y omiten la selección de empresa, por lo que el backend y el frontend necesitan una referencia común para la instalación nueva.

## What Changes

- Inventariar las 28 funciones que pueden ejecutar los tres servicios y documentar sus parámetros, resultados, permisos y errores. Diferenciar lo disponible en los scripts de lo que queda por construir.
- Recoger tres decisiones confirmadas. Con una sola combinación de empresa y perfil el usuario entra automáticamente. Con varias elige una. El cambio posterior requiere contraseña y conserva la sesión si falla la selección. `GET /api/auth/me` devuelve el contexto, los nombres y los códigos de permisos efectivos del perfil activo.
- Proponer el contrato HTTP de acceso, sesión y recuperación, incluidos los casos sin filas, los resultados booleanos y los rechazos que se deben confirmar para conservar la auditoría.
- Identificar las consultas que faltan para el contexto y la comprobación de contraseña desde una sesión. Separar las demás necesidades de catálogos, consultas y administración para su revisión funcional.

Esta propuesta documenta la revisión. Quedan fuera la implementación, las migraciones, los cambios en bases instaladas, la edición de contratos históricos y el desarrollo de las aplicaciones. Las rutas nuevas, los formatos y los nombres de funciones propuestos quedan sujetos a revisión.

## Capabilities

### New Capabilities

- `integracion-postgresql` cubre el intercambio de datos entre el frontend, el backend y las funciones de PostgreSQL, con aislamiento por empresa y perfil activo.

### Modified Capabilities

## Impact

- **PostgreSQL.** Se mantienen las 24 tablas, 238 columnas, 64 índices y 16 triggers del diseño actual. La implementación propuesta ampliaría las [funciones de autenticación](../../../database/postgresql/11-sessions.sql) y su [lista de ejecución](../../../database/security/01-service-grants.sql), sin otorgar acceso a tablas.
- **Backend.** Separará las conexiones por servicio, comprobará la contraseña y obtendrá el contexto de la sesión validada. Cada operación protegida comprobará el permiso del perfil elegido según [autorización](../../../database/postgresql/01-authorization.sql).
- **Frontend.** Usará estados y códigos estables para dirigir al usuario al paso correcto. Al cambiar de contexto descartará los datos de la empresa anterior.
- **Validación futura.** En una base desechable vacía, el DBA seguirá la [guía de instalación](../../../database/README-bootstrap.md) en orden de tablas, índices, semillas, funciones, roles y permisos. Comprobará las firmas, el aislamiento, la sesión única y la auditoría con las [pruebas de autenticación](../../../database/tests/authentication.sql), [acceso corporativo](../../../database/tests/corporate.sql) y [roles](../../../database/tests/security/roles.sql).

El [diseño](design.md) detalla los contratos, la [especificación](specs/integracion-postgresql/spec.md) fija los escenarios verificables y las [tareas](tasks.md) separan los pasos pendientes.
