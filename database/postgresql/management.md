# Consultas y mantenimiento en PostgreSQL

Las [pruebas de gestión](../tests/management.sql) ejercitan estos contratos en una base desechable. Para las funciones empresariales, los tres primeros argumentos son siempre `p_user_id`, `p_company_id` y `p_profile_id` de la sesión `COMPANY`. La empresa debe estar configurada. PostgreSQL comprueba cada permiso en el perfil activo.

## Catálogos

[15-catalogs.sql](15-catalogs.sql) devuelve `value`, `label`, `status`, `description` y `code` como texto. Se omiten los inactivos por defecto. Con `p_include_inactive => true`, las opciones inactivas llevan `status = 'I'`. La lista se ordena por etiqueta y valor, con prioridad de `sort_order` en `STATUS`.

| Consulta | Origen de `value` | Condición |
| --- | --- | --- |
| `list_public_catalog('IDENTIFICATION')` | `identification_type.identification_type_id` | Admite persona natural. Excluye `CONSUMIDOR_FINAL` incluso al incluir inactivos. |
| `list_public_catalog('PROVINCE')` | `province.province_code` | Mantiene los ceros iniciales. |
| `list_public_catalog('CANTON','01')` | `canton.canton_code` | Provincia obligatoria. El estado combina provincia y cantón. |
| `list_public_catalog('TAXPAYER_TYPE')` | `taxpayer_type.taxpayer_type_id` | `N` o `S`. |
| `list_public_catalog('TAX_REGIME','N')` | `tax_regime.tax_regime_id` | Solo los pares de `taxpayer_type_regime` del tipo indicado. Se comprueba la vigencia de las tres filas. |
| `list_session_catalog($1,'PERSON_TYPE')` | `person_type.person_type_id` | Huella de sesión `PERSONAL` o `COMPANY` vigente y datos personales confirmados. |
| `list_session_catalog($1,'STATUS',true)` | `entity_status.status_code` | Misma regla de sesión. `is_active` determina la vigencia. |

`label` y `description` proceden de `name` y `description`, salvo `STATUS` que usa `status_name` y `status_description`. Las ubicaciones carecen de descripción. Para identificación y régimen, `code` es el código funcional utilizado por las escrituras. En los demás catálogos coincide con `value`. Solo `nicole_registration` ejecuta la consulta pública, sin sesión. `nicole_auth` ejecuta la de sesión.

## Consultas de empresa

Las [consultas](16-queries.sql) y las funciones de escritura corresponden a `nicole_api`. Una búsqueda sin coincidencias o un destino de otra empresa devuelve cero filas. Un contexto o permiso inválido produce `N3001`.

```sql
SELECT * FROM public.list_clients($1, $2, $3, p_search => 'Luna', p_page => 1, p_page_size => 25);
SELECT * FROM public.get_client($1, $2, $3, $4);
SELECT * FROM public.get_company_member($1, $2, $3, $4);
SELECT * FROM public.list_permissions($1, $2, $3, p_target_profile_id => $4);
```

| Permiso | Funciones y resultado |
| --- | --- |
| `client.read` | `list_clients` busca texto literal en nombres, correo, teléfono y documentos locales normalizados. Por defecto devuelve activos, con `p_status = 'I'` devuelve inactivos y con `NULL` incluye ambos. Páginas desde 1, de 1 a 100 filas, 25 por defecto. Orden descendente por fecha de alta y UUID. Cada fila incluye `total_count` antes de paginar. `get_client` recibe el UUID del cliente y añade la ficha local, la identificación de facturación y las condiciones comerciales. |
| `user.read` | `list_company_members` y `get_company_member` incluyen el estado local, bloqueo y asignaciones activas con el estado de cada perfil. El detalle por usuario añade nombres, motivo local y fechas. La consulta conserva los vínculos inactivos y excluye los datos de la cuenta global. |
| `profile.read` | `list_profiles` devuelve los perfiles de la empresa. `get_profile` añade fechas y el número de asignaciones activas al perfil indicado. |
| `permission.read` | `list_permissions` devuelve solo el catálogo del ERP. Con un perfil local indica si el permiso está asignado y si aplica por estado y etapa de configuración. Sin destino, `assigned` y `effective` son nulos. La autorización de una operación siempre revalida la sesión. |

## Perfiles y permisos

[17-profiles.sql](17-profiles.sql) exige un permiso por operación. El nombre `ADMIN` identifica al perfil protegido. La autorización procede de los permisos efectivos.

| Función tras los tres argumentos de contexto | Permiso | Resultado |
| --- | --- | --- |
| `create_profile(name, description?)` | `profile.create` | UUID nuevo. Sin permisos, usuarios ni delegaciones. Los nombres son únicos por empresa sin distinguir mayúsculas. |
| `update_profile(target_profile_id, changes)` | `profile.update` | `UPDATE` o `NOOP`. El objeto admite `name`, `description` y `status`. El actor no puede cambiar el estado de sus propios perfiles. Desactivar un perfil retira las sesiones que lo usaban. |
| `set_profile_permission(target_profile_id, code, enabled)` | `permission.assign` | `ASSIGN`, `REACTIVATE`, `REVOKE` o `NOOP`. Solo se pueden conceder permisos efectivos del perfil activo a perfiles activos. No se pueden alterar los permisos de los perfiles del actor. |

Se conserva el nombre, el estado y los permisos de `ADMIN`. Su descripción es editable. Para agregar administradores se comparte el mismo perfil mediante las [reglas de delegación e invitación](corporate.md). Cada transición de permiso conserva el vínculo y registra empresa, perfil, permiso, actor, operación y fecha en `profile_permission_audit`. Una repetición sin cambios conserva el historial.

## Empresa configurada

[18-company.sql](18-company.sql) separa el detalle con `company.read` de la edición con `company.update`. `get_company` devuelve un objeto `jsonb` con los datos de la empresa, el representante local, los tributos, los parámetros regionales y las fechas. La jerarquía se consulta con sus propios permisos.

```sql
SELECT public.get_company($1, $2, $3);
SELECT public.update_company($1, $2, $3, '{"main_address":"Av. Central","timezone":"Pacific/Galapagos"}');
SELECT public.update_company($1, $2, $3, jsonb_build_object('representative_id', $4::uuid));
```

- Se pueden modificar `business_name`, `trade_name`, `main_address`, `email`, `timezone`, `representative_id` y los [nueve campos tributarios](company-setup.md). El régimen se indica con `tax_regime_code`. Se conserva la compatibilidad entre tipo y régimen. Al desactivar una condición se limpia su número de resolución o calificación.
- La nueva ficha del representante debe ser una persona natural activa e identificada de la misma empresa con nombre y apellido. El cambio conserva cuentas, vínculos y perfiles. La dirección de matriz y el correo de acceso también se mantienen independientes.
- El RUC, el estado de aprobación, la jerarquía, el ambiente, la moneda, el idioma y el cierre de configuración quedan fuera de la edición. Los campos omitidos conservan su valor. Se admite `null` en datos opcionales.
- Un cambio efectivo devuelve `UPDATE` y añade un evento a [company_audit](../tables/30-create-table-company-audit.sql) con los valores anteriores y nuevos de los campos modificados. `NOOP` conserva fechas e historial. Un error revierte la operación completa.
