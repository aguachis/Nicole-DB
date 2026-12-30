# Configuración inicial de una empresa

Tras el [desbloqueo manual](platform.md), el responsable puede configurar la empresa registrada con matriz, punto de emisión, representante local y administrador inicial. La [sesión empresarial](authentication.md) indica `requires_setup` mientras `company.setup_completed_at` sea nulo. Los datos y el borrador pertenecen a la empresa. Cambiar de perfil, cerrar o entrar desde otra cuenta autorizada permite retomar el último guardado.

## Qué permite cada estado

| Estado | Aplicación y autorización |
| --- | --- |
| `must_update = true` | Mostrar primero la confirmación de datos personales. Se mantienen las acciones admitidas de cuenta, contraseña y cierre. Los permisos empresariales están vacíos. |
| `PERSONAL` | Mantener las acciones de cuenta y el selector. Sin formulario ni operaciones de empresa. |
| `COMPANY` pendiente | Consultar, guardar y finalizar solo con `company.setup`. El registro lo asigna a `ADMIN`. Sin él, informar del pendiente y permitir cambiar de contexto. `company.update` por sí solo es insuficiente. |
| `COMPANY` configurada | Se cierra el formulario para todos los responsables. Volver a consultar el contexto. Solo cuentan los permisos efectivos del perfil elegido y desaparece `company.setup`. |

Mientras la empresa esté pendiente, el frontend oculta clientes, invitaciones salientes, perfiles, permisos, otras sucursales, inventario, facturación y contabilidad. El backend rechaza esas operaciones aunque se invoquen directamente. PostgreSQL filtra los permisos efectivos por empresa, tanto en el contexto como en las funciones de negocio. Tras la confirmación personal se mantienen la gestión de cuenta, contraseña, registro de otra empresa, cambio de contexto y cierre. Las invitaciones recibidas se atenderán desde el espacio personal cuando exista ese flujo.

## Contrato de PostgreSQL

Usar [`nicole_api`](../security/01-service-grants.sql) con parámetros. El backend obtiene `$1` (usuario), `$2` (empresa) y `$3` (perfil) de la sesión validada. Antes de escribir comprueba que el contexto de la pantalla siga siendo el mismo. Las [funciones](12-company-setup.sql) vuelven a autorizar la operación. Los tres UUID y las acreditaciones quedan fuera de los datos editables.

```sql
SELECT public.get_company_setup($1, $2, $3);
SELECT public.save_company_setup($1, $2, $3, $4::jsonb);
SELECT public.complete_company_setup($1, $2, $3, $4::jsonb, $5, $6);
```

La consulta devuelve un objeto `jsonb`. Mostrar el RUC `identification`, la moneda `currency` (`USD`) y el idioma `language_code` (`es`) como valores de solo lectura. Usar `form` para precargar los campos editables. Los selectores comparten los catálogos activos de la respuesta.

- En `tax_options` agrupar por `taxpayer_type_id` y mostrar solo los regímenes de ese tipo. Ambos admiten `GENERAL` y `RIMPE_EM`. Solo `N` admite `RIMPE_NP` y solo `S` admite `SIMPLIFIED`. Al cambiar de tipo, limpiar un régimen incompatible mediante `tax_regime_code: null`.
- En `locations` filtrar por `province_code` antes de elegir `canton_code`. Si cambia la provincia, enviar un cantón compatible o limpiarlo. La provincia sin cantón puede quedar en el borrador. Al elegir cantón, la base obtiene la provincia del catálogo.
- En `identification_types` elegir un tipo apto para persona natural. Se excluye consumidor final.

`$4` es un objeto de cambios sobre el último guardado. Omitir una clave conserva su valor. Enviar `null` permite limpiar un dato opcional o una respuesta pendiente. Se rechazan campos desconocidos, texto en blanco, indicadores distintos de booleanos JSON y selecciones incompatibles. Razón social, zona y códigos de emisión ya vienen informados y deben conservar valores válidos. Cada guardado manual devuelve `DRAFT` sin completar la empresa. Para finalizar el último borrador sin nuevos cambios, usar `{}`.

| Sección de `form` | Reglas de finalización |
| --- | --- |
| Empresa | `business_name`, `email` y `main_address` obligatorios. `trade_name` opcional. `timezone` admite `America/Guayaquil` o `Pacific/Galapagos`. El correo empresarial empieza con el de acceso y se edita por separado. |
| Representante | `replace_representative` comienza en `false`. Confirmar `representative_type_code`, `representative_identification`, `representative_first_name`, `representative_last_name` y, si lo hay, `representative_middle_name`. |
| Tributación | `taxpayer_type_id` y `tax_regime_code` compatibles. Responder expresamente a `is_accounting_required`, `is_special_taxpayer`, `is_withholding_agent` e `is_qualified_artisan`. Los cuatro comienzan sin respuesta. |
| Números condicionales | Al responder sí, exigir respectivamente `special_taxpayer_resolution`, `withholding_agent_resolution` y `artisan_qualification`. En cada caso ocultar el número ante una respuesta negativa. La base limpia el número si el indicador deja de ser afirmativo. |
| Matriz y punto | `branch_name`, `branch_phone`, `branch_email`, `province_code`, `canton_code` y `emission_point_name` obligatorios. La matriz empieza con el correo empresarial. `establishment_code` y `emission_point_code` empiezan en `001`. Enviar cadenas de tres dígitos, únicas en la empresa y en el establecimiento respectivamente. |

Para confirmar al titular con su documento local, omitir `$5` y `$6` o enviar ambos nulos. Para completar el primer documento del titular o designar otra persona, el servidor debe acreditar la identidad y representación para esa empresa y pasar por separado el tipo y número acreditados. El backend nunca debe copiar esos parámetros del formulario ni inferir autorización del correo verificado o de una consulta por RUC. Hasta definir el procedimiento de acreditación, mantener bloqueados en la aplicación los casos que la requieran. La comparación de PostgreSQL solo comprueba que el documento coincida con lo que acredita el servicio.

Al designar otro representante, enviar `replace_representative: true` y sus datos completos, incluido un segundo nombre nulo si corresponde. La propuesta se conserva sin modificar la ficha durante el borrador. Al finalizar, se reutiliza la ficha compatible de esa empresa o se crea una nueva. Una discrepancia requiere revisión. La designación conserva al administrador y no concede acceso.

## Ejemplo con el titular inicial ya identificado

Guardar manualmente una dirección y una selección tributaria con este valor de `$4`.

```json
{"main_address":"Av. Central 123","taxpayer_type_id":"N","tax_regime_code":"GENERAL"}
```

Finalizar con los contactos y códigos precargados, el resto de los campos y sin acreditación adicional.

```json
{
  "province_code": "01", "canton_code": "0101", "branch_phone": "012345678",
  "is_accounting_required": false, "is_special_taxpayer": false,
  "is_withholding_agent": true, "withholding_agent_resolution": "001-A",
  "is_qualified_artisan": false
}
```

Confirmar la transacción antes de comunicar `COMPLETED`. La operación registra `setup_completed_by` y `setup_completed_at`, descarta los datos transitorios y copia una sola vez la dirección de hasta 500 caracteres a la matriz activa identificada por `is_main`. Las direcciones quedan independientes. No se solicitan secuenciales, firma, certificado ni ambiente de emisión. El mantenimiento posterior requerirá `company.update`, las autorizaciones específicas y auditoría. Las funciones iniciales no ofrecen esa edición.

Ante un error, revertir la transacción y conservar el último borrador confirmado. Distinguir `N3001` por contexto, permiso o formulario cerrado, `N4002` por identidad o acreditación, `N4003` por referencias incompatibles, `N2002` por catálogo no disponible y las [validaciones de entrada](README.md#acceso-y-errores). Consultar los [casos ejecutables](../tests/company-setup.sql) y las [restricciones tributarias](../tests/schema-integrity.sql).
