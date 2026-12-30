# invoice-buyer-snapshot-contract Specification

## Purpose

Definir los requisitos de identidad del comprador para la futura facturación de Nicole. La instalación actual no crea tablas de facturas.

## Requirements

### Requirement: Referencia de cliente por empresa

Cuando se incorpore la facturación, cada factura MUST referenciar a un cliente de la empresa emisora mediante una clave foránea hacia `client (client_id, company_id)`.

#### Scenario: Cliente ajeno a la empresa

- **WHEN** se intenta asociar una factura de una empresa a un cliente de otra
- **THEN** se rechaza la referencia

### Requirement: Datos de comprador inmutables al emitir

La factura MUST conservar el tipo y número de identificación, nombre legal, dirección de facturación y correo del comprador en el momento de emisión.

#### Scenario: Edición posterior de una ficha local

- **WHEN** después de emitir se modifican los datos de `person`, `person_identification` o `client`
- **THEN** los datos de comprador registrados en la factura se mantienen sin cambios
