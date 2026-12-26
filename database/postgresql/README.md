# Registro de personas y clientes en PostgreSQL

Una persona se registra una sola vez en `person`. Cada documento va en `person_identification`. Una empresa que trabaja con esa persona crea su propia fila en `client`. Dos empresas pueden compartir la identidad y tener distintos teléfonos, direcciones, correos, crédito o documentos de facturación.

Antes de usar las funciones, sigue el [orden de instalación](../README-bootstrap.md#funciones-de-postgresql). Los ejemplos usan parámetros posicionales del controlador PostgreSQL. La [prueba ejecutable](../tests/person-client.sql) muestra llamadas con datos ficticios.

## 1. Crear la primera empresa y su administrador

```sql
SELECT * FROM public.register_company(
    p_company_identification => $1, p_business_name => $2,
    p_email => $3, p_password_hash => $4,
    p_type_code => $5, p_identification => $6,
    p_first_name => $7, p_last_name => $8
);
```

El backend calcula el hash antes de llamar a la función. Los parámetros `$5` y `$6` identifican a la persona natural que será representante y administradora. El identificador de la empresa se normaliza por separado y debe ser único. Los códigos de la matriz y del punto de emisión son `001` por defecto.

La función devuelve `company_id`, `company_branch_id`, `company_emission_point_id`, `person_id`, `user_id` y `profile_id`. El perfil inicial `ADMIN` recibe únicamente los permisos activos de la lista de 18 códigos. La asignación al usuario se registra en `user_profile_audit`. Si falta un código, se repite el correo o falla una escritura, PostgreSQL revierte el registro completo.

La cuenta se vincula a la empresa en `user_company`. Para reutilizar una cuenta autenticada, consultar los perfiles disponibles o vincular empresas, sigue la [guía de acceso y jerarquía](corporate.md).

Para crear una cuenta nueva llama a [`public.create_user`](04-registration.sql) con los tres identificadores de sesión, el perfil que recibirá el usuario, correo, hash y documento. Requiere `user.create` y `profile.assign`. Registro, usuarios y clientes comparten [`nicole_private.resolve_or_create_person`](03-person.sql). Un documento existente reutiliza la persona y conserva los datos globales.

## 2. Resolver la identidad antes de registrar al cliente

El backend debe tomar `$1` (usuario), `$2` (empresa) y `$3` (perfil activo) de la sesión autenticada. Estas funciones confían en que el backend ya verificó la sesión. [`has_effective_permission`](01-authorization.sql) comprueba los estados, el bloqueo del usuario, las asignaciones y el permiso exclusivamente para ese perfil.

```sql
SELECT * FROM public.resolve_person($1, $2, $3, 'CEDULA', '110-000-0000');
```

Se requiere `client.create`. La búsqueda exacta devuelve los identificadores, tipo de persona, nombres, documento y si admite facturación. Si devuelve cero filas, solicita los datos de alta. Los contactos y condiciones comerciales de otras empresas quedan fuera del resultado.

[`validate_identification`](02-identification.sql) usa el código del catálogo, convierte a mayúsculas y elimina espacios, puntos y guiones. Valida vigencia, formato, longitud y compatibilidad con la clase de persona. La validación se limita al formato y al catálogo. El cálculo del dígito verificador y la consulta a fuentes externas quedan fuera de esta implementación.

## 3. Crear el cliente

Con una persona existente, usa `person_id` y el `person_identification_id` elegido para facturación. Para los ejemplos de alta, `$4`, `$5` y `$6` son dirección de facturación, teléfono y correo de la empresa para este cliente.

```sql
SELECT * FROM public.create_client(
    $1, $2, $3, $4, $5, $6,
    p_person_id => $7, p_default_billing_identification_id => $8
);
```

Si la identidad es nueva, envía el documento y los datos personales confirmados. En este caso `$7` y `$8` representan el nombre y el apellido.

```sql
SELECT * FROM public.create_client(
    $1, $2, $3, $4, $5, $6,
    p_type_code => 'CEDULA', p_identification => '1100000000',
    p_person_type => 'N', p_first_name => $7, p_last_name => $8,
    p_credit_limit => 1200, p_payment_term_days => 30
);
```

- Para una persona natural (`N`), se forma el nombre legal con el nombre, segundo nombre opcional y apellido si se omite `p_legal_name`. Las personas jurídicas (`J`), públicas (`P`) y el caso de consumidor final requieren `p_legal_name`.
- `p_person_phone` es el teléfono global opcional de una persona nueva. `p_phone` es obligatorio para la relación comercial de cada empresa.
- La operación devuelve `client_id`, `person_id` y `default_billing_identification_id`. Si dos empresas crean simultáneamente el mismo documento en `READ COMMITTED`, comparten la persona. Un segundo cliente de la misma empresa para esa persona produce `N4001`, incluso si está inactivo.

## 4. Vincular otro documento

Si la cédula de una persona natural coincide con los diez primeros dígitos de un RUC de otra persona natural, el alta se detiene con `N4002`. La coincidencia es una señal para revisar la titularidad. Para continuar, identifica a la persona por un documento ya registrado y verifica ambos documentos fuera de la base.

```sql
SELECT public.add_person_identification(
    $1, $2, $3, $4, 'CEDULA', '1100000000', 'RUC', '1100000000001', $5
);
```

`$4` es el UUID de la persona. El backend establece `$5` en verdadero solo después de verificar la titularidad. La base comprueba `client.create`, el documento conocido y la disponibilidad del nuevo. El indicador por sí solo no acredita identidad. La función devuelve el ID del documento secundario y conserva el principal. Repetir el vínculo devuelve el mismo ID. Se rechaza reasignar documentos de otra persona. `CONSUMIDOR_FINAL` queda excluido de los vínculos personales y del alta de usuarios.

## 5. Mantener la relación comercial

En las siguientes llamadas `$4` identifica al cliente de la empresa activa. Las funciones [de clientes](05-client.sql) devuelven la acción realizada o `NOOP` si no hay cambios.

```sql
SELECT public.update_client($1, $2, $3, $4, '{"phone":"0999999999","remarks":null}'::jsonb);
SELECT public.deactivate_client($1, $2, $3, $4);
SELECT public.reactivate_client($1, $2, $3, $4);
```

| Permiso | Efecto |
| --- | --- |
| `client.update` | Admite cambios en `billing_address`, `phone`, `email`, `credit_limit`, `payment_term_days`, `accounts_receivable`, `remarks` y `default_billing_identification_id`. Los campos omitidos se conservan y un valor nulo explícito limpia un dato opcional. |
| `client.deactivate` | Cambia el estado a `I` y conserva los datos comerciales. |
| `client.reactivate` | Recupera el mismo cliente con estado `A`. La persona debe estar activa y su documento debe ser válido para facturación. |

Si el tipo de documento deja de admitir facturación, se puede editar el contacto y desactivar el cliente. Para reactivarlo, primero se puede cambiar su identificación de facturación por otra vigente de la misma persona mediante `update_client`.

## Acceso y errores

El propietario instala las funciones. Se retira `EXECUTE` a `PUBLIC` y se reserva `nicole_private` para la implementación. Concede al backend de confianza solo la ejecución de las funciones que necesite. Restringe `register_company` y `register_company_for_user` al servicio de registro y `list_session_profiles` al servicio de autenticación. Evita dar acceso directo a tablas o exponer las credenciales del propietario a la aplicación.

| SQLSTATE | Significado |
| --- | --- |
| `N1001`, `N1002` | Entrada inválida o código de documento desconocido, respectivamente. |
| `N2001`, `N2002` | Cliente ausente en esa empresa o persona o tipo de identificación inactivo. |
| `N3001` | El permiso no está vigente para el usuario, empresa y perfil indicados. |
| `N4001` | Cliente duplicado o documento de otra persona. |
| `N4002` | Posible coincidencia de identidad o falta de confirmación. |
| `N4003` | Referencia incompatible, documento no facturable, perfil inválido, ciclo de empresas o catálogo inicial incompleto. |

Se conservan los errores nativos de PostgreSQL, por ejemplo `23505` por correo o identificación de empresa duplicados y `23514` por crédito negativo. Si varias llamadas forman una sola operación, agrúpalas en una transacción.

## Pruebas

Prepara una base desechable con las tablas, las semillas y los siete archivos de funciones. Con el propietario ejecuta desde la raíz del repositorio los siguientes comandos, adaptando la conexión a tu base de pruebas.

```powershell
psql -X -v ON_ERROR_STOP=1 -h 127.0.0.1 -p 5433 -U nicole_owner -d nicole_pruebas -f database/tests/person-client.sql
psql -X -v ON_ERROR_STOP=1 -h 127.0.0.1 -p 5433 -U nicole_owner -d nicole_pruebas -f database/tests/corporate.sql
```

Ambas pruebas terminan con `ROLLBACK`. Las secuencias pueden avanzar aunque se reviertan las filas. Comprueban personas, clientes, registro individual, sesiones con varias empresas, autorizaciones, bloqueos, revocaciones, jerarquías y auditoría.

Para verificar la migración usa **otra base desechable con el esquema anterior de 15 tablas**, sus semillas y funciones. [migrate-corporate.sql](../tests/migrate-corporate.sql) crea datos ficticios, ejecuta la migración y comprueba las asignaciones e historial previos. Esta prueba confirma cambios en su base de destino.

```powershell
psql -X -v ON_ERROR_STOP=1 -h 127.0.0.1 -p 5433 -U nicole_owner -d nicole_pruebas_legacy -f database/tests/migrate-corporate.sql
```
