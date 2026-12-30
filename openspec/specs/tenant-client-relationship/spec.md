# tenant-client-relationship Specification

## Purpose

Delimitar la relación comercial entre una empresa y una persona de esa empresa, sus documentos y sus condiciones de facturación.

## Requirements

### Requirement: Cliente y persona de la misma empresa

PostgreSQL MUST mantener una sola relación por par `(company_id, person_id)` en `client` y exigir que la identificación de facturación pertenezca a la misma empresa y persona.

#### Scenario: El mismo documento aparece en dos empresas

- **WHEN** dos empresas registran a un cliente con el mismo documento
- **THEN** cada una utiliza su propia ficha de persona y su propio cliente
- **AND** una referencia al documento de la otra empresa se rechaza

#### Scenario: El documento deja de ser facturable

- **WHEN** se desactiva un tipo de identificación o deja de admitir facturación
- **THEN** se conserva la identificación histórica
- **AND** seleccionar ese documento para facturar o reactivar al cliente con él falla

### Requirement: Contactos y condiciones locales

El sistema MUST exigir una dirección de facturación, teléfono y correo no vacíos por cliente. El límite de crédito opcional debe ser no negativo y el plazo opcional debe estar entre 0 y 3650 días.

#### Scenario: Contacto sugerido por una consulta externa

- **WHEN** el backend obtiene una dirección o datos de contacto
- **THEN** el operador de la empresa confirma los datos antes de guardarlos

#### Scenario: Edición desde otra empresa

- **WHEN** un operador con `client.update` intenta modificar un cliente de otra empresa
- **THEN** se conservan los contactos y las condiciones comerciales originales

### Requirement: Integridad de las referencias

El esquema MUST conservar la clave única `client (client_id, company_id)` para referencias comerciales y la clave foránea compuesta que controla el documento de facturación.

#### Scenario: Cambio en las relaciones

- **WHEN** cambia una clave o cardinalidad de clientes, personas o documentos
- **THEN** se actualizan el diagrama, las guías de integración y las pruebas de aislamiento correspondientes
