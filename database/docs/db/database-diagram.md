# Relaciones de Nicole en PostgreSQL

El [inventario de tablas](../../../TABLAS_PROYECTO.md) enlaza el DDL de cada entidad. Los diagramas detallan las 39 tablas y las 365 columnas de `public`. Cada bloque dibuja las relaciones internas de su grupo. Las columnas marcadas con `FK` incluyen también las referencias a otros grupos.

`PK` identifica columnas de la clave primaria y `UK` señala restricciones únicas de una sola columna. Para claves compuestas, índices parciales y validaciones, consulta los [scripts de creación](../../tables/). El importe `credit_limit` usa `numeric(18,2)`.

## Relaciones entre grupos

```mermaid
erDiagram
    app_user ||--o{ user_company : accede
    company ||--o{ user_company : vincula
    company ||--o{ person : registra
    person ||--o{ user_company : identifica
    person ||--o| client : compra
    person ||--o{ person_identification : documenta
    person_identification ||--o| client : facturacion
    company ||--o{ profile : define
    user_company ||--o{ user_profile : recibe
    profile ||--o{ user_profile : asigna
    user_profile |o--o{ user_session : contexto
    app_user ||--o{ user_session : inicia
```

## Empresas y establecimientos

Las sucursales pertenecen a una empresa. La matriz se distingue por `is_main`. La relación entre empresas usa `parent_company_id`.

```mermaid
erDiagram
    company {
        uuid company_id PK, FK
        varchar(13) identification UK
        varchar(150) trade_name
        varchar(200) business_name
        varchar(500) main_address
        varchar(150) email
        char(1) taxpayer_type_id FK
        uuid tax_regime_id FK
        boolean is_accounting_required
        boolean is_special_taxpayer
        varchar(50) special_taxpayer_resolution
        boolean is_withholding_agent
        varchar(50) withholding_agent_resolution
        boolean is_qualified_artisan
        varchar(10) artisan_qualification
        char(1) status FK
        uuid representative_id FK
        uuid parent_company_id FK
        varchar(30) environment
        varchar(3) currency
        varchar(60) timezone
        varchar(3) language_code
        jsonb setup_draft
        uuid setup_completed_by FK
        timestamptz(3) setup_completed_at
        varchar(80) created_by
        timestamptz(0) created_at
        varchar(80) updated_by
        timestamptz(0) updated_at
    }
    company_branch {
        uuid company_branch_id PK
        uuid company_id FK
        varchar(3) establishment_code
        varchar(150) branch_name
        boolean is_main
        varchar(500) address
        varchar(50) phone
        varchar(150) email
        varchar(4) canton_code FK
        char(1) status FK
        varchar(80) created_by
        timestamptz(0) created_at
        varchar(80) updated_by
        timestamptz(0) updated_at
    }
    company_emission_point {
        uuid company_emission_point_id PK
        uuid company_branch_id FK
        varchar(3) emission_point_code
        varchar(150) name
        char(1) status FK
        varchar(80) created_by
        timestamptz(0) created_at
        varchar(80) updated_by
        timestamptz(0) updated_at
    }
    province {
        varchar(2) province_code PK
        varchar(100) name UK
        char(1) status FK
        timestamptz(0) created_at
        timestamptz(0) updated_at
    }
    canton {
        varchar(4) canton_code PK
        varchar(2) province_code FK "generada"
        varchar(100) name
        char(1) status FK
        timestamptz(0) created_at
        timestamptz(0) updated_at
    }
    company_hierarchy_audit {
        bigint company_hierarchy_audit_id PK
        uuid company_id FK
        uuid previous_parent_id FK
        uuid new_parent_id FK
        varchar(80) actor
        name database_user
        timestamptz(3) occurred_at
    }
    company_audit {
        bigint company_audit_id PK
        uuid company_id FK
        varchar(80) actor
        name database_user
        timestamptz(3) occurred_at
        jsonb previous_values
        jsonb new_values
    }
    province ||--o{ canton : "province_code"
    company |o--o{ company : "parent_company_id"
    company ||--o{ company_audit : "company_id"
    canton |o--o{ company_branch : "canton_code"
    company ||--o{ company_branch : "company_id"
    company_branch ||--o{ company_emission_point : "company_branch_id"
    company ||--o{ company_hierarchy_audit : "company_id"
    company |o--o{ company_hierarchy_audit : "new_parent_id"
    company |o--o{ company_hierarchy_audit : "previous_parent_id"
```

## Personas y clientes

Cada persona pertenece a una empresa. La referencia de facturación de `client` usa `(company_id, person_id, default_billing_identification_id)` para garantizar la titularidad del documento. La clave única `(client_id, company_id)` permite la [referencia futura desde facturación](integrations/CONTRATO_FACTURA_FUTURA_CLIENTE.md).

```mermaid
erDiagram
    person {
        uuid person_id PK
        uuid company_id FK
        char(1) person_type FK
        varchar(200) first_name
        varchar(80) middle_name
        varchar(80) last_name
        varchar(250) legal_name
        varchar(250) trade_name
        char(1) status FK
        varchar(80) created_by
        timestamptz(0) created_at
        varchar(80) updated_by
        timestamptz(0) updated_at
    }
    person_type {
        char(1) person_type_id PK
        varchar(50) name UK
        varchar(150) description
        char(1) status FK
        timestamptz(0) created_at
        timestamptz(0) updated_at
    }
    person_identification {
        bigint person_identification_id PK
        uuid company_id FK
        uuid person_id FK
        char(2) identification_type_id FK
        varchar(20) identification
        varchar(20) normalized_identification "generada"
        boolean is_primary
        timestamptz(3) created_at
        uuid created_by_user_id FK
        timestamptz(3) updated_at
        uuid updated_by_user_id FK
    }
    identification_type {
        char(2) identification_type_id PK
        varchar(32) code UK
        varchar(50) name UK
        varchar(150) description
        smallint min_length
        smallint max_length
        boolean is_numeric_only
        boolean allows_natural_person
        boolean allows_legal_entity
        boolean is_billing_allowed
        char(1) status FK
        timestamptz(0) created_at
        timestamptz(0) updated_at
    }
    client {
        uuid client_id PK
        uuid company_id FK
        uuid person_id FK
        bigint default_billing_identification_id FK
        varchar(500) billing_address
        varchar(50) phone
        varchar(254) email
        numeric credit_limit
        smallint payment_term_days
        varchar(20) accounts_receivable
        char(1) status FK
        varchar(500) remarks
        varchar(80) created_by
        timestamptz(0) created_at
        varchar(80) updated_by
        timestamptz(0) updated_at
    }
    person_audit {
        bigint person_audit_id PK
        uuid company_id FK
        uuid person_id FK
        varchar(20) operation_code
        varchar(80) actor
        name database_user
        timestamptz(3) occurred_at
        jsonb previous_values
        jsonb new_values
    }
    person_identification ||--o| client : "company_id, person_id, default_billing_identification_id"
    person ||--o| client : "company_id, person_id"
    person_type ||--o{ person : "person_type"
    person ||--o{ person_audit : "company_id, person_id"
    person ||--o{ person_identification : "company_id, person_id"
    identification_type ||--o{ person_identification : "identification_type_id"
```

## Cuentas y sesiones

`user_company` enlaza una cuenta con una ficha de su empresa por `(company_id, person_id)`. La sesión empresarial referencia la asignación `user_profile` y el perfil de la empresa elegida.

```mermaid
erDiagram
    app_user {
        uuid user_id PK
        varchar(200) first_name
        varchar(80) middle_name
        varchar(80) last_name
        varchar(500) password_hash
        uuid credential_version
        varchar(150) email UK
        timestamptz(3) email_verified_at
        varchar(50) phone
        timestamptz(3) last_login_at
        timestamptz(3) password_changed_at
        integer failed_login_attempts
        timestamptz(3) locked_until
        boolean is_blocked
        boolean requires_new_password
        boolean must_update
        char(1) status FK
        varchar(80) created_by
        timestamptz(0) created_at
        varchar(80) updated_by
        timestamptz(0) updated_at
    }
    user_company {
        uuid user_company_id PK
        uuid user_id FK
        uuid company_id FK
        uuid person_id FK
        boolean is_blocked
        varchar(300) access_reason
        char(1) status FK
        varchar(80) created_by
        timestamptz(0) created_at
        varchar(80) updated_by
        timestamptz(0) updated_at
    }
    user_company_audit {
        bigint user_company_audit_id PK
        uuid user_id FK
        uuid company_id FK
        varchar(20) operation_code
        varchar(300) reason
        varchar(80) actor
        name database_user
        timestamptz(3) occurred_at
    }
    user_session {
        uuid user_session_id PK
        uuid user_id FK
        text session_scope
        uuid company_id FK
        uuid profile_id FK
        boolean profile_withdrawn
        bytea token_hash UK
        timestamptz(3) created_at
        timestamptz(3) last_seen_at
        timestamptz(3) expires_at
        timestamptz(3) revoked_at
        uuid revoked_by FK
        varchar(16) revocation_code
    }
    account_token {
        uuid account_token_id PK
        uuid user_id FK
        varchar(24) purpose
        bytea token_hash UK
        timestamptz(3) created_at
        timestamptz(3) expires_at
        timestamptz(3) used_at
        timestamptz(3) revoked_at
    }
    user_security_audit {
        bigint user_security_audit_id PK
        uuid user_id FK
        uuid company_id FK
        uuid profile_id FK
        varchar(32) operation_code
        varchar(80) actor
        name database_user
        timestamptz(3) occurred_at
    }
    app_user ||--o{ account_token : "user_id"
    app_user ||--o{ user_company : "user_id"
    user_company ||--o{ user_company_audit : "user_id, company_id"
    user_company |o--o{ user_security_audit : "user_id, company_id"
    app_user |o--o{ user_security_audit : "user_id"
    app_user ||--o{ user_session : "user_id"
    app_user |o--o{ user_session : "revoked_by"
```

## Perfiles y permisos

`user_profile` referencia tanto a `user_company` por `(user_id, company_id)` como a `profile` por `(profile_id, company_id)`. Los permisos proceden solo del perfil activo.

```mermaid
erDiagram
    profile {
        uuid profile_id PK
        uuid company_id FK
        varchar(150) name
        varchar(250) description
        char(1) status FK
        varchar(80) created_by
        timestamptz(0) created_at
        varchar(80) updated_by
        timestamptz(0) updated_at
    }
    permission {
        uuid permission_id PK
        varchar(150) code UK
        varchar(150) name
        varchar(250) description
        varchar(50) module_code
        char(1) status FK
        varchar(80) created_by
        timestamptz(0) created_at
        varchar(80) updated_by
        timestamptz(0) updated_at
    }
    profile_permission {
        uuid profile_permission_id PK
        uuid profile_id FK
        uuid permission_id FK
        char(1) status FK
        varchar(80) created_by
        timestamptz(0) created_at
        varchar(80) updated_by
        timestamptz(0) updated_at
    }
    user_profile {
        uuid user_profile_id PK
        uuid user_id FK
        uuid company_id FK
        uuid profile_id FK
        char(1) status FK
        varchar(80) created_by
        timestamptz(0) created_at
        varchar(80) updated_by
        timestamptz(0) updated_at
    }
    profile_permission_audit {
        bigint profile_permission_audit_id PK
        uuid company_id FK
        uuid profile_id FK
        uuid permission_id FK
        varchar(20) operation_code
        varchar(80) actor
        name database_user
        timestamptz(3) occurred_at
    }
    user_profile_audit {
        bigint user_profile_audit_id PK
        uuid user_id FK
        uuid company_id FK
        uuid profile_id FK
        varchar(20) operation_code
        varchar(80) actor
        name database_user
        timestamptz(3) occurred_at
    }
    permission ||--o{ profile_permission : "permission_id"
    profile ||--o{ profile_permission : "profile_id"
    profile_permission ||--o{ profile_permission_audit : "profile_id, permission_id"
    profile ||--o{ profile_permission_audit : "profile_id, company_id"
    profile ||--o{ user_profile : "profile_id, company_id"
    profile ||--o{ user_profile_audit : "profile_id, company_id"
    user_profile ||--o{ user_profile_audit : "user_id, profile_id"
```

## Delegaciones e invitaciones

El perfil que delega y el que se ofrece pertenecen a la misma empresa. Las invitaciones identifican a la persona local y al responsable.

```mermaid
erDiagram
    profile_delegation {
        uuid company_id FK
        uuid grantor_profile_id PK, FK
        uuid target_profile_id PK, FK
        char(1) status FK
        varchar(80) created_by
        timestamptz(0) created_at
        varchar(80) updated_by
        timestamptz(0) updated_at
    }
    profile_delegation_audit {
        bigint profile_delegation_audit_id PK
        uuid company_id FK
        uuid grantor_profile_id FK
        uuid target_profile_id FK
        varchar(20) operation_code
        varchar(80) actor
        name database_user
        timestamptz(3) occurred_at
    }
    company_invitation {
        uuid company_invitation_id PK
        uuid company_id FK
        uuid person_id FK
        varchar(254) email
        uuid offered_profile_id FK
        uuid created_by_user_id FK
        uuid created_by_profile_id FK
        uuid responsible_user_id FK
        uuid responsible_profile_id FK
        bytea token_hash UK
        varchar(16) status
        timestamptz(3) created_at
        timestamptz(3) sent_at
        timestamptz(3) expires_at
        timestamptz(3) resolved_at
        uuid resolved_by_user_id FK
        jsonb consent_evidence
        timestamptz(3) updated_at
    }
    company_invitation_history {
        bigint company_invitation_history_id PK
        uuid company_id FK
        uuid company_invitation_id FK
        varchar(20) event_code
        uuid actor_user_id FK
        uuid actor_profile_id FK
        uuid offered_profile_id FK
        bytea invalidated_token_hash
        timestamptz(3) expires_at
        jsonb details
        name database_user
        timestamptz(3) occurred_at
    }
    user_notification {
        uuid user_notification_id PK
        uuid user_id FK
        uuid company_id FK
        varchar(32) notification_code
        jsonb payload
        timestamptz(3) created_at
        timestamptz(3) read_at
    }
    company_invitation ||--o{ company_invitation_history : "company_id, company_invitation_id"
    profile_delegation ||--o{ profile_delegation_audit : "grantor_profile_id, target_profile_id"
```

## Plataforma y aprobación

Los roles de plataforma corresponden a la cuenta global. La aprobación referencia a la empresa y al usuario responsable.

```mermaid
erDiagram
    platform_role {
        varchar(50) role_code PK
        varchar(100) name
        char(1) status FK
        timestamptz(3) created_at
    }
    platform_permission {
        varchar(80) permission_code PK
        varchar(100) name
        char(1) status FK
        timestamptz(3) created_at
    }
    platform_role_permission {
        varchar(50) role_code PK, FK
        varchar(80) permission_code PK, FK
        char(1) status FK
        timestamptz(3) created_at
    }
    user_platform_role {
        uuid user_id PK, FK
        varchar(50) role_code PK, FK
        char(1) status FK
        timestamptz(3) granted_at
        name granted_by
    }
    company_approval {
        uuid company_id PK, FK
        uuid approved_by FK
        timestamptz(3) approved_at
        name database_user
    }
    platform_permission ||--o{ platform_role_permission : "permission_code"
    platform_role ||--o{ platform_role_permission : "role_code"
    platform_role ||--o{ user_platform_role : "role_code"
```

## Estados y tributación

`company` valida la combinación tributaria mediante `(taxpayer_type_id, tax_regime_id)`. Las referencias de estado usan `entity_status.status_code`.

```mermaid
erDiagram
    entity_status {
        char(1) status_code PK
        varchar(100) status_name UK
        varchar(255) status_description
        boolean is_active
        smallint sort_order
        timestamptz(0) created_at
        timestamptz(0) updated_at
    }
    taxpayer_type {
        char(1) taxpayer_type_id PK
        varchar(50) name UK
        varchar(150) description
        char(1) status FK
        timestamptz(0) created_at
        timestamptz(0) updated_at
    }
    tax_regime {
        uuid tax_regime_id PK
        varchar(30) code UK
        varchar(100) name UK
        varchar(150) description
        char(1) status FK
        timestamptz(0) created_at
        timestamptz(0) updated_at
    }
    taxpayer_type_regime {
        char(1) taxpayer_type_id PK, FK
        uuid tax_regime_id PK, FK
        char(1) status FK
        timestamptz(0) created_at
        timestamptz(0) updated_at
    }
    entity_status ||--o{ tax_regime : "status"
    entity_status ||--o{ taxpayer_type : "status"
    tax_regime ||--o{ taxpayer_type_regime : "tax_regime_id"
    entity_status ||--o{ taxpayer_type_regime : "status"
    taxpayer_type ||--o{ taxpayer_type_regime : "taxpayer_type_id"
```
