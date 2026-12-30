-- Solo para una base dedicada a Nicole, después de 00-create-roles.sql y 18-company.sql.
-- Ejecutar como propietario de la base y de los objetos, sin CREATEROLE.
BEGIN;
SET LOCAL search_path = pg_catalog, pg_temp;

DO $grants$
DECLARE
    db_name text := current_database();
BEGIN
    IF db_name IN ('postgres', 'template0', 'template1')
       OR NOT EXISTS (SELECT FROM pg_database WHERE datname = db_name AND datdba = current_user::regrole)
       OR NOT EXISTS (SELECT FROM pg_class WHERE oid = 'public.app_user'::regclass AND relowner = current_user::regrole)
    THEN
        RAISE EXCEPTION 'Se requiere la base de Nicole y su propietario';
    END IF;
    IF (SELECT count(*) FROM pg_roles r
        WHERE r.rolname IN ('nicole_api', 'nicole_auth', 'nicole_registration')
          AND shobj_description(r.oid, 'pg_authid') = 'Nicole DB - grupo de servicio'
          AND NOT (r.rolcanlogin OR r.rolsuper OR r.rolcreatedb OR r.rolcreaterole OR r.rolreplication OR r.rolbypassrls)
          AND NOT EXISTS (SELECT FROM pg_auth_members m WHERE m.member = r.oid)) <> 3 THEN
        RAISE EXCEPTION 'Revisar los tres grupos de 00-create-roles.sql';
    END IF;

    EXECUTE format('REVOKE ALL ON DATABASE %I FROM PUBLIC, nicole_api, nicole_auth, nicole_registration', db_name);
    EXECUTE format('GRANT CONNECT ON DATABASE %I TO nicole_api, nicole_auth, nicole_registration', db_name);
END;
$grants$;

-- Restablecer el mínimo al repetir el script. No hay acceso directo a datos ni a auxiliares.
REVOKE ALL ON SCHEMA public, nicole_private FROM PUBLIC, nicole_api, nicole_auth, nicole_registration;
GRANT USAGE ON SCHEMA public TO nicole_api, nicole_auth, nicole_registration;
REVOKE ALL ON ALL TABLES IN SCHEMA public, nicole_private FROM PUBLIC, nicole_api, nicole_auth, nicole_registration;
REVOKE ALL ON ALL SEQUENCES IN SCHEMA public, nicole_private FROM PUBLIC, nicole_api, nicole_auth, nicole_registration;
REVOKE ALL ON ALL ROUTINES IN SCHEMA public, nicole_private FROM PUBLIC, nicole_api, nicole_auth, nicole_registration;
ALTER DEFAULT PRIVILEGES REVOKE EXECUTE ON ROUTINES FROM PUBLIC;

-- Las funciones de Nicole no tienen sobrecargas. Si se añade una, exigir la firma explícita.
GRANT EXECUTE ON FUNCTION
    public.register_company, public.register_company_for_user, public.list_public_catalog
TO nicole_registration;

GRANT EXECUTE ON FUNCTION
    public.get_login_credentials, public.finish_login, public.list_session_profiles,
    public.open_session, public.validate_session, public.logout_session,
    public.get_session_context, public.get_session_credentials, public.switch_session, public.confirm_account_data,
    public.request_password_reset, public.reset_password, public.change_password,
    public.request_email_verification, public.verify_email,
    public.list_my_invitations, public.accept_company_invitation, public.reject_company_invitation,
    public.list_my_notifications, public.mark_notification_read, public.list_session_catalog
TO nicole_auth;

GRANT EXECUTE ON FUNCTION
    public.has_effective_permission,
    public.list_registered_companies, public.approve_company,
    public.get_company_setup, public.save_company_setup, public.complete_company_setup,
    public.validate_identification, public.resolve_person, public.add_person_identification,
    public.update_person,
    public.create_client, public.update_client, public.deactivate_client, public.reactivate_client,
    public.list_company_branches, public.revoke_company_access,
    public.set_company_access_blocked, public.set_company_parent, public.get_company_hierarchy,
    public.set_profile_delegation, public.list_profile_delegations,
    public.assign_user_profile, public.revoke_user_profile,
    public.create_company_invitation, public.resend_company_invitation,
    public.cancel_company_invitation, public.list_company_invitations,
    public.list_clients, public.get_client, public.list_company_members, public.get_company_member,
    public.list_profiles, public.get_profile, public.list_permissions,
    public.create_profile, public.update_profile, public.set_profile_permission,
    public.get_company, public.update_company
TO nicole_api;
COMMIT;
