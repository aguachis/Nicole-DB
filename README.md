# Nicole DB

La instalación en **PostgreSQL 18 o posterior** crea las [39 tablas de Nicole](TABLAS_PROYECTO.md) en `public`. Después de crear las tablas, carga los [22 registros de catálogos](database/seeds/00-seed-base-catalogs.sql), los [25 permisos del ERP](database/seeds/01-seed-base-permissions.sql) y las [24 provincias y 223 cantones de Ecuador](database/seeds/02-seed-ecuador.sql). La semilla de permisos también incluye el rol `SUPERADMIN` y sus dos permisos de plataforma.

## Instalación

Sigue la [guía de instalación](database/README-bootstrap.md) para crear las tablas y sus [índices secundarios](database/tables/indexes/02-recommended-indexes.sql), cargar los datos iniciales e instalar las funciones en una base vacía. La [guía de índices](database/tables/indexes/README.md) explica qué consultas cubren y cómo medirlas.

Configura los [grupos de PostgreSQL](database/README-bootstrap.md#permisos-de-conexión-del-backend) para registro, autenticación y operaciones de empresa y plataforma. La [guía de seguridad](database/security/README.md) describe los permisos de cada grupo y los diez historiales de auditoría.

## Empresas y cuentas

La cuenta es global y se identifica por correo. Cada empresa mantiene su propia ficha de persona mediante `user_company`. El titular confirma su correo y conserva una única sesión entre dispositivos. Sin perfiles entra al espacio personal. Para operar en el ERP necesita una empresa y un perfil autorizados. La [guía de autenticación](database/postgresql/authentication.md) explica el inicio, los cambios de contexto, los bloqueos y la recuperación por correo.

Cada empresa se registra con un RUC único de 13 dígitos y requiere el [desbloqueo manual](database/postgresql/platform.md) antes de la [configuración inicial](database/postgresql/company-setup.md). La [guía de acceso y jerarquía](database/postgresql/corporate.md) explica cómo vincular una cuenta existente y formar grupos empresariales.

## Personas y clientes

Cada empresa administra sus personas e identificaciones. Un documento puede repetirse en empresas distintas. Una misma ficha puede desempeñar varios roles dentro de su empresa. El correo de acceso y el RUC de la empresa operadora conservan su unicidad en Nicole.

Después de las semillas, instala las [funciones de PostgreSQL](database/README-bootstrap.md#funciones-de-postgresql). La [guía de registro](database/postgresql/README.md) explica cómo crear una empresa con su administrador, buscar o registrar una persona, añadir un documento y gestionar sus clientes por empresa.

La [guía de consultas y mantenimiento](database/postgresql/management.md) cubre catálogos, búsqueda de clientes, miembros, perfiles, permisos y edición de la empresa después de configurarla.

## Referencias para desarrollo

Consulta el [contexto del backend](database/docs/db/BACKEND_DATABASE_CONTEXT.md), el [diagrama de relaciones](database/docs/db/database-diagram.md) y las [convenciones de PostgreSQL](database/docs/db/02-conventions.md). La [especificación de integración](openspec/specs/integracion-postgresql/spec.md) describe los escenarios de acceso y el [inventario de funciones](openspec/changes/contratos-integracion-postgresql/design.md#inventario-sql) detalla los parámetros, resultados y permisos. La [guía de entrega](database/docs/db/01-project-scope-and-delivery.md) resume las verificaciones en una base desechable.
