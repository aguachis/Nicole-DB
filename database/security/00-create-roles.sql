-- Una vez por clúster, con un administrador que tenga CREATEROLE.
-- Estos grupos no contienen credenciales. Cada servicio tendrá su propio login.
BEGIN;
SET LOCAL search_path = pg_catalog, pg_temp;

DO $roles$
DECLARE
    group_name text;
    marker constant text := 'Nicole DB - grupo de servicio';
BEGIN
    FOREACH group_name IN ARRAY ARRAY['nicole_api', 'nicole_auth', 'nicole_registration'] LOOP
        IF NOT EXISTS (SELECT FROM pg_roles WHERE rolname = group_name) THEN
            EXECUTE format('CREATE ROLE %I NOLOGIN NOSUPERUSER NOCREATEDB NOCREATEROLE NOREPLICATION NOBYPASSRLS',
                           group_name);
            EXECUTE format('COMMENT ON ROLE %I IS %L', group_name, marker);
        ELSIF EXISTS (
            SELECT FROM pg_roles r WHERE r.rolname = group_name
            AND (shobj_description(r.oid, 'pg_authid') IS DISTINCT FROM marker
                OR r.rolcanlogin OR r.rolsuper OR r.rolcreatedb OR r.rolcreaterole
                OR r.rolreplication OR r.rolbypassrls
                OR EXISTS (SELECT FROM pg_auth_members m WHERE m.member = r.oid))
        ) THEN
            RAISE EXCEPTION 'El rol % ya existe con otro uso o privilegios incompatibles', group_name;
        END IF;
    END LOOP;
END;
$roles$;
COMMIT;
