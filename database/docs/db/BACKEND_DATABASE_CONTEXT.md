# Contexto de base de datos para backend

## Instalación inicial

La [guía de instalación de PostgreSQL](../../README-bootstrap.md) cubre las tablas, las semillas y las funciones. Para registro de empresas, alta de usuarios, identidades y clientes usa los [contratos de PostgreSQL](../../postgresql/README.md). Los nombres `P_*` de esta página corresponden a SQL Server.

El [catálogo de permisos](../../seeds/01-seed-base-permissions.sql) es global. Usa `permission.code` como identificador estable. La desactivación usa `user.deactivate` y `client.deactivate`. Para las asignaciones de perfiles a usuarios, distingue `profile.assign` de `profile.revoke`. Para reemplazar los permisos de un perfil se requiere `permission.assign`, incluso si la lista queda vacía.

El registro de empresa debe consultar los permisos iniciales ya cargados y asignar al perfil `ADMIN` únicamente los códigos previstos y activos. El backend debe obtener el usuario, la empresa y el perfil activo de la sesión autenticada. Los procedimientos de referencia siguen en T-SQL.

## Modelo de identidad y clientes

Cada `AppUser` pertenece a una sola empresa tenant (`CompanyId`). Sus perfiles se asignan mediante `UserProfile`, cuyas FKs compuestas garantizan que todos pertenecen a esa misma empresa. Despues de validar las credenciales, el usuario elige un perfil activo para la sesion; las autorizaciones usan solo ese perfil y no combinan permisos. La empresa se obtiene de la identidad autenticada y nunca se acepta como tenant arbitrario desde el cliente.

| Tabla | Propiedad | Función |
| --- | --- | --- |
| `Person` | Global | Persona natural, jurídica o pública (`N`/`J`/`P`), nombre legal y nombre comercial y teléfono global opcionales. |
| `PersonIdentification` | Global | Identidad única por tipo y valor normalizado. |
| `Client` | Tenant | Relación comercial y datos de contacto de una `Company` con una `Person`. |

El backend siempre usa `UserId` y `CompanyId` de la sesión. La resolución exige `client.create`, el alta exige `client.create`, el cambio exige `client.update`, la baja exige `client.deactivate` y la reactivación exige `client.reactivate`.

`P_Person_ResolveIdentification` busca primero el maestro global por tipo y valor exactos. Si devuelve ausencia, el backend puede consultar un servicio externo y mostrar una sugerencia editable; SQL no realiza HTTP y no conserva datos técnicos ni tributarios de esa consulta.

`P_Client_Create` recibe una persona existente o datos manuales confirmados. En el segundo caso crea `Person`, `PersonIdentification` y `Client` atómicamente. `P_Client_Update` y `P_Client_Deactivate` solo modifican la relación comercial de la empresa activa.

Los contratos de identificación usan `IdentificationType.Code`, no `IdentificationTypeId`. `P_Identification_ValidateInput` aplica en registro, usuarios y clientes una regla única: tipo con `Status = 'A'`, valor normalizado dentro de rango, solo-numérico cuando corresponda y compatible con `PersonType`. Un tipo inactivo se conserva para historia, pero no se admite para nuevas identidades ni como selección de facturación.

## Relaciones críticas

- `PersonIdentification` es global y única por tipo más identificación normalizada.
- `Client.CompanyId` delimita los contactos y condiciones comerciales.
- `Client(DefaultBillingIdentificationId, PersonId)` prueba que la identificación facturable pertenece a la persona del cliente.
- `Client(ClientId, CompanyId)` queda disponible para una futura FK compuesta de factura.

La identificación visible y normalizada admite hasta 20 caracteres. `P` utiliza `AllowsLegalEntity`; la dirección, correo y condiciones comerciales pertenecen a `Client` por empresa. En una base nueva se crean las tablas, se cargan los catálogos y luego los permisos.
