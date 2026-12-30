# Empresa, sucursales y puntos de emisión

La tabla `company` representa a la empresa que opera el ERP. Las organizaciones compradoras se registran como `person` de tipo `J` o `P` y se vinculan a la empresa operadora mediante [client](client.md).

Una empresa requiere una razón social y un RUC único de 13 dígitos en `company.identification`. Puede tener un representante legal y una empresa matriz. La clave foránea exige que la matriz exista, el `CHECK` impide la autorreferencia y el trigger `check_company_hierarchy` rechaza ciclos indirectos. [Tabla de empresas](../../../tables/04-create-table-company.sql) · [Jerarquía de empresas](../../../postgresql/07-company-hierarchy.sql)

Las operaciones sobre clientes usan la empresa activa de la sesión. Cada empresa controla sus propios contactos, dirección de facturación y condiciones comerciales. El representante y cada cliente deben referenciar una [persona de esa empresa](person.md). La jerarquía corporativa no comparte personas.

La [consulta de contexto](../../../postgresql/authentication.md#4-comprobar-cada-solicitud-y-cerrar-sesión) calcula `requires_setup` por empresa a partir de `company.setup_completed_at`. El registro deja la fecha nula. La [configuración inicial](../../../postgresql/company-setup.md) exige `company.setup`. Al finalizar se registran la fecha y el vínculo local de `setup_completed_by` y se copia la dirección a la matriz.

## Datos tributarios

La [semilla](../../../seeds/00-seed-base-catalogs.sql) admite `GENERAL` y `RIMPE_EM` para persona natural (`N`) y sociedad (`S`). Solo `N` admite `RIMPE_NP` y solo `S` admite `SIMPLIFIED`. El tipo de contribuyente es independiente de `person_type`. La empresa referencia el par de `taxpayer_type_regime`. Si el borrador solo contiene una selección, la FK individual comprueba que exista.

Al finalizar se exigen ambas selecciones e indicadores explícitos para obligación contable, contribuyente especial, agente de retención y artesano calificado. Los cuatro empiezan en `NULL`. Cada una de las tres últimas respuestas afirmativas requiere su propio número no vacío. Con respuesta negativa o pendiente el número debe ser `NULL`.

## Sucursales y puntos de emisión

El [registro de empresas](../../../postgresql/04-registration.sql) marca el primer establecimiento con `company_branch.is_main = true`. Las demás sucursales reciben `false` por defecto. El índice único parcial `ux_company_branch_one_main` impide marcar dos matrices en la misma empresa.

Para cambiar la matriz, desmarca la actual y marca la nueva dentro de la misma transacción. Al confirmar, la empresa debe conservar una matriz activa. Cambiar el nombre o el código de un establecimiento conserva su condición de matriz.

- Cada sucursal de `company_branch` pertenece a una empresa. Su `establishment_code` requiere tres dígitos y es único dentro de esa empresa. [DDL de company_branch](../../../tables/05-create-table-company-branch.sql)
- Cada fila de `company_emission_point` identifica el punto desde el que se emiten documentos. Pertenece a una sucursal y su `emission_point_code` requiere tres dígitos y es único dentro de ella. [DDL de company_emission_point](../../../tables/06-create-table-company-emission-point.sql)
