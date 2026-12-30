# Contexto de base de datos para backend

## Instalación inicial

La [guía de instalación de PostgreSQL](../../README-bootstrap.md) cubre las tablas, las semillas y las funciones. Para registro de empresas, alta de usuarios, identidades y clientes usa los [contratos de PostgreSQL](../../postgresql/README.md). Los procedimientos `P_*` de los documentos históricos corresponden a SQL Server.

El [catálogo de permisos](../../seeds/01-seed-base-permissions.sql) es global. Usa `permission.code` como identificador estable. La desactivación usa `user.deactivate` y `client.deactivate`. Para las asignaciones de perfiles a usuarios, distingue `profile.assign` de `profile.revoke`. Para reemplazar los permisos de un perfil se requiere `permission.assign`, incluso si la lista queda vacía.

El registro de empresa debe consultar los permisos iniciales ya cargados y asignar al perfil `ADMIN` únicamente los códigos previstos y activos. Usa el [contrato de sesión](../../postgresql/authentication.md) para identificar al usuario. Solo `COMPANY` aporta empresa y perfil a las llamadas del ERP. `PERSONAL` permite mantener la autenticación sin permisos empresariales. Las [operaciones globales](../../postgresql/platform.md) verifican la sesión personal mediante su huella. Atiende `must_update` antes de [configurar la empresa](../../postgresql/company-setup.md). Una empresa nueva queda fuera del selector hasta su aprobación. Durante el pendiente de configuración solo se permite `company.setup` en el perfil autorizado. Los procedimientos de referencia siguen en T-SQL.

## Modelo de identidad y clientes

Una cuenta `app_user` tiene nombres y correo de acceso propios. El correo normalizado es único. `user_company` identifica la ficha por `(company_id, person_id)` y admite una cuenta activa por ficha local. El backend deriva actor, empresa y perfil de la sesión y autoriza con los permisos de ese perfil.

| Tabla | Ámbito | Función |
| --- | --- | --- |
| `person` | Empresa | Persona natural, jurídica o pública (`N`/`J`/`P`), con nombre legal obligatorio y nombre comercial opcional. |
| `person_identification` | Empresa | Documento único por empresa, tipo y valor normalizado. |
| `client` | Empresa | Relación comercial con contacto obligatorio y condiciones propias. |

El backend consulta `resolve_person` antes del alta. Si no hay coincidencia local de cédula o RUC consulta el servicio externo. Si no hay resultado permite ingreso manual. PostgreSQL valida el tipo y formato con `validate_identification`. El alta y la resolución exigen `client.create`. La edición comercial, la desactivación y la reactivación requieren `client.update`, `client.deactivate` y `client.reactivate` respectivamente.

## Relaciones críticas

- `user_company`, `company.representative_id` y `client` referencian personas de su misma empresa. Ninguna operación busca un documento en otras empresas.
- `client (company_id, person_id, default_billing_identification_id)` garantiza que el documento de facturación pertenece a la ficha de esa empresa.
- `client (client_id, company_id)` permite una futura referencia compuesta desde la factura.
- `register_company_for_user` devuelve un nuevo `person_id` con el mismo `user_id`. En el primer `assign_company_access` se informa el documento confirmado para la empresa de destino. Ver [registro y vinculaciones](../../postgresql/corporate.md).

Los documentos admiten hasta 20 caracteres. El tipo `P` utiliza las reglas de organizaciones. Los nombres de una cuenta no se sincronizan con fichas locales al editarlos.
