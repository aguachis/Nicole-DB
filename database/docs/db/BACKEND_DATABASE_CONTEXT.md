# Contexto de base de datos para backend

## Instalación inicial

La [guía de instalación de PostgreSQL](../../README-bootstrap.md) cubre las tablas, las semillas y las funciones. Para registro de empresas, alta de usuarios, identidades y clientes usa los [contratos de PostgreSQL](../../postgresql/README.md). Consulta las [funciones autorizadas por servicio](../../security/01-service-grants.sql) y las [reglas de conexión](../../security/README.md).

El [catálogo de permisos](../../seeds/01-seed-base-permissions.sql) es global. Usa `permission.code` como identificador estable. La desvinculación empresarial exige `company.access.revoke` y `profile.revoke`. La cuenta global se conserva. La desactivación comercial usa `client.deactivate`. Para las asignaciones de perfiles a usuarios, distingue `profile.assign` de `profile.revoke`. [set_profile_permission](../../postgresql/management.md#perfiles-y-permisos) exige `permission.assign` para otorgar o retirar un permiso. Se protegen los permisos de `ADMIN` y los de los perfiles del propio actor.

El registro de empresa debe consultar los permisos iniciales ya cargados y asignar al perfil `ADMIN` únicamente los códigos previstos y activos. Usa el [contrato de sesión](../../postgresql/authentication.md) para identificar al usuario. Solo `COMPANY` aporta empresa y perfil a las llamadas del ERP. `PERSONAL` permite mantener la autenticación sin permisos empresariales. Las [operaciones globales](../../postgresql/platform.md) verifican la sesión personal mediante su huella. Atiende `must_update` antes de [configurar la empresa](../../postgresql/company-setup.md). Una empresa nueva queda fuera del selector hasta su aprobación. Durante el pendiente de configuración solo se permite `company.setup` en el perfil autorizado. Para incorporar a otros usuarios, sigue el [flujo de invitaciones](../../postgresql/corporate.md).

## Catálogos y registro

El [catálogo público](../../postgresql/management.md#catálogos) devuelve un identificador en `value` y el código funcional en `code`. Por ejemplo, para la cédula, `value` es `05` y `p_type_code` recibe `CEDULA`. El registro inicial asigna 23 de los 25 permisos del ERP a `ADMIN` con la semilla completa. Los dos permisos de jerarquía requieren asignación expresa.

## Modelo de identidad y clientes

Una cuenta `app_user` tiene nombres y correo de acceso propios. El correo normalizado es único. `user_company` identifica la ficha por `(company_id, person_id)` y admite una cuenta activa por ficha local. El backend deriva actor, empresa y perfil de la sesión y autoriza con los permisos de ese perfil.

| Tabla | Ámbito | Función |
| --- | --- | --- |
| `person` | Empresa | Persona natural, jurídica o pública (`N`/`J`/`P`), con nombre legal obligatorio y nombre comercial opcional. |
| `person_identification` | Empresa | Documento único por empresa, tipo y valor normalizado. |
| `client` | Empresa | Relación comercial con contacto obligatorio y condiciones propias. |

`resolve_person` busca una ficha de la empresa activa antes del alta. PostgreSQL valida el tipo y formato con `validate_identification`. El alta y la resolución exigen `client.create`. [El listado y el detalle](../../postgresql/management.md) exigen `client.read`. La edición comercial, la desactivación y la reactivación requieren `client.update`, `client.deactivate` y `client.reactivate` respectivamente.

## Relaciones críticas

- `user_company`, `company.representative_id` y `client` referencian personas de su misma empresa. Ninguna operación busca un documento en otras empresas.
- `client (company_id, person_id, default_billing_identification_id)` garantiza que el documento de facturación pertenece a la ficha de esa empresa.
- `client (client_id, company_id)` permite una futura referencia compuesta desde la factura.
- `register_company_for_user` devuelve un nuevo `person_id` con el mismo `user_id`. La incorporación a una empresa existente exige aceptar la invitación mediante el enlace enviado al correo. Ver [registro y vinculaciones](../../postgresql/corporate.md).

Los documentos admiten hasta 20 caracteres. El tipo `P` utiliza las reglas de organizaciones. Los nombres de una cuenta no se sincronizan con fichas locales al editarlos.
