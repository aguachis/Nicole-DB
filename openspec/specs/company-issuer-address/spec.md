# company-issuer-address Specification

## Purpose

Conservar la identidad tributaria y la dirección de la empresa emisora de forma independiente de las direcciones de clientes y sucursales.

## Requirements

### Requirement: Dirección de la empresa emisora

PostgreSQL MUST conservar el RUC único en `company.identification`, la razón social en `business_name`, el nombre comercial opcional en `trade_name` y la dirección de la empresa en `main_address`.

#### Scenario: El borrador todavía no incluye dirección

- **WHEN** el administrador guarda un borrador sin dirección de la empresa
- **THEN** la configuración queda pendiente y ninguna dirección de cliente sustituye el dato faltante

#### Scenario: Se completa la configuración

- **WHEN** el operador autorizado finaliza con una dirección válida y los demás datos obligatorios
- **THEN** se copia la dirección a la sucursal matriz en la misma transacción
- **AND** los cambios posteriores de la dirección de empresa conservan la dirección de la sucursal
