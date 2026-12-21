# Catálogo de tipos de persona

Cada `Person` requiere un `PersonType`. El catálogo admite tres códigos.

| Código | Clasificación | Aplicabilidad del tipo de identificación |
| --- | --- | --- |
| `N` | Persona natural | `AllowsNaturalPerson` |
| `J` | Persona jurídica | `AllowsLegalEntity` |
| `P` | Persona pública | `AllowsLegalEntity` |

La semilla de catálogos agrega los tres tipos. El catálogo `PERSON_TYPE` muestra por defecto los tipos con `Status = 'A'`.

[DDL de PersonType](../../../tables/02-create-table-person-type.sql) · [Semilla de catálogos](../../../seeds/00-seed-base-catalogs.sql) · [Política de identificaciones](identification-type.md)
