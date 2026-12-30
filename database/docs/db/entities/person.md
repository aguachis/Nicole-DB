# Personas por empresa

Cada fila de `person` pertenece a una empresa mediante `company_id`. Esa ficha se puede utilizar en `client`, `user_company` y como representante local. Cada persona tiene un [tipo obligatorio](person-type.md) y un nombre legal no vacío. El nombre comercial es opcional. Para registrar una persona natural nueva como usuario o representante se requieren nombre y apellido. El teléfono opcional de la cuenta se almacena en `app_user`.

Las identificaciones están en `person_identification`. Una persona puede tener varias identificaciones y ser cliente una vez en su empresa. En otra empresa, incluso con el mismo documento, tendrá otra ficha. La dirección de facturación, el correo, el teléfono comercial y las condiciones de cada empresa se mantienen en [client](client.md).

[DDL de person](../../../tables/03-create-table-person.sql) · [Personas e identificaciones por empresa](global-tax-identity-registry.md)
