# Convenciones de PostgreSQL

## Objetos y relaciones

- Usa nombres descriptivos en inglés y `snake_case`. Las tablas y funciones de aplicación están en `public`. Las vistas y auxiliares internos se agrupan en `nicole_private`.
- Mantén un script por tabla y respeta el [orden de creación](../../README-bootstrap.md#orden-de-creación). En relaciones circulares, completa la referencia cuando existan ambas tablas.
- Conserva una clave primaria estable y declara la unicidad de las claves naturales en su ámbito. Usa claves foráneas compuestas cuando la relación deba pertenecer a la misma empresa o persona.
- Comprueba los índices de las claves primarias y únicas. Justifica los [índices adicionales](../../tables/indexes/README.md) mediante filtros, búsquedas y planes de consulta reales.

## Tipos, estado y auditoría

- Usa `uuid` con `uuidv7()` para claves UUID y `bigint GENERATED ALWAYS AS IDENTITY` para identificadores numéricos autogenerados.
- Usa `boolean` para indicadores, `numeric` con precisión y escala para importes, `bytea` para huellas binarias y `timestamptz` para instantes. Define límites de texto según el dato.
- Conserva los ceros iniciales en códigos de ubicación y emisión. Aplica la [política de identificación](entities/identification-type.md) para documentos.
- Los estados de vigencia referencian `entity_status`. Distingue el estado de los bloqueos, la verificación de correo y las transiciones de un proceso.
- Para altas y cambios usa `created_at`, `created_by`, `updated_at` y `updated_by` cuando corresponda. Escribe los [historiales](../../security/README.md) en la misma transacción.

## Funciones y permisos

Documenta firma, resultados, permisos, errores `SQLSTATE` y comportamiento transaccional. Califica las referencias a objetos y fija el `search_path` de las funciones `SECURITY DEFINER`. Revisa la revocación de ejecución pública y la [lista de permisos](../../security/01-service-grants.sql).

Comprueba el perfil y la empresa de la sesión en cada operación empresarial. Prueba la acción autorizada y la denegación al retirar el permiso o cambiar de empresa. Mantén sincronizadas las guías, el diagrama, el inventario y las pruebas.
