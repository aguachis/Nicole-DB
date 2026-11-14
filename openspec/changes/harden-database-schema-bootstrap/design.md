## Context

See [proposal.md](proposal.md) for the motivation and scope. The current SQLCMD manifest creates most tables and routines, but omits `database/types/00-create-type-permission-code-list.sql`, both files under `database/tables/indexes/`, and installs `fn_HasEffectivePermission` after routines that call it. It also mixes schema installation with three reference-data seeds. The current `02-recommended-indexes.sql` contains a stale `Client` include list, while `20-create-table-client.sql` already creates an index of the same name.

The physical DDL uses `PersonKind`, although existing entity source snapshots and several contracts already use `PersonType`. `PersonIdentification` and its schema-bound normalizer use `nvarchar(64)` despite the SRI catalog requiring a maximum physical capacity of 20 across the supported type union. `Company.ParentCompanyId` has a self-FK and direct-self `CHECK`, but neither prevents a multilevel cycle.

This is a new-database definition repository: no `ALTER`, data migration, or in-place deployment path is designed here. SQL Server execution, plan review, concurrency testing, and deployment approval remain DBA responsibilities.

## Goals / Non-Goals

**Goals:**

- Make `database/00-create-empty-database.sql` the sole supported SQLCMD entry point for physically provisioning a new, empty database.
- Keep static seeds available but separate from schema creation, so the caller explicitly chooses when to initialize catalogs and permissions.
- Make the reviewed data-integrity decisions enforceable in the base DDL: `PersonType`, nonblank values, SRI length capacity, and acyclic Company hierarchy.
- Centralize non-constraint secondary indexes in one idempotent catalog, with each index tied to a concrete FK, hierarchy, or documented query path.
- Leave active source documentation and integration contracts synchronized with physical names and file locations.

**Non-Goals:**

- No data migration, compatibility view, alias, or `ALTER` script for an existing database.
- No change to tenant isolation: `AppUser.CompanyId`, composite UserProfile FKs, the selected active profile, and effective-permission checks remain unchanged.
- No new fiscal checksum algorithm, SRI web integration, or new identification type beyond the five codes already present in the reference seed.
- No automatic population of catalogs, permissions, users, companies, or mock records in the empty-schema bootstrap.
- No decision to make optional `AppUser.Username` unique: `01-app-user-unique-username-filtered.sql` remains an explicitly opt-in rule until the product adopts username as a unique login/search contract.

## Decisions

### 1. Replace the legacy manifest with a guarded empty-schema provisioner

Create `database/00-create-empty-database.sql` as a SQLCMD script that declares a database-name variable, executes in `master`, creates the database only if absent, switches context, and includes all object scripts in dependency order. If the database exists, it will throw before object creation instead of treating a potentially populated database as a safe rerun target.

The provisioner will exclude `database/seeds/**`. This gives “base vacía” its literal meaning: schema with no rows. `00-seed-base-catalogs.sql`, `01-seed-base-permissions.sql`, and the client-permission seed remain separately executable initialization choices; `99-insert-mock-data.sql` is removed rather than preserved as an optional script.

The order will be:

1. User-defined types, then core tables in FK order: status; identification/person types; Person; Company; branches/emission points; AppUser/Profile/Permission; ProfilePermission/UserProfile/UserProfileAudit; PersonIdentification; Client.
2. Hierarchy trigger and the canonical secondary-index catalog after their tables exist.
3. Functions/helpers before their consumers: `fn_NormalizeIdentification` is created with PersonIdentification; `P_Identification_ValidateInput` follows it; `fn_HasEffectivePermission` precedes every protected user, profile, registry, and client procedure; the table type precedes `P_ProfilePermission_ReplaceByProfile`.
4. Public procedures and, last, the runtime grants.

The old `database/20260905_001_crear_bd_registro_global_clientes.sql` is deleted. Live README and database documentation links move to the new entry point. Historical OpenSpec artifacts are not retroactively rewritten.

Alternative rejected: keep the old manifest and merely add missing `:r` entries. Its versioned name, seed side effects, and unsafe rerun semantics conflict with the requested empty-database installation contract.

### 2. Preserve a separate secondary-index inventory and remove duplicate definitions

`database/tables/indexes/02-recommended-indexes.sql` stays in the repository but becomes the canonical, idempotent DDL for supported non-constraint indexes and is included by the bootstrap. The name can remain for path stability, while its header and documentation will identify it as the current index inventory rather than an optional checklist.

`IX_Client_Company_Status` will have one definition only, in that inventory, with an include list composed only of actual `Client` columns. The inline duplicate in `20-create-table-client.sql` will be removed. Constraint-backed indexes and the filtered unique primary-identification index remain close to their table definitions because they enforce data rules, not merely access paths.

The inventory will retain currently justified AppUser, UserProfile, ProfilePermission, Permission, CompanyBranch, and CompanyEmissionPoint indexes and add:

- filtered `Company(ParentCompanyId)` for child lookups and hierarchy validation;
- `PersonIdentification(PersonId)` for ownership lookup and FK checks;
- `ProfilePermission(PermissionId)` for reverse permission references;
- `Client(PersonId)` for relationship lookup and reverse FK checks.

No standalone Status index will be introduced. PK/UNIQUE keys whose leftmost columns already cover a relationship are not duplicated.

Alternative rejected: distribute every secondary index inside individual table scripts. That obscures the complete deployment inventory and allowed the stale Client definition to survive unnoticed.

### 3. Make PersonType a closed required contract and map public entities to organizational identification policy

`Person.PersonKind` becomes `Person.PersonType`, remains `NOT NULL`, and keeps its FK to `PersonType(PersonTypeId)` under the renamed constraint. `PersonTypeId` gains a closed-domain `CHECK` for `N`, `J`, and `P`; `00-seed-base-catalogs.sql` adds the `P` row (`Persona pública`).

Every current procedure, routine parameter, result-set field, integration contract, entity document, and live diagram that names `PersonKind` will be changed to `PersonType`. The relevant validation paths will accept `P`. Rather than add a third applicability flag to `IdentificationType`, `P` deliberately uses the existing organizational/legal applicability (`AllowsLegalEntity`). This retains the two-axis identification policy and avoids a new metadata migration for a classification that is organizational for identification purposes.

Alternative rejected: retain `PersonKind` as a compatibility alias. The user selected `PersonType` as the single name; a parallel name would preserve ambiguity and make new contracts harder to maintain.

### 4. Use 20 characters as the physical union bound for PersonIdentification

The SRI reference catalog has fixed numeric RUC/cédula/consumer-final forms and variable alphanumeric passport/foreign forms. Therefore, `PersonIdentification.Identification`, `fn_NormalizeIdentification` input/return values, and dependent normalized-identification variables will use `nvarchar(20)`. `IdentificationType` will enforce `MaxLength <= 20`; individual seed metadata remains the rule for 10- or 13-character numeric types.

The normalized type/value unique key and one-primary filtered unique index do not change. Per-document XML restrictions remain a serialization concern and do not reduce the global master’s supported capacity.

Alternative rejected: `nvarchar(13)` globally. It would make passport and foreign identification metadata inconsistent and reject SRI-supported values.

### 5. Enforce meaningful mandatory text with table-level CHECK constraints

Add trimming checks to `Company.Identification`, `Company.BusinessName`, `IdentificationType.Code`, and `IdentificationType.Name`. These checks complement `NOT NULL` and `UNIQUE`: neither of the existing constraints rejects a blank or whitespace-only value.

The checks deliberately validate presence, not fiscal semantics. Length, numeric-only, and PersonType compatibility stay governed by `IdentificationType` metadata and its validation path.

### 6. Guard the adjacency-list hierarchy with a transaction-scoped lock and set-based trigger

Retain the self-FK and `CK_Company_ParentCompany` for cheap single-row protections. Add an `AFTER INSERT, UPDATE` trigger dedicated to changes in `ParentCompanyId`. It will acquire a transaction-owned application lock for the Company hierarchy, walk ancestor paths for all rows in `inserted` with a recursive, cycle-safe query, and `THROW` when a proposed row reaches itself.

The application lock serializes rare hierarchy writes, eliminating the read-committed race where two sessions could separately approve `A → B` and `B → A`. The trigger must be set based, not assume one row in `inserted`, and must leave non-hierarchy updates unaffected. The filtered ParentCompanyId index supports both traversal and child lookup.

Alternative rejected: a FK or CHECK alone, because SQL Server declarative constraints cannot detect an arbitrary cycle across multiple rows. A closure table or `hierarchyid` would require a larger model redesign and still needs controlled write logic.

### 7. Treat documentation cleanup as source synchronization, not historical rewriting

Rename `database/docs/db/databse-diagrama.md` to `database/docs/db/database-diagram.md` and update all live links. The diagram must reflect actual columns—including Person first/middle/last names and phone—remove stale `IdentificationType.IsActive`, show `Person.PersonType`, the `P` classification, the Company hierarchy rule, and the final indexes/compound keys.

`entities/person.md`, `person-type.md`, `global-tax-identity-registry.md`, `company.md`, `BACKEND_DATABASE_CONTEXT.md`, integration documents, `README.md`, and database bootstrap documentation will be synchronized. `puntos_mejora.md` is removed because this proposal supersedes its actionable items; references to the deleted mock seed are replaced with the reference-seed workflow. Archived OpenSpec records keep their original paths and wording as historical evidence.

## Risks / Trade-offs

- [An empty schema cannot service application workflows before reference rows exist] → Keep reference seeds versioned and document their explicit, post-bootstrap execution order.
- [A SQLCMD database-name variable may target the wrong environment] → Require the DBA to review the variable and make the script fail when the database already exists.
- [Renaming PersonKind breaks database consumers] → Inventory all live DDL, routines, contracts, docs, and generated models before applying; release the renamed schema and consumer contracts together.
- [P has different fiscal applicability in a future jurisdiction] → The `P → AllowsLegalEntity` mapping is explicit; revise the identification-policy capability before adding a third applicability flag.
- [A global application lock serializes parent changes] → Parent restructuring is expected to be rare; integrity and deterministic concurrency take precedence. The DBA will review lock behavior under expected load.
- [Additional FK-support indexes increase write cost] → Limit additions to reviewed paths and ask the DBA to inspect index plans and write overhead on representative data.
- [The sibling `unify-identification-policy` change touches the same catalog and routines] → Reconcile both changes before implementation; do not overwrite its Status/Code policy or duplicate its tasks.

## Migration Plan

1. Review the two OpenSpec changes together and merge their common file edits into one implementation order for a new database only.
2. Create the new bootstrap and hierarchy-trigger location, then update DDL, index inventory, routine dependencies, seeds, and grants.
3. Remove the legacy manifest, mock seed, stale improvement document, duplicate inline index, and renamed diagram path only after all live references target their replacements.
4. Ask the DBA to execute the canonical bootstrap against a disposable SQL Server environment, then separately run reference seeds when application-readiness—not an empty schema—is being validated.
5. The DBA must verify object creation order, absence of bootstrap rows, catalog seed behavior, `N/J/P` acceptance/rejection, blank-value checks, 20-character identification boundaries, direct/indirect/concurrent hierarchy cycles, FK-support index definitions, and effective-permission behavior for the active Company/profile.
6. Before deployment, the rollback is to restore the previous repository scripts and use the prior empty-database bootstrap only for a fresh, unused database. Existing databases are out of scope and must not receive this bootstrap.
