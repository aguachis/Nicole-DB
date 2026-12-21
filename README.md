# Nicole DB

Repositorio de diseño y definición de la base de datos del ERP Nicole para Microsoft SQL Server (`dbo`). Su finalidad es entregar al responsable de base de datos scripts revisables de creación y la documentación que los acompaña.

## Alcance

El repositorio contiene, entre otros, los siguientes artefactos:

- tablas, claves primarias y foráneas, restricciones y valores por defecto;
- índices y reglas de unicidad;
- tipos definidos por el usuario y procedimientos almacenados;
- semillas y permisos iniciales;
- manifiestos SQLCMD y documentación del modelo, relaciones e integraciones.

No contiene una instancia de SQL Server ni administra su despliegue. Por tanto, los scripts no se ejecutan, validan ni certifican desde este repositorio. La ejecución, revisión de resultados, respaldo, control de acceso y evidencias son responsabilidad de la persona encargada de la base de datos.

La guía completa de alcance, responsabilidades y criterio de entrega está en [database/docs/db/01-project-scope-and-delivery.md](database/docs/db/01-project-scope-and-delivery.md).

## Estructura

- `database/tables/`: definición canónica de tablas, en orden de creación; incluye claves, restricciones y valores por defecto.
- `database/tables/indexes/`: índices adicionales que se crean después de las tablas de las que dependen.
- `database/procedures/`: todos los procedimientos almacenados, agrupados por dominio funcional.
- `database/types/`: tipos definidos por el usuario requeridos por procedimientos.
- `database/seeds/`: catálogos y datos iniciales. Las semillas de referencia se ejecutan opcionalmente después del bootstrap.
- `database/`: manifiestos SQLCMD, procedimientos, semillas y seguridad asociados a entregas específicas.
- `database/docs/`: documentación técnica, diagramas y contratos de integración.
- `openspec/`: especificaciones y registro de cambios funcionales.

Las reglas funcionales del modelo están en [database/docs/db/entities/](database/docs/db/entities/). La definición de tablas, columnas y restricciones está en [database/tables/](database/tables/).

El [diagrama entidad-relación](database/docs/db/ER_DIAGRAM.md) muestra gráficamente las tablas y claves foráneas documentadas.

## Entrega para ejecución

La instalación inicial vigente para una base vacía usa [database/00-create-empty-database.sql](database/00-create-empty-database.sql). El DBA debe configurar un nombre de base inexistente y ejecutarlo desde la raíz del repositorio en SQLCMD Mode. No inserta filas; las semillas son opcionales y se ejecutan en el orden indicado en la [guía de bootstrap](database/README-bootstrap.md). El alcance es una instalación nueva, sin migración ni actualización in-place.

Antes de ejecutar, el DBA debe confirmar el entorno destino, permisos, respaldo y compatibilidad de SQL Server. Después de ejecutar, debe registrar sus propias evidencias de creación de objetos, restricciones, índices, procedimientos, semillas y permisos. Este repositorio entrega los scripts; no sustituye esas actividades operativas.
