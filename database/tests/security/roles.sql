-- Usar un administrador de pruebas que pueda asumir los tres grupos en una base desechable.
BEGIN;
SET LOCAL plpgsql.check_asserts = on;
\ir ../fixtures/platform-admin.sql
CREATE ROLE nicole_test_without_access NOLOGIN;

DO $test$
DECLARE
    service name;
    a record;
    command text;
    allowed text[];
    initial_failures bigint;
    credentials record;
    verification bytea := decode(repeat('01',32),'hex');
    selection bytea := decode(repeat('02',32),'hex');
    session_key bytea := decode(repeat('03',32),'hex');
    personal_key bytea := decode(repeat('04',32),'hex');
BEGIN
    ASSERT NOT has_database_privilege('nicole_test_without_access', current_database(), 'CONNECT, TEMP, CREATE');
    ASSERT NOT has_schema_privilege('nicole_test_without_access', 'public', 'CREATE, USAGE');
    ASSERT NOT EXISTS (
        SELECT FROM pg_proc p
        CROSS JOIN LATERAL aclexplode(coalesce(p.proacl, acldefault('f', p.proowner))) acl
        WHERE p.pronamespace IN ('public'::regnamespace, 'nicole_private'::regnamespace)
          AND acl.grantee = 0 AND acl.privilege_type = 'EXECUTE'
    );
    FOREACH service IN ARRAY ARRAY['nicole_api', 'nicole_auth', 'nicole_registration'] LOOP
        ASSERT EXISTS (SELECT FROM pg_roles WHERE rolname = service AND NOT rolcanlogin
            AND NOT rolsuper AND NOT rolcreatedb AND NOT rolcreaterole AND NOT rolbypassrls AND NOT rolreplication);
        ASSERT has_database_privilege(service, current_database(), 'CONNECT');
        ASSERT NOT has_database_privilege(service, current_database(), 'TEMP, CREATE');
        ASSERT has_schema_privilege(service, 'public', 'USAGE');
        ASSERT NOT has_schema_privilege(service, 'public', 'CREATE');
        ASSERT NOT has_schema_privilege(service, 'nicole_private', 'USAGE, CREATE');
        ASSERT NOT EXISTS (
            SELECT FROM pg_class c WHERE c.relnamespace IN ('public'::regnamespace, 'nicole_private'::regnamespace)
            AND c.relkind IN ('r','v','p','m') AND (
                has_table_privilege(service, c.oid, 'SELECT,INSERT,UPDATE,DELETE,TRUNCATE,TRIGGER,REFERENCES,MAINTAIN')
                OR has_any_column_privilege(service, c.oid, 'SELECT,INSERT,UPDATE,REFERENCES')
            )
        );
        ASSERT NOT EXISTS (
            SELECT FROM pg_sequence s JOIN pg_class c ON c.oid = s.seqrelid
            WHERE c.relnamespace = 'public'::regnamespace
            AND has_sequence_privilege(service, s.seqrelid, 'SELECT,UPDATE,USAGE')
        );
        ASSERT NOT EXISTS (
            SELECT FROM pg_proc p WHERE p.pronamespace = 'nicole_private'::regnamespace
            AND has_function_privilege(service, p.oid, 'EXECUTE')
        );
        allowed := CASE service
            WHEN 'nicole_registration' THEN ARRAY['register_company', 'register_company_for_user','list_public_catalog']
            WHEN 'nicole_auth' THEN ARRAY['get_login_credentials', 'finish_login', 'list_session_profiles',
                'get_session_context', 'get_session_credentials', 'switch_session', 'confirm_account_data',
                'open_session', 'validate_session', 'logout_session', 'request_password_reset', 'reset_password',
                'change_password', 'request_email_verification', 'verify_email',
                'list_my_invitations', 'accept_company_invitation', 'reject_company_invitation',
                'list_my_notifications', 'mark_notification_read', 'list_session_catalog']
            WHEN 'nicole_api' THEN ARRAY['has_effective_permission', 'validate_identification',
                'list_registered_companies', 'approve_company',
                'get_company_setup', 'save_company_setup', 'complete_company_setup',
                'resolve_person', 'add_person_identification', 'update_person', 'create_client',
                'update_client', 'deactivate_client', 'reactivate_client', 'list_company_branches',
                'revoke_company_access', 'set_company_access_blocked',
                'set_company_parent', 'get_company_hierarchy',
                'set_profile_delegation', 'list_profile_delegations',
                'assign_user_profile', 'revoke_user_profile',
                'create_company_invitation', 'resend_company_invitation',
                'cancel_company_invitation', 'list_company_invitations',
                'list_clients', 'get_client', 'list_company_members', 'get_company_member',
                'list_profiles', 'get_profile', 'list_permissions',
                'create_profile', 'update_profile', 'set_profile_permission', 'get_company', 'update_company']
        END;
        ASSERT (SELECT count(*) FROM pg_proc p WHERE p.pronamespace = 'public'::regnamespace
            AND has_function_privilege(service, p.oid, 'EXECUTE')) = cardinality(allowed);
        ASSERT NOT EXISTS (
            SELECT FROM pg_proc p WHERE p.pronamespace = 'public'::regnamespace
            AND has_function_privilege(service, p.oid, 'EXECUTE')
            AND (p.proname <> ALL(allowed) OR NOT p.prosecdef
                OR NOT coalesce('search_path=pg_catalog, pg_temp' = ANY(p.proconfig), false))
        );

        EXECUTE format('SET LOCAL ROLE %I', service);
        FOREACH command IN ARRAY ARRAY[
            'SELECT * FROM public.app_user', 'SELECT * FROM nicole_private.active_sessions',
            'INSERT INTO public.user_platform_role (user_id,role_code) VALUES (uuidv7(),''SUPERADMIN'')',
            'DELETE FROM public.company_approval',
            'INSERT INTO public.user_security_audit (operation_code, actor) VALUES (''LOGIN_FAILED'', ''fake'')',
            'UPDATE public.user_profile_audit SET actor = ''fake''',
            'DELETE FROM public.user_company_audit', 'TRUNCATE public.profile_permission_audit',
            'CREATE TABLE public.unexpected (id int)', 'CREATE TEMP TABLE unexpected (id int)'
        ] LOOP
            BEGIN
                EXECUTE command;
                RAISE EXCEPTION 'El grupo % pudo ejecutar %', service, command;
            EXCEPTION WHEN insufficient_privilege THEN NULL;
            END;
        END LOOP;
        RESET ROLE;
    END LOOP;

    SELECT count(*) INTO initial_failures FROM public.user_security_audit WHERE user_id IS NULL;
    SET LOCAL ROLE nicole_registration;
    ASSERT EXISTS (SELECT FROM public.list_public_catalog('IDENTIFICATION') WHERE code = 'CEDULA');
    SELECT * INTO STRICT a FROM public.register_company(
        '0994000000001', 'Roles', 'roles@example.test', 'fixture-hash', 'CEDULA', '1200000094', 'Eva', 'Sol');
    SET CONSTRAINTS company_requires_main_branch IMMEDIATE;
    SET CONSTRAINTS company_requires_main_branch DEFERRED;
    SET LOCAL ROLE nicole_auth;
    ASSERT NOT EXISTS (SELECT FROM public.list_session_profiles(a.user_id));
    ASSERT public.request_email_verification('roles@example.test', verification) = 'roles@example.test';
    ASSERT public.verify_email(verification);
    ASSERT NOT EXISTS (SELECT FROM public.list_session_profiles(a.user_id));
    SET LOCAL ROLE nicole_api;
    ASSERT (SELECT approval_pending FROM public.list_registered_companies(sha256('platform-fixture'))
            WHERE company_id = a.company_id);
    ASSERT public.approve_company(sha256('platform-fixture'), a.company_id) = 'APPROVED';
    SET LOCAL ROLE nicole_auth;
    SELECT * INTO STRICT credentials FROM public.get_login_credentials('roles@example.test');
    ASSERT public.finish_login(a.user_id, credentials.credential_version, true, selection) = 'SELECT_PROFILE';
    ASSERT (SELECT company_id FROM public.list_session_profiles(a.user_id)) = a.company_id;
    ASSERT EXISTS (SELECT FROM public.open_session(selection, a.company_id, a.profile_id, session_key));
    ASSERT (SELECT user_id FROM public.validate_session(session_key)) = a.user_id;
    ASSERT EXISTS (SELECT FROM public.list_session_catalog(session_key, 'PERSON_TYPE'));
    ASSERT (SELECT session_scope = 'COMPANY' AND display_name = 'Eva Sol' AND requires_setup
            FROM public.get_session_context(session_key));
    ASSERT (SELECT user_id = a.user_id AND credential_version = credentials.credential_version
            FROM public.get_session_credentials(session_key));
    ASSERT public.finish_login(NULL, NULL, false, NULL) = 'DENIED';
    SET LOCAL ROLE nicole_api;
    ASSERT NOT public.has_effective_permission(a.user_id, a.company_id, a.profile_id, 'company.read');
    ASSERT public.has_effective_permission(a.user_id, a.company_id, a.profile_id, 'company.setup');
    ASSERT public.get_company_setup(a.user_id, a.company_id, a.profile_id)->>'identification' = '0994000000001';
    ASSERT public.save_company_setup(a.user_id, a.company_id, a.profile_id, '{"trade_name":"Roles"}') = 'DRAFT';
    ASSERT public.complete_company_setup(a.user_id, a.company_id, a.profile_id,
        '{"main_address":"Centro","branch_phone":"01","province_code":"01","canton_code":"0101",
          "taxpayer_type_id":"S","tax_regime_code":"GENERAL","is_accounting_required":false,
          "is_special_taxpayer":false,"is_withholding_agent":false,"is_qualified_artisan":false}') = 'COMPLETED';
    ASSERT NOT public.has_effective_permission(a.user_id, a.company_id, a.profile_id, 'company.setup');
    ASSERT public.has_effective_permission(a.user_id, a.company_id, a.profile_id, 'company.read');
    ASSERT public.get_company(a.user_id,a.company_id,a.profile_id)->>'trade_name' = 'Roles';
    ASSERT public.update_company(a.user_id,a.company_id,a.profile_id,'{"trade_name":"Roles 2"}') = 'UPDATE';
    ASSERT public.set_profile_permission(a.user_id,a.company_id,a.profile_id,
        public.create_profile(a.user_id,a.company_id,a.profile_id,'Ventas'), 'client.read', true) = 'ASSIGN';
    ASSERT (SELECT count(*) FROM public.list_profiles(a.user_id,a.company_id,a.profile_id)) = 2;
    ASSERT (SELECT person_id FROM public.resolve_person(a.user_id,a.company_id,a.profile_id,'CEDULA','1200000094'))=a.person_id;
    ASSERT (SELECT company_branch_id FROM public.list_company_branches(a.user_id, a.company_id, a.profile_id) WHERE is_main)
        = a.company_branch_id;
    BEGIN
        PERFORM public.get_login_credentials('roles@example.test');
        RAISE EXCEPTION 'La API pudo obtener la huella de la contraseña';
    EXCEPTION WHEN insufficient_privilege THEN NULL;
    END;
    BEGIN
        PERFORM public.list_session_profiles(a.user_id);
        RAISE EXCEPTION 'La API pudo listar perfiles de autenticación';
    EXCEPTION WHEN insufficient_privilege THEN NULL;
    END;
    SET LOCAL ROLE nicole_auth;
    ASSERT public.switch_session(session_key, personal_key) = 'PERSONAL';
    ASSERT NOT EXISTS (SELECT FROM public.get_session_context(session_key));
    ASSERT (SELECT session_scope = 'PERSONAL' AND permissions = '{}'::text[] FROM public.get_session_context(personal_key));
    SET LOCAL ROLE nicole_api;
    ASSERT NOT public.has_effective_permission(a.user_id, a.company_id, a.profile_id, 'company.read');
    BEGIN
        PERFORM public.create_client(a.user_id, a.company_id, a.profile_id, 'Ciudad', '01', 'test@example.test');
        RAISE EXCEPTION 'Se pudo escribir con el contexto anterior';
    EXCEPTION WHEN SQLSTATE 'N3001' THEN NULL;
    END;
    SET LOCAL ROLE nicole_auth;
    ASSERT public.logout_session(personal_key);
    RESET ROLE;
    ASSERT (SELECT count(*) FROM public.user_security_audit WHERE user_id IS NULL) = initial_failures + 1;
    ASSERT (SELECT count(*) FROM public.profile_permission_audit WHERE profile_id = a.profile_id) = 23;
END;
$test$;
ROLLBACK;
