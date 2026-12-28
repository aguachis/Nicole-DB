# Empresa, sucursales y puntos de emisión

`Company` representa a la empresa que opera el ERP. Las organizaciones compradoras se registran como `Person` de tipo `J` o `P` y se vinculan a la empresa operadora mediante [Client](client.md).

Una empresa requiere una razón social y un RUC único de 13 dígitos en `company.identification`. Puede tener un representante legal y una empresa matriz. La clave foránea exige que la matriz exista, el `CHECK` impide la autorreferencia y el trigger `check_company_hierarchy` rechaza ciclos indirectos. [Tabla de empresas](../../../tables/04-create-table-company.sql) · [Jerarquía de empresas](../../../postgresql/07-company-hierarchy.sql)

Las operaciones sobre clientes usan la empresa activa de la sesión. Cada empresa controla sus propios contactos, dirección de facturación y condiciones comerciales. La identidad se comparte en el [maestro global](global-tax-identity-registry.md).

## Sucursales y puntos de emisión

- Cada `CompanyBranch` pertenece a una empresa. Su `EstablishmentCode` es obligatorio, no admite blancos y es único dentro de esa empresa. [DDL de CompanyBranch](../../../tables/05-create-table-company-branch.sql)
- Cada `CompanyEmissionPoint` identifica el punto desde el que se emiten documentos. Pertenece a una sucursal y su `EmissionPointCode` es obligatorio, no admite blancos y es único dentro de ella. [DDL de CompanyEmissionPoint](../../../tables/06-create-table-company-emission-point.sql)
