-- PostgreSQL. Ejecutar después de 00-seed-base-catalogs.sql.
-- El catálogo es global. Las asignaciones a perfiles se gestionan por empresa.
WITH base_permissions (code, name, description) AS (
    VALUES
        ('company.read',      'Consultar empresas',    'Consultar los datos de la empresa'),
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

        ('permission.read',   'Consultar permisos',    'Consultar el catálogo de permisos'),
        ('permission.assign', 'Asignar permisos',      'Gestionar los permisos asignados a un perfil'),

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
