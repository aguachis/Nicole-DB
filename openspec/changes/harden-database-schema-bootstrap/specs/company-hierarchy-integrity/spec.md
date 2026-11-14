## Purpose

Protect the optional Company parent hierarchy so every persisted relationship forms an acyclic tree even when concurrent writers modify parent assignments.

## ADDED Requirements

### Requirement: Company parent relationships are valid and acyclic

The system SHALL allow a Company to have zero or one parent Company. A persisted parent SHALL exist, SHALL NOT be the same Company, and SHALL NOT make the Company an ancestor of itself through any number of parent links.

#### Scenario: A company has no parent

- **WHEN** a Company is created or updated with no parent
- **THEN** the operation is permitted if its other integrity rules are satisfied

#### Scenario: A direct self-reference is attempted

- **WHEN** a Company is assigned itself as parent
- **THEN** the database rejects the write

#### Scenario: An indirect cycle is attempted

- **WHEN** assigning a parent would create a path such as `A → B → A` or a longer cycle
- **THEN** the database rejects the write

### Requirement: Hierarchy validation is atomic across concurrent writes

The system SHALL validate proposed parent relationships atomically so concurrent writes cannot independently pass validation and persist a cycle together.

#### Scenario: Two sessions attempt opposite parent assignments

- **WHEN** concurrent transactions attempt to assign `A` as child of `B` and `B` as child of `A`
- **THEN** at most one transaction can commit its parent assignment
- **AND** no persisted hierarchy cycle exists after both transactions complete

