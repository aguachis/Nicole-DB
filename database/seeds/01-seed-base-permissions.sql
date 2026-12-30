-- PostgreSQL. Ejecutar después de 00-seed-base-catalogs.sql.
-- Los permisos del ERP y los de administración de Nicole tienen asignaciones independientes.
BEGIN;
WITH base_permissions (code, name, description) AS (
    VALUES
        ('company.read',      'Consultar empresas',    'Consultar los datos de la empresa'),
        ('company.setup',     'Configurar empresa',    'Consultar, guardar y finalizar la configuración inicial'),
        ('company.update',    'Actualizar empresa',    'Modificar los datos de la empresa'),
        ('company.hierarchy.read',   'Consultar jerarquía', 'Consultar relaciones corporativas autorizadas'),
        ('company.hierarchy.manage', 'Gestionar jerarquía', 'Vincular, cambiar o desvincular la empresa matriz'),
        ('company.access.assign',    'Vincular usuario', 'Dar acceso a una cuenta verificada en la empresa'),
        ('company.access.revoke',    'Revocar acceso', 'Retirar el acceso de una cuenta a la empresa'),

        ('user.read',         'Consultar usuarios',    'Consultar los usuarios de la empresa'),
        ('user.create',       'Crear usuarios',        'Registrar usuarios en la empresa'),
        ('user.update',       'Actualizar usuarios',   'Modificar los datos de los usuarios'),
        ('user.deactivate',   'Desactivar usuarios',   'Desactivar usuarios sin eliminarlos'),

        ('profile.read',      'Consultar perfiles',    'Consultar perfiles y sus asignaciones a usuarios'),
        ('profile.create',    'Crear perfiles',        'Crear perfiles de la empresa'),
        ('profile.update',    'Actualizar perfiles',   'Modificar los datos de los perfiles'),
        ('profile.assign',    'Asignar perfiles',      'Asignar perfiles a usuarios de la misma empresa'),
        ('profile.revoke',    'Revocar perfiles',      'Retirar la asignación de un perfil a un usuario'),
        ('profile.delegation.manage', 'Gestionar delegaciones', 'Administrar la matriz de perfiles que cada perfil puede ofrecer o asignar'),

        ('permission.read',   'Consultar permisos',    'Consultar el catálogo de permisos'),
        ('permission.assign', 'Asignar permisos',      'Gestionar los permisos asignados a un perfil'),

        ('person.update',     'Actualizar personas',   'Corregir los datos locales de una persona en la empresa'),

        ('client.read',       'Consultar clientes',    'Consultar los clientes de la empresa'),
        ('client.create',     'Crear clientes',        'Resolver la identificación y registrar clientes en la empresa'),
        ('client.update',     'Actualizar clientes',   'Modificar los datos comerciales del cliente en la empresa'),
        ('client.deactivate', 'Desactivar clientes',   'Desactivar clientes sin eliminarlos'),
        ('client.reactivate', 'Reactivar clientes',    'Reactivar la relación comercial con un cliente inactivo')
)
INSERT INTO public.permission (code, name, description, module_code, created_by)
SELECT code, name, description, split_part(code, '.', 1), 'base.seed'
FROM base_permissions
-- Conservar también los permisos inactivos y las personalizaciones existentes.
ON CONFLICT (code) DO NOTHING;

-- Nunca asignar el rol a una cuenta como parte de la instalación o del registro.
INSERT INTO public.platform_role (role_code, name)
VALUES ('SUPERADMIN', 'Superadministrador de Nicole')
ON CONFLICT (role_code) DO NOTHING;

INSERT INTO public.platform_permission (permission_code, name) VALUES
    ('platform.company.list', 'Listar empresas registradas'),
    ('platform.company.approve', 'Desbloquear el registro de una empresa')
ON CONFLICT (permission_code) DO NOTHING;

INSERT INTO public.platform_role_permission (role_code, permission_code) VALUES
    ('SUPERADMIN', 'platform.company.list'),
    ('SUPERADMIN', 'platform.company.approve')
ON CONFLICT (role_code, permission_code) DO NOTHING;
COMMIT;
