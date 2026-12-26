# Entidad: IdentificationType

La semilla de referencia incluye `RUC`, `CEDULA`, `PASAPORTE`, `CONSUMIDOR_FINAL` e `IDENTIFICACION_EXTERIOR`. Los contratos de backend y UI identifican el tipo por su `Code` único y estable. La base usa `IdentificationTypeId` para las relaciones internas.

Cada tipo configura la longitud mínima y máxima, si requiere solo números, a qué personas aplica y si admite facturación. El máximo es 20 caracteres. La clasificación `N` usa `AllowsNaturalPerson`. Las clasificaciones `J` y `P` usan `AllowsLegalEntity`. Un RUC puede corresponder a una persona natural o a una organización.

`Status = 'A'` habilita las nuevas capturas y resoluciones y es el filtro por defecto del catálogo `IDENTIFICATION`. Las identificaciones almacenadas de un tipo inactivo se conservan como histórico. Elegir una identificación para facturación requiere además `IsBillingAllowed = 1`.

En PostgreSQL, [`public.validate_identification`](../../../postgresql/02-identification.sql) aplica la política del catálogo. Consulta el [flujo de registro](../../../postgresql/README.md) para usarla desde el backend.

En SQL Server, `P_Identification_ValidateInput` centraliza la normalización, la resolución del código y la validación de formato y aplicabilidad para registro, alta de usuarios, resolución de identidades y alta de clientes.

[DDL de IdentificationType](../../../tables/01-create-table-identification-type.sql) · [Validación de identificaciones](../../../procedures/identity/P_Identification_ValidateInput.sql) · [Catálogo de tipos de persona](person-type.md)
