# Tipos de identificación

La [semilla](../../../seeds/00-seed-base-catalogs.sql) define `RUC`, `CEDULA`, `PASAPORTE`, `CONSUMIDOR_FINAL` e `IDENTIFICACION_EXTERIOR`. La tabla [identification_type](../../../tables/01-create-table-identification-type.sql) distingue el código funcional `code` de la clave `identification_type_id` usada por las referencias.

En el [catálogo público](../../../postgresql/management.md#catálogos), `IDENTIFICATION` ofrece los tipos aplicables a personas naturales excepto `CONSUMIDOR_FINAL`. Por ejemplo, para una cédula se muestra la etiqueta, se conserva el identificador `05` y se envía `CEDULA` como `p_type_code` en el [registro](../../../postgresql/README.md).

La función [validate_identification](../../../postgresql/02-identification.sql) normaliza el documento, valida el estado activo, la longitud y el formato. Tanto el valor recibido como el normalizado admiten hasta 20 caracteres. El tipo de [persona](person-type.md) determina la aplicabilidad mediante `allows_natural_person` para `N` y `allows_legal_entity` para `J` y `P`.

Los documentos históricos de tipos inactivos se conservan. Elegir una identificación para facturación requiere `status = 'A'` e `is_billing_allowed = true`.
