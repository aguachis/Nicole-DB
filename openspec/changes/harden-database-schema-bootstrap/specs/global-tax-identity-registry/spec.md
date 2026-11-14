## MODIFIED Requirements

### Requirement: Person is the global fiscal-identity master

The system SHALL retain `PersonId` and existing relationships of `Person`, including its relationships to `AppUser` and `Company.RepresentativeId`. It SHALL represent each natural, jurídica, or pública person once as a global fiscal identity with a nonblank legal name, an optional trade name, an optional global phone, and an explicit `PersonType` classification using `N`, `J`, or `P`. It SHALL NOT store tenant-specific portfolio, email, or billing address in `Person`.

#### Scenario: Reuse a verified natural person across companies

- **WHEN** two authorized companies create commercial relationships for the same verified natural person
- **THEN** both relationships SHALL reference one `Person`
- **AND** each company SHALL retain only its own client-contact and commercial data

### Requirement: Identification types express validation and billing policy

The system SHALL maintain, per active identification type, minimum and maximum length, numeric-only requirement, applicability to natural and organizational persons, billing eligibility, and a stable unique code. Maximum length SHALL not exceed 20 characters. Writes SHALL validate an identification against those metadata and the PersonType classification; `P` SHALL use the organizational applicability rule.

#### Scenario: Non-billable identifier cannot be selected for billing

- **WHEN** an actor selects an identifier whose type is not billing-eligible as a default billing identifier
- **THEN** the system SHALL reject the operation

#### Scenario: A public person uses an organizational identification type

- **WHEN** an actor creates an identification for a PersonType `P`
- **THEN** the system evaluates the type against the organizational applicability rule

## ADDED Requirements

### Requirement: Identification storage supports the complete SRI type catalog

The system SHALL retain the display and normalized forms of a PersonIdentification using capacity of up to 20 characters. It SHALL support the SRI types RUC, cédula, passport, consumer final, and foreign identification without treating every type as numeric or limiting every type to 13 characters.

#### Scenario: A foreign identification uses alphanumeric characters

- **WHEN** an active foreign-identification type accepts a nonblank alphanumeric value of at most 20 characters
- **THEN** the system permits it when its configured metadata is satisfied

#### Scenario: A RUC exceeds its configured type length

- **WHEN** an actor submits a RUC longer than the configured 13-character RUC limit
- **THEN** the system rejects the identification

### Requirement: Required identity and identification-type text is meaningful

The system SHALL reject a PersonIdentification, Company identification, Company business name, IdentificationType code, or IdentificationType name that is empty or contains only whitespace after trimming.

#### Scenario: A blank required value is submitted

- **WHEN** an actor supplies only whitespace for a required identification, business name, type code, or type name
- **THEN** the database rejects the write
