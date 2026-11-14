## Purpose

Maintain one reviewed inventory of non-key indexes that supports approved foreign-key paths and hierarchy queries without duplicating constraints or low-selectivity indexes.

## ADDED Requirements

### Requirement: Secondary indexes are installed from one canonical inventory

The empty-database bootstrap SHALL install its non-key indexes through one idempotent index inventory. The inventory SHALL not contain a duplicate definition for an index already created elsewhere, nor refer to a column absent from its target table.

#### Scenario: The empty-database bootstrap is inspected

- **WHEN** the DBA reviews the index inventory and the table DDL together
- **THEN** each non-key index is defined once with columns that exist on its target table
- **AND** the bootstrap includes that inventory after the required tables exist

### Requirement: Approved relationship and hierarchy paths have supporting indexes

The index inventory SHALL include support for Company parent traversal, PersonIdentification ownership lookup, reverse ProfilePermission lookup, and Client lookup by Person. It SHALL preserve approved user, profile, permission, branch, and emission-point indexes unless an equivalent key already covers the path.

#### Scenario: A hierarchy parent is used to find children

- **WHEN** a query or integrity validation filters Companies by a non-null parent
- **THEN** an index beginning with `ParentCompanyId` is available

#### Scenario: A parent is checked for dependent identifications

- **WHEN** the database checks or queries PersonIdentification rows by Person
- **THEN** an index beginning with `PersonId` is available

### Requirement: Low-selectivity status alone is not indexed without a documented query

The index inventory SHALL NOT add an index whose only key is `Status` unless a documented query pattern and DBA review justify it.

#### Scenario: A new status-only index is proposed

- **WHEN** a contributor proposes an index keyed only by Status
- **THEN** the change is rejected unless it identifies the query pattern and the DBA approves the performance rationale

