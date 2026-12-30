# Entidad: Person

Cada `person` pertenece a una empresa mediante `company_id`. Esa ficha se puede utilizar en `client`, `user_company` y como representante local. Cada persona tiene un [tipo obligatorio](person-type.md) y un nombre legal no vacío. El nombre comercial es opcional. Para registrar una persona natural nueva como usuario o representante se requieren nombre y apellido. Puede registrarse sin teléfono.

Las identificaciones están en `PersonIdentification`. Una persona puede tener varias identificaciones y ser cliente una vez en su empresa. En otra empresa, incluso con el mismo documento, tendrá otra ficha. La dirección de facturación, el correo, el teléfono comercial y las condiciones de cada empresa se mantienen en [Client](client.md).

[DDL de Person](../../../tables/03-create-table-person.sql) · [Personas e identificaciones por empresa](global-tax-identity-registry.md)
