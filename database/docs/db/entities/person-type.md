# Catálogo de tipos de persona

La columna `person.person_type` referencia el catálogo `person_type`. El catálogo admite tres códigos.

| Código | Clasificación | Aplicabilidad del tipo de identificación |
| --- | --- | --- |
| `N` | Persona natural | `allows_natural_person` |
| `J` | Persona jurídica | `allows_legal_entity` |
| `P` | Persona pública | `allows_legal_entity` |

La semilla de catálogos agrega los tres tipos. El catálogo `PERSON_TYPE` muestra por defecto los tipos con `status = 'A'`.

[DDL de person_type](../../../tables/02-create-table-person-type.sql) · [Semilla de catálogos](../../../seeds/00-seed-base-catalogs.sql) · [Política de identificaciones](identification-type.md)
