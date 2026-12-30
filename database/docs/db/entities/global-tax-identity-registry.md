# Personas e identificaciones por empresa en PostgreSQL

La clave de búsqueda en `person_identification` es `(company_id, identification_type_id, normalized_identification)`. Cada documento identifica una sola ficha en esa empresa. Una persona puede tener varios documentos y como máximo uno principal. La misma cédula o RUC puede constar en otra empresa con un `person_id` diferente. El RUC del emisor en `company` sigue siendo único en Nicole.

La normalización elimina espacios, guiones y puntos y convierte el valor a mayúsculas. El valor visible y el normalizado admiten hasta 20 caracteres. Cada [tipo de identificación](identification-type.md) establece su longitud y formato.

## Resolución y captura

1. Validar el contexto de empresa y perfil de la sesión. `resolve_person` requiere `client.create`. Incluso las coincidencias de prefijo entre cédula y RUC se resuelven dentro de la empresa.
2. Solo ante ausencia local de una cédula o RUC, el backend consulta la fuente externa. Si devuelve datos válidos del documento solicitado se usan para el alta local. Sin resultado se admite captura manual. Los contactos sugeridos requieren confirmación de la empresa.
3. `create_client` permite enviar la ficha y su documento local o los datos para resolverlos y crear el cliente en una transacción. Una coincidencia local conserva los nombres existentes. Las copias en otras empresas y el perfil de acceso son independientes.

[DDL de identificaciones](../../../tables/13-create-table-global-client-registry.sql) · [Contrato de clientes](../../../postgresql/README.md)
