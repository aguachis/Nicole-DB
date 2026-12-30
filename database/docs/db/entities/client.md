# Clientes por empresa

La tabla `client` representa la relación comercial entre una empresa y una [persona de su empresa](person.md). Cada empresa puede tener un solo registro de cliente por persona. Los nombres y documentos pertenecen a la ficha local. Otra empresa administra una ficha independiente.

Cada empresa administra su propia dirección de facturación, teléfono, correo, límite de crédito, plazo de pago y demás condiciones comerciales. La dirección, el teléfono y el correo son obligatorios. Los datos de contacto sugeridos por un servicio externo solo se guardan después de que el usuario los confirme.

La identificación de facturación debe pertenecer a la misma persona, según la FK compuesta `(company_id, person_id, default_billing_identification_id)`. Para seleccionarla, su tipo debe estar activo y permitido para facturación. La clave `(client_id, company_id)` permite que los futuros documentos comerciales referencien al cliente dentro de su empresa.

[DDL de client](../../../tables/20-create-table-client.sql) · [Contrato PostgreSQL](../../../postgresql/README.md) · [Contrato de facturación](../integrations/CONTRATO_FACTURA_FUTURA_CLIENTE.md)
