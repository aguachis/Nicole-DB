-- Solo desde pruebas desechables. El administrador no tiene empresa ni perfil local.
SET LOCAL nicole_test.platform_fixture = 'enabled';
DO $platform_fixture$
DECLARE
    admin_id uuid;
BEGIN
    IF current_setting('nicole_test.platform_fixture', true) IS DISTINCT FROM 'enabled'
       OR current_database() IN ('nicole_db', 'postgres', 'template0', 'template1') THEN
        RAISE EXCEPTION 'Ejecutar dentro de una transacción de prueba en una base desechable';
    END IF;
    INSERT INTO public.app_user (first_name, last_name, email, email_verified_at, password_hash, created_by)
    VALUES ('Admin', 'Prueba', 'platform@example.test', clock_timestamp(), 'fixture', 'test')
    RETURNING user_id INTO admin_id;
    INSERT INTO public.user_platform_role (user_id, role_code) VALUES (admin_id, 'SUPERADMIN');
    INSERT INTO public.user_session (user_id, session_scope, token_hash, expires_at)
    VALUES (admin_id, 'PERSONAL', sha256('platform-fixture'), statement_timestamp() + interval '1 hour');
END;
$platform_fixture$;
