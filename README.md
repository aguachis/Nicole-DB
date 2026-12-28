# Nicole DB

La instalación en **PostgreSQL 18 o posterior** crea las [24 tablas de Nicole](TABLAS_PROYECTO.md) en `public`. Después de crear las tablas, carga los [10 registros de catálogos](database/seeds/00-seed-base-catalogs.sql), los [22 permisos del ERP](database/seeds/01-seed-base-permissions.sql) y las [24 provincias y 223 cantones de Ecuador](database/seeds/02-seed-ecuador.sql). El catálogo es global y las asignaciones a perfiles se gestionan por empresa.

## Instalación

Sigue la [guía de instalación](database/README-bootstrap.md) para crear las tablas y sus [índices secundarios](database/tables/indexes/02-recommended-indexes.sql), cargar los datos iniciales e instalar las funciones en una base vacía. La [guía de índices](database/tables/indexes/README.md) explica qué consultas cubren y cómo medirlas.

Antes de conectar el backend, configura los [grupos de registro, autenticación y API](database/README-bootstrap.md#permisos-de-conexión-del-backend). La [guía de seguridad](database/security/README.md) describe los permisos de cada servicio y los cinco historiales de auditoría.

## Empresas y cuentas

Cada persona tiene una cuenta global. Debe confirmar su correo antes de entrar al ERP. Elige una empresa y un perfil autorizados y conserva una sola sesión en todos sus dispositivos. La [guía de autenticación](database/postgresql/authentication.md) explica el bloqueo tras cinco intentos fallidos, el inicio de sesión y la recuperación por correo.

Cada empresa se registra con un RUC único de 13 dígitos. La [guía de acceso y jerarquía](database/postgresql/corporate.md) explica cómo vincular una cuenta existente y formar grupos empresariales.

## Personas y clientes

Después de las semillas, instala las [funciones de PostgreSQL](database/README-bootstrap.md#funciones-de-postgresql). La [guía de registro](database/postgresql/README.md) explica cómo crear una empresa con su administrador, buscar o registrar una persona, añadir un documento y gestionar sus clientes por empresa.

## Alcance de la instalación en PostgreSQL

Los procedimientos, tipos, scripts de seguridad y triggers de SQL Server siguen fuera de esta instalación. Los contratos de integración, los diagramas de `database/docs/` y las especificaciones de `openspec/` describen el modelo anterior. Para PostgreSQL consulta los scripts de [tablas](database/tables/) y [funciones](database/postgresql/).
