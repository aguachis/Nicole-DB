# Alcance y entrega de Nicole DB

El repositorio define la instalación inicial de Nicole en PostgreSQL 18 o posterior. La [guía de instalación](../../README-bootstrap.md) describe el proceso en una base vacía. Inventario y facturación siguen pendientes de su propio diseño físico. El [contrato de factura futura](integrations/CONTRATO_FACTURA_FUTURA_CLIENTE.md) describe las referencias al comprador.

## Orden y responsabilidades

1. El administrador prepara una base dedicada y su propietario. El propietario crea las [tablas](../../../TABLAS_PROYECTO.md) y los [índices secundarios](../../tables/indexes/README.md).
2. El propietario carga las [semillas](../../seeds/) e instala en orden las [funciones y triggers](../../postgresql/).
3. El administrador crea los grupos de servicio del clúster. El propietario aplica los [permisos de la base](../../security/README.md).
4. El backend usa las [funciones autorizadas](BACKEND_DATABASE_CONTEXT.md) de cada servicio y obtiene el contexto empresarial de la sesión.

## Verificación de una entrega

Usa una base desechable independiente de `nicole_db`. Compara las tablas, columnas, índices, restricciones y funciones con el inventario. Comprueba la repetición de las semillas, la unicidad del correo y del RUC y el aislamiento de los documentos por empresa.

Ejecuta las [pruebas funcionales](../../postgresql/README.md#pruebas) y [de permisos](../../security/README.md#prueba-de-permisos). Deja la prueba de transacciones de sesión para el final porque confirma filas. La [comparación de planes](../../tables/indexes/README.md) requiere otra base con tablas y semillas antes de crear los índices secundarios.

Registra la versión de PostgreSQL, los scripts modificados, los resultados y cualquier control pendiente. El responsable del despliegue revisa el entorno de destino, sus respaldos y los permisos antes de aplicar cambios.
