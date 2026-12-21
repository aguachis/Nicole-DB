# Maestro global de personas e identificaciones

`Person` y `PersonIdentification` son maestros globales. Varias empresas pueden crear su propio `Client` para la misma persona. Cada combinación de tipo de identificación y valor normalizado corresponde a una única persona. Una persona puede tener varias identificaciones y como máximo una primaria.

El valor visible y el normalizado admiten hasta 20 caracteres. La normalización elimina espacios, guiones y puntos y convierte el valor a mayúsculas. Cada [tipo de identificación](identification-type.md) establece su propia longitud y formato.

## Resolución y captura manual

1. El backend busca por código de tipo y valor exacto mediante `P_Person_ResolveIdentification`. Si hay coincidencia, obtiene la identidad mínima para el alta del cliente, incluidos su tipo de persona, su nombre legal y la elegibilidad para facturación.
2. Si la búsqueda no encuentra una identidad, el backend puede consultar un servicio externo y mostrar una sugerencia editable. Los resultados de la consulta y sus datos técnicos o tributarios son transitorios.
3. El usuario confirma o completa los datos. `P_Client_Create` reutiliza la persona existente sin modificarla o crea la persona, su identificación y el cliente en una sola transacción. Las altas y cambios del maestro desde la aplicación pasan por los procedimientos autorizados. Corregir una identidad global es un flujo independiente.

El nombre legal, el nombre comercial y el teléfono global pertenecen a [Person](person.md). La dirección de facturación, el correo, el teléfono comercial y las condiciones comerciales pertenecen al [Client](client.md) de cada empresa.

[DDL de PersonIdentification](../../../tables/13-create-table-global-client-registry.sql) · [Contrato de clientes](../integrations/INTEGRACION_API_REGISTRY_CLIENTS.md)
