# Contexto de la aplicación ERP

Nicole usa PostgreSQL 18 o posterior. La aplicación accede mediante los servicios definidos en la [guía de seguridad](../../security/README.md). El [contexto del backend](BACKEND_DATABASE_CONTEXT.md) resume las funciones y sus permisos.

## Flujo de acceso

1. El representante [registra la empresa](../../postgresql/README.md) con su cuenta y recibe el perfil inicial `ADMIN`. La verificación del correo y la [aprobación por plataforma](../../postgresql/platform.md) son independientes.
2. Al [iniciar sesión](../../postgresql/authentication.md), la cuenta puede entrar al espacio personal o seleccionar un par autorizado de empresa y perfil. Mantén una sola sesión activa por cuenta. Al cambiar de contexto sustituye la credencial anterior.
3. Usa `get_session_context` para obtener el ámbito, los pendientes y los permisos efectivos. Atiende primero `must_update`. El espacio `PERSONAL` carece de permisos de empresa.
4. Si `requires_setup` está activo, habilita la [configuración inicial](../../postgresql/company-setup.md) únicamente con `company.setup`. Al finalizar, actualiza el contexto.
5. Para incorporar a otra persona, usa [invitaciones](../../postgresql/corporate.md). Una cuenta puede tener perfiles en varias empresas. Cada empresa controla sus propios vínculos y sus personas.

## Operaciones del ERP

El backend obtiene los identificadores del actor, la empresa y el perfil desde la sesión. Consulta los [catálogos, miembros, perfiles, permisos y datos de empresa](../../postgresql/management.md) usando el grupo correspondiente. La pantalla muestra las acciones del perfil activo y la base revalida cada operación.

La [gestión de clientes](../../postgresql/README.md) solo utiliza documentos y contactos de la empresa elegida. El mismo número de documento puede corresponder a una ficha diferente en otra empresa. Una corrección local conserva los datos de acceso de la cuenta global.
