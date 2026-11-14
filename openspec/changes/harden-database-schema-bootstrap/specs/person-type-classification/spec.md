## Purpose

Define a closed, mandatory classification of global persons so all relationships, validation paths, and documentation use the same PersonType name and values.

## ADDED Requirements

### Requirement: Every Person has one supported PersonType

Each `Person` SHALL persist a non-null `PersonType` that references the `PersonType` catalog. The database SHALL support only `N` for natural, `J` for jurídica, and `P` for pública as catalog codes.

#### Scenario: A person is saved with a supported classification

- **WHEN** a Person is created with `PersonType` equal to `N`, `J`, or `P`
- **THEN** the database accepts the classification when the referenced catalog row exists

#### Scenario: A person omits or uses an unsupported classification

- **WHEN** a Person is created or updated without a PersonType or with a code outside `N`, `J`, and `P`
- **THEN** the database rejects the write

### Requirement: PersonType is the canonical physical and integration name

The schema, database-facing contracts, and current documentation SHALL use `PersonType` for the Person classification. They SHALL NOT expose `PersonKind` as the current column, parameter, result field, or relationship name.

#### Scenario: A consumer reads a person classification after the change

- **WHEN** a supported database contract returns a person classification
- **THEN** it identifies that value as `PersonType`
- **AND** it uses the same `N`, `J`, or `P` code persisted by the Person row

