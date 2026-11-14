## Purpose

Define a repeatable, safe SQLCMD entry point that provisions the complete Nicole schema on a new database without injecting reference, operational, or mock data.

## ADDED Requirements

### Requirement: A canonical bootstrap provisions only a new empty database

The repository SHALL provide one documented SQLCMD bootstrap as the supported entry point for a new Nicole database. It SHALL create the named database from `master` only when it does not already exist, then create all required schema objects in dependency order. If the target database already exists, the bootstrap SHALL stop before changing it.

#### Scenario: Bootstrap runs for a new database name

- **WHEN** the DBA supplies a database name that does not exist and executes the canonical bootstrap in SQLCMD mode
- **THEN** the bootstrap creates that database and its complete supported schema
- **AND** it does not require manual execution of omitted object scripts

#### Scenario: Bootstrap targets an existing database

- **WHEN** the DBA supplies a database name that already exists
- **THEN** the bootstrap fails before creating or changing objects in that database

### Requirement: Empty-schema bootstrap excludes all row data

The canonical bootstrap SHALL create types, tables, constraints, computed columns, functions, triggers, indexes, procedures, security objects, and grants, but SHALL NOT insert catalog rows, permission rows, transactional rows, or mock data. Reference-data seeds SHALL remain separately executable artifacts.

#### Scenario: Bootstrap completes without seed execution

- **WHEN** the canonical bootstrap finishes on a new database
- **THEN** the schema objects exist
- **AND** no rows have been inserted by seed or mock-data scripts

### Requirement: Bootstrap dependencies are complete and ordered

The canonical bootstrap SHALL include every supported object dependency before the object that consumes it, including user-defined table types, authorization helpers, validation helpers, hierarchy integrity rules, secondary indexes, and grants.

#### Scenario: A dependent procedure is created

- **WHEN** the bootstrap creates a procedure that declares a table type or calls a helper object
- **THEN** the referenced type or helper has already been created in the same bootstrap execution

