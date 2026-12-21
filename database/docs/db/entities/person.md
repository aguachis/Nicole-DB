# Entidad: Person

`Person` es el maestro global compartido por usuarios, representantes de empresa y clientes. Cada persona tiene un [tipo obligatorio](person-type.md) y un nombre legal no vacío. Los nombres personales, el nombre comercial y el teléfono global son opcionales. Si se registra el teléfono global, debe contener un valor.

Las identificaciones están en `PersonIdentification`. Una persona puede tener varias identificaciones y ser cliente de varias empresas. La dirección de facturación, el correo, el teléfono comercial y las condiciones de cada empresa se mantienen en [Client](client.md).

[DDL de Person](../../../tables/03-create-table-person.sql) · [Maestro global de personas e identificaciones](global-tax-identity-registry.md)
