# catalog-lookups Specification

## Purpose

Definir el formato de los catálogos del ERP, sus filtros y los datos que puede consultar cada servicio de PostgreSQL.

## Requirements

### Requirement: Consulta de catálogos por ámbito

El servicio de registro MUST consultar `list_public_catalog` para `IDENTIFICATION`, `PROVINCE`, `CANTON`, `TAXPAYER_TYPE` y `TAX_REGIME`. El servicio de autenticación usa `list_session_catalog` para `STATUS` y `PERSON_TYPE` con sesión vigente y datos personales confirmados.

#### Scenario: Opciones dependientes

- **WHEN** se solicitan cantones o regímenes tributarios
- **THEN** se exige la provincia o el tipo de contribuyente respectivamente y se devuelven únicamente las opciones asociadas

#### Scenario: Clave o filtro inválido

- **WHEN** se solicita una clave no admitida por la función o se envía un filtro padre inválido
- **THEN** la función devuelve `N1001`

### Requirement: Valores y códigos de catálogo

Cada fila MUST exponer `value`, `label`, `status`, `description` y `code`. Por defecto se devuelven opciones activas, con la posibilidad de solicitar inactivas mediante `p_include_inactive`.

#### Scenario: Selección del tipo de identificación

- **WHEN** se consulta `IDENTIFICATION` para el registro
- **THEN** solo aparecen tipos de persona natural, sin `CONSUMIDOR_FINAL`
- **AND** la cédula tiene `value` igual a `05` y `code` igual a `CEDULA`
- **AND** la escritura usa el código funcional

#### Scenario: Etiquetas y orden de presentación

- **WHEN** se obtiene un catálogo
- **THEN** la lista se ordena por etiqueta y valor, con prioridad de `sort_order` en `STATUS`
- **AND** se conservan los ceros iniciales en las claves territoriales
