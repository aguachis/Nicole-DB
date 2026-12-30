# Contrato futuro de factura y cliente

La instalación de PostgreSQL todavía no incluye tablas de facturación. Cuando se implemente este módulo, la factura debe referenciar al [cliente](../entities/client.md) mediante la clave compuesta `client (client_id, company_id)`. Esto impide asignar un cliente de otra empresa.

Al emitir, se conservarán el tipo y número de identificación del comprador, su nombre legal, la dirección confirmada en `client.billing_address` y el correo del cliente. Los cambios posteriores en `person`, `person_identification` o `client` deben preservar los valores de la factura emitida.

Consulta la [especificación de facturación futura](../../../../openspec/specs/invoice-buyer-snapshot-contract/spec.md).
