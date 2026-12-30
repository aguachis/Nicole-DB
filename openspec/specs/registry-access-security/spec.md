# registry-access-security Specification

## Purpose

Proteger la resolución de identificaciones en la empresa activa y limitar la información externa utilizada durante el alta de clientes.

## Requirements

### Requirement: Resolución local antes del alta

El sistema MUST comprobar `client.create` para el usuario, la empresa y el perfil activos antes de resolver un documento. La normalización quita espacios, guiones y puntos y convierte las letras a mayúsculas.

#### Scenario: La autorización se retiró

- **WHEN** el perfil activo pierde el permiso de creación
- **THEN** `resolve_person` deniega la consulta con `N3001` aunque otro perfil del usuario conserve ese permiso

#### Scenario: Un documento solo existe en otra empresa

- **WHEN** el operador autorizado busca en su empresa una cédula o RUC sin coincidencias locales
- **THEN** la consulta devuelve cero filas y mantiene reservados los datos de las otras empresas

### Requirement: Validación según el catálogo

PostgreSQL MUST validar el código de tipo, su estado, longitud, formato y compatibilidad con la persona antes de guardar un documento.

#### Scenario: Identificación inválida

- **WHEN** el tipo es desconocido, inactivo o incompatible con los datos recibidos
- **THEN** la operación falla sin dejar altas parciales
- **AND** las personas jurídicas y públicas usan la regla `allows_legal_entity`

### Requirement: Consulta externa a cargo del backend

El backend MUST limitar la consulta externa al documento solicitado cuando no hay una coincidencia local. Las funciones de PostgreSQL no hacen solicitudes de red ni almacenan credenciales o respuestas completas del proveedor.

#### Scenario: El proveedor no ofrece información

- **WHEN** el backend no obtiene datos válidos para el documento
- **THEN** se puede continuar con captura manual sin omitir las mismas validaciones locales
