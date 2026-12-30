-- Dos cuentas globales. Una misma cuenta puede recibir también un perfil empresarial.
BEGIN;
SET LOCAL plpgsql.check_asserts = on;
\ir fixtures/platform-admin.sql

DO $platform$
DECLARE
    a record;
    b record;
    ctx record;
    admin_id uuid;
    version_id uuid;
    admin_key bytea := sha256('platform-fixture');
    personal_key bytea := sha256('owner-personal');
    company_key bytea := sha256('owner-company');
    first_date timestamptz;
BEGIN
    SELECT user_id INTO STRICT admin_id FROM public.app_user WHERE email = 'platform@example.test';
    SELECT * INTO STRICT a FROM public.register_company(
        '0992100000001','Primera','owner@example.test','fixture','CEDULA','1200000301','Ana','Sol');
    ASSERT NOT EXISTS (SELECT FROM public.user_platform_role WHERE user_id = a.user_id);
    ASSERT NOT EXISTS (SELECT FROM public.permission WHERE code LIKE 'platform.%');
    ASSERT NOT EXISTS (SELECT FROM public.company_approval WHERE company_id = a.company_id);
    ASSERT public.request_email_verification('owner@example.test',sha256('verify')) = 'owner@example.test';
    ASSERT public.verify_email(sha256('verify'));
    SELECT credential_version INTO STRICT version_id FROM public.app_user WHERE user_id = a.user_id;
    ASSERT NOT EXISTS (SELECT FROM public.list_session_profiles(a.user_id));
    ASSERT public.finish_login(a.user_id,version_id,true,sha256('first-login')) = 'SELECT_PROFILE';
    ASSERT NOT EXISTS (SELECT FROM public.open_session(sha256('first-login'),a.company_id,a.profile_id,company_key));
    ASSERT EXISTS (SELECT FROM public.open_session(sha256('first-login'),NULL,NULL,personal_key));
    ASSERT (SELECT platform_permissions = '{}'::text[] FROM public.get_session_context(personal_key));
    BEGIN
        PERFORM public.get_company_setup(a.user_id,a.company_id,a.profile_id);
        RAISE EXCEPTION 'Se abrió el formulario antes del desbloqueo';
    EXCEPTION WHEN SQLSTATE 'N3001' THEN NULL;
    END;
    BEGIN
        PERFORM public.list_registered_companies(personal_key);
        RAISE EXCEPTION 'ADMIN accedió al listado global';
    EXCEPTION WHEN SQLSTATE 'N3001' THEN NULL;
    END;
    BEGIN
        PERFORM public.approve_company(personal_key,a.company_id);
        RAISE EXCEPTION 'ADMIN se autoaprobó';
    EXCEPTION WHEN SQLSTATE 'N3001' THEN NULL;
    END;

    SELECT * INTO STRICT b FROM public.register_company_for_user(a.user_id,'0992100001001','Segunda');
    ASSERT public.switch_session(personal_key,company_key,b.company_id,b.profile_id,version_id,true,sha256('pending'))
        = 'CONTEXT_UNAVAILABLE';
    SELECT * INTO STRICT ctx FROM public.get_session_context(admin_key);
    ASSERT ctx.user_id = admin_id AND ctx.session_scope = 'PERSONAL' AND ctx.permissions = '{}'::text[]
        AND ctx.platform_permissions = ARRAY['platform.company.approve','platform.company.list'];
    ASSERT (SELECT count(*) FROM public.list_registered_companies(admin_key)
            WHERE company_id IN (a.company_id,b.company_id) AND approval_pending AND approved_at IS NULL) = 2;
    BEGIN
        UPDATE public.user_platform_role SET status = 'I' WHERE user_id = admin_id;
        ASSERT (SELECT platform_permissions = '{}'::text[] FROM public.get_session_context(admin_key));
        PERFORM public.list_registered_companies(admin_key);
        RAISE EXCEPTION 'Se ignoró el retiro del rol durante la sesión';
    EXCEPTION WHEN SQLSTATE 'N3001' THEN NULL;
    END;
    BEGIN
        UPDATE public.platform_role_permission SET status = 'I' WHERE permission_code = 'platform.company.approve';
        ASSERT EXISTS (SELECT FROM public.list_registered_companies(admin_key));
        PERFORM public.approve_company(admin_key,a.company_id);
        RAISE EXCEPTION 'El permiso de consulta habilitó la aprobación';
    EXCEPTION WHEN SQLSTATE 'N3001' THEN NULL;
    END;
    BEGIN
        UPDATE public.app_user SET must_update = true WHERE user_id = admin_id;
        PERFORM public.approve_company(admin_key,a.company_id);
        RAISE EXCEPTION 'Se ignoró el pendiente personal';
    EXCEPTION WHEN SQLSTATE 'N3001' THEN NULL;
    END;
    ASSERT public.approve_company(admin_key,a.company_id) = 'APPROVED';
    SELECT approved_at INTO STRICT first_date FROM public.company_approval
        WHERE company_id = a.company_id AND approved_by = admin_id AND database_user = session_user;
    ASSERT public.approve_company(admin_key,a.company_id) = 'NOOP';
    ASSERT (SELECT NOT approval_pending AND approved_at = first_date FROM public.list_registered_companies(admin_key)
        WHERE company_id = a.company_id);
    ASSERT (SELECT approval_pending FROM public.list_registered_companies(admin_key) WHERE company_id = b.company_id);
    ASSERT NOT EXISTS (SELECT FROM public.user_company WHERE user_id = admin_id);
    ASSERT (SELECT company_id FROM public.list_session_profiles(a.user_id)) = a.company_id;
    ASSERT NOT EXISTS (SELECT FROM public.list_session_profiles(admin_id));

    -- El rol global no permite aprobar una empresa propia ni operar desde COMPANY.
    INSERT INTO public.user_platform_role (user_id,role_code) VALUES (a.user_id,'SUPERADMIN');
    ASSERT EXISTS (SELECT FROM public.list_registered_companies(personal_key));
    BEGIN
        PERFORM public.approve_company(personal_key,b.company_id);
        RAISE EXCEPTION 'Se permitió al superadministrador aprobar su propia empresa';
    EXCEPTION WHEN SQLSTATE 'N3001' THEN NULL;
    END;
    ASSERT public.switch_session(personal_key,company_key,a.company_id,a.profile_id,version_id,true,sha256('approved'))
        = 'COMPANY';
    SELECT * INTO STRICT ctx FROM public.get_session_context(company_key);
    ASSERT ctx.requires_setup AND ctx.permissions = ARRAY['company.setup'] AND ctx.platform_permissions = '{}'::text[];
    ASSERT public.get_company_setup(a.user_id,a.company_id,a.profile_id) IS NOT NULL;
    BEGIN
        PERFORM public.list_registered_companies(company_key);
        RAISE EXCEPTION 'Se admitió una operación global en el ERP';
    EXCEPTION WHEN SQLSTATE 'N3001' THEN NULL;
    END;
    BEGIN
        PERFORM public.list_registered_companies(personal_key);
        RAISE EXCEPTION 'Se aceptó la credencial personal anterior';
    EXCEPTION WHEN SQLSTATE 'N3001' THEN NULL;
    END;
    ASSERT public.logout_session(admin_key);
    BEGIN
        PERFORM public.approve_company(admin_key,b.company_id);
        RAISE EXCEPTION 'Se admitió la aprobación después del cierre';
    EXCEPTION WHEN SQLSTATE 'N3001' THEN NULL;
    END;
    ASSERT NOT EXISTS (SELECT FROM public.company_approval WHERE company_id = b.company_id);
    BEGIN
        DELETE FROM public.company_approval WHERE company_id = a.company_id;
        RAISE EXCEPTION 'Se eliminó la evidencia del desbloqueo';
    EXCEPTION WHEN SQLSTATE 'N4003' THEN NULL;
    END;
END;
$platform$;
ROLLBACK;
