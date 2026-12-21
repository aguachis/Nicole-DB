# Entidad: Client

`Client` representa la relación comercial entre una `Company` y una [persona global](person.md). Cada empresa puede tener un solo registro de cliente por persona. El nombre y las identificaciones pertenecen al maestro global, de modo que varias empresas pueden vincularse a la misma persona.

Cada empresa administra su propia dirección de facturación, teléfono, correo, límite de crédito, plazo de pago y demás condiciones comerciales. La dirección, el teléfono y el correo son obligatorios. Los datos de contacto sugeridos por un servicio externo solo se guardan después de que el usuario los confirme.

La identificación de facturación debe pertenecer a la misma persona, según la FK compuesta `(DefaultBillingIdentificationId, PersonId)`. Para seleccionarla, su tipo debe estar activo y permitido para facturación. La clave `(ClientId, CompanyId)` permite que los futuros documentos comerciales referencien al cliente dentro de su empresa.

[DDL de Client](../../../tables/20-create-table-client.sql) · [Contrato de clientes](../integrations/INTEGRACION_API_REGISTRY_CLIENTS.md) · [Contrato de facturación](../integrations/CONTRATO_FACTURA_FUTURA_CLIENTE.md)
