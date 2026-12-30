-- Utilizar únicamente en una base desechable.
BEGIN;
SET LOCAL plpgsql.check_asserts = on;
\ir fixtures/platform-admin.sql
DO $test$
DECLARE
    a record;
    b record;
    customer record;
    other record;
    item record;
    target uuid;
    first_id uuid;
    session_key bytea;
    command text;
BEGIN
    SELECT * INTO STRICT a FROM public.register_company(
        '1790400000001','Empresa A','a@example.test','fixture','CEDULA','1000000001','Ana','Sol');
    SELECT * INTO STRICT b FROM public.register_company(
        '1790400001001','Empresa B','b@example.test','fixture','CEDULA','1000000002','José','Díaz');
    PERFORM public.approve_company(sha256('platform-fixture'), a.company_id);
    PERFORM public.approve_company(sha256('platform-fixture'), b.company_id);
    UPDATE public.app_user SET email_verified_at = clock_timestamp() WHERE user_id IN (a.user_id, b.user_id);
    INSERT INTO public.user_session (user_id, session_scope, company_id, profile_id, token_hash, expires_at)
    SELECT user_id, 'COMPANY', company_id, profile_id, sha256(uuid_send(user_id)), statement_timestamp() + interval '1 hour'
    FROM public.user_profile WHERE user_id IN (a.user_id, b.user_id);
    session_key := sha256(uuid_send(a.user_id));
    ASSERT EXISTS (SELECT FROM public.list_public_catalog('IDENTIFICATION') WHERE code = 'CEDULA');
    ASSERT NOT EXISTS (SELECT FROM public.list_public_catalog('IDENTIFICATION', NULL, true) x
        JOIN public.identification_type i ON i.identification_type_id = x.value
        WHERE NOT i.allows_natural_person OR i.code = 'CONSUMIDOR_FINAL');
    ASSERT EXISTS (SELECT FROM public.list_public_catalog('PROVINCE') WHERE value = '01');
    ASSERT EXISTS (SELECT FROM public.list_public_catalog('CANTON', '01') WHERE value = '0101');
    ASSERT NOT EXISTS (SELECT FROM public.list_public_catalog('CANTON', '01') WHERE left(value, 2) <> '01');
    ASSERT (SELECT count(*) FROM public.list_public_catalog('TAXPAYER_TYPE')) = 2;
    ASSERT (SELECT array_agg(code ORDER BY code) FROM public.list_public_catalog('TAX_REGIME','N'))
        = ARRAY['GENERAL','RIMPE_EM','RIMPE_NP'];
    ASSERT (SELECT array_agg(code ORDER BY code) FROM public.list_public_catalog('TAX_REGIME','S'))
        = ARRAY['GENERAL','RIMPE_EM','SIMPLIFIED'];
    UPDATE public.taxpayer_type_regime SET status = 'I' WHERE taxpayer_type_id = 'N';
    ASSERT NOT EXISTS (SELECT FROM public.list_public_catalog('TAX_REGIME','N'));
    ASSERT (SELECT count(*) FROM public.list_public_catalog('TAX_REGIME','N',true) WHERE status = 'I') = 3;
    ASSERT (SELECT value FROM public.list_session_catalog(sha256('platform-fixture'),'STATUS')) = 'A';
    ASSERT EXISTS (SELECT FROM public.list_session_catalog(sha256('platform-fixture'),'STATUS',true)
                   WHERE value = 'I' AND status = 'I');
    ASSERT EXISTS (SELECT FROM public.list_session_catalog(session_key,'PERSON_TYPE') WHERE value = 'N');
    UPDATE public.app_user SET must_update = true WHERE user_id = a.user_id;
    BEGIN
        PERFORM public.list_session_catalog(session_key,'PERSON_TYPE');
        RAISE EXCEPTION 'Se omitió la confirmación personal para un catálogo del ERP';
    EXCEPTION WHEN SQLSTATE 'N3001' THEN NULL;
    END;
    UPDATE public.app_user SET must_update = false WHERE user_id = a.user_id;
    FOREACH command IN ARRAY ARRAY['PERSON_TYPE','STATUS','TAX_REGIME','CANTON','otro'] LOOP
        BEGIN
            PERFORM public.list_public_catalog(command);
            RAISE EXCEPTION 'Catálogo sin sesión o sin filtro permitido indebidamente';
        EXCEPTION WHEN SQLSTATE 'N1001' THEN NULL;
        END;
    END LOOP;
    BEGIN
        PERFORM public.list_session_catalog(sha256('ausente'),'STATUS');
        RAISE EXCEPTION 'Se aceptó una sesión inválida';
    EXCEPTION WHEN SQLSTATE 'N3001' THEN NULL;
    END;
    BEGIN
        PERFORM public.list_clients(a.user_id, a.company_id, a.profile_id);
        RAISE EXCEPTION 'Se expusieron clientes antes de cerrar la configuración';
    EXCEPTION WHEN SQLSTATE 'N3001' THEN NULL;
    END;
    BEGIN
        PERFORM public.create_profile(a.user_id,a.company_id,a.profile_id,'Prematuro');
        RAISE EXCEPTION 'Se creó un perfil antes de completar la configuración';
    EXCEPTION WHEN SQLSTATE 'N3001' THEN NULL;
    END;
    BEGIN
        PERFORM public.update_company(a.user_id,a.company_id,a.profile_id,'{"trade_name":"Prematuro"}');
        RAISE EXCEPTION 'Se omitió el cierre de la configuración';
    EXCEPTION WHEN SQLSTATE 'N3001' THEN NULL;
    END;
    PERFORM public.complete_company_setup(up.user_id, up.company_id, up.profile_id,
        '{"main_address":"Centro","branch_phone":"01","province_code":"01","canton_code":"0101",
          "taxpayer_type_id":"S","tax_regime_code":"GENERAL","is_accounting_required":false,
          "is_special_taxpayer":false,"is_withholding_agent":false,"is_qualified_artisan":false}')
    FROM public.user_profile up WHERE up.profile_id IN (a.profile_id, b.profile_id);

    SELECT * INTO STRICT customer FROM public.create_client(
        a.user_id, a.company_id, a.profile_id, 'Centro', '099123', 'cliente@example.test',
        p_type_code => 'CEDULA', p_identification => '1000000042', p_person_type => 'N',
        p_first_name => 'Sara', p_last_name => 'Luna', p_credit_limit => 30);
    SELECT * INTO STRICT other FROM public.create_client(
        a.user_id, a.company_id, a.profile_id, 'Norte', '09888', 'otro@example.test',
        p_type_code => 'PASAPORTE', p_identification => 'AB345678', p_person_type => 'N',
        p_first_name => 'Ciro', p_last_name => 'Sol');
    PERFORM public.create_client(b.user_id, b.company_id, b.profile_id, 'Sur', '03', 'otra@example.test',
        p_type_code => 'CEDULA', p_identification => '1000000042', p_person_type => 'N',
        p_first_name => 'Otra', p_last_name => 'Ficha');

    SELECT * INTO STRICT item FROM public.list_clients(a.user_id,a.company_id,a.profile_id,p_page_size => 1);
    ASSERT item.total_count = 2;
    first_id := item.client_id;
    ASSERT (SELECT client_id <> first_id AND total_count = 2
            FROM public.list_clients(a.user_id,a.company_id,a.profile_id,NULL,'A',2,1));
    ASSERT NOT EXISTS (SELECT FROM public.list_clients(a.user_id,a.company_id,a.profile_id,NULL,'A',3,1));
    ASSERT NOT EXISTS (SELECT FROM public.list_clients(a.user_id,a.company_id,a.profile_id,'%'));
    FOREACH command IN ARRAY ARRAY['luNA','100-0000.042','cliente@','0991'] LOOP
        ASSERT (SELECT client_id FROM public.list_clients(a.user_id,a.company_id,a.profile_id,command))
            = customer.client_id;
    END LOOP;
    BEGIN
        PERFORM public.list_clients(a.user_id,a.company_id,a.profile_id,p_page_size => 101);
        RAISE EXCEPTION 'Se admitió una página inválida';
    EXCEPTION WHEN SQLSTATE 'N1001' THEN NULL;
    END;
    PERFORM public.deactivate_client(a.user_id,a.company_id,a.profile_id,other.client_id);
    ASSERT (SELECT total_count FROM public.list_clients(a.user_id,a.company_id,a.profile_id)) = 1;
    ASSERT (SELECT client_id FROM public.list_clients(a.user_id,a.company_id,a.profile_id,NULL,'I')) = other.client_id;
    ASSERT (SELECT count(*) FROM public.list_clients(a.user_id,a.company_id,a.profile_id,NULL,NULL)) = 2;
    ASSERT (SELECT identification = '1000000042' AND credit_limit = 30 AND company_id = a.company_id
            FROM public.get_client(a.user_id,a.company_id,a.profile_id,customer.client_id));
    ASSERT NOT EXISTS (SELECT FROM public.get_client(b.user_id,b.company_id,b.profile_id,customer.client_id));
    UPDATE public.taxpayer_type_regime SET status = 'A' WHERE taxpayer_type_id = 'N';

    ASSERT (SELECT user_id = a.user_id AND legal_name = 'Ana Sol' AND profiles->0->>'name' = 'ADMIN'
            FROM public.list_company_members(a.user_id,a.company_id,a.profile_id));
    ASSERT (SELECT m.first_name = 'Ana' AND NOT to_jsonb(m) ?| ARRAY['password_hash','email','token_hash']
            FROM public.get_company_member(a.user_id,a.company_id,a.profile_id,a.user_id) m);
    ASSERT NOT EXISTS (SELECT FROM public.get_company_member(a.user_id,a.company_id,a.profile_id,b.user_id));
    ASSERT (SELECT profile_id FROM public.list_profiles(a.user_id,a.company_id,a.profile_id)) = a.profile_id;
    ASSERT (SELECT assignment_count FROM public.get_profile(a.user_id,a.company_id,a.profile_id,a.profile_id)) = 1;
    ASSERT NOT EXISTS (SELECT FROM public.get_profile(a.user_id,a.company_id,a.profile_id,b.profile_id));
    ASSERT NOT EXISTS (SELECT FROM public.list_permissions(a.user_id,a.company_id,a.profile_id,b.profile_id));
    ASSERT (SELECT count(*) FROM public.list_permissions(a.user_id,a.company_id,a.profile_id)
            WHERE assigned IS NULL AND effective IS NULL AND code NOT LIKE 'platform.%') = 25;
    ASSERT (SELECT assigned AND NOT effective
            FROM public.list_permissions(a.user_id,a.company_id,a.profile_id,a.profile_id) WHERE code = 'company.setup');
    BEGIN
        PERFORM public.list_company_members(a.user_id,b.company_id,b.profile_id);
        RAISE EXCEPTION 'Se admitió un contexto de otra empresa';
    EXCEPTION WHEN SQLSTATE 'N3001' THEN NULL;
    END;

    target := public.create_profile(a.user_id,a.company_id,a.profile_id,'  Ventas  ','Equipo');
    ASSERT (SELECT name = 'Ventas' AND status = 'A' AND assignment_count = 0
            FROM public.get_profile(a.user_id,a.company_id,a.profile_id,target));
    ASSERT NOT EXISTS (SELECT FROM public.list_permissions(a.user_id,a.company_id,a.profile_id,target) WHERE assigned);
    ASSERT NOT EXISTS (SELECT FROM public.profile_delegation WHERE target_profile_id = target OR grantor_profile_id = target);
    BEGIN
        PERFORM public.create_profile(a.user_id,a.company_id,a.profile_id,'ventas');
        RAISE EXCEPTION 'Se permitió duplicar un perfil';
    EXCEPTION WHEN SQLSTATE 'N4001' THEN NULL;
    END;
    ASSERT public.update_profile(a.user_id,a.company_id,a.profile_id,target,
        '{"name":"Comercial","description":null}') = 'UPDATE';
    ASSERT public.update_profile(a.user_id,a.company_id,a.profile_id,target,'{"name":"Comercial"}') = 'NOOP';
    ASSERT public.update_profile(a.user_id,a.company_id,a.profile_id,a.profile_id,
        '{"description":"Administradores locales"}') = 'UPDATE';
    FOREACH command IN ARRAY ARRAY['{"name":"Gerencia"}','{"status":"I"}'] LOOP
        BEGIN
            PERFORM public.update_profile(a.user_id,a.company_id,a.profile_id,a.profile_id,command::jsonb);
            RAISE EXCEPTION 'Se alteró ADMIN';
        EXCEPTION WHEN SQLSTATE 'N3001' THEN NULL;
        END;
    END LOOP;
    BEGIN
        PERFORM public.set_profile_permission(a.user_id,a.company_id,a.profile_id,a.profile_id,'client.read',false);
        RAISE EXCEPTION 'Se retiró un permiso a ADMIN';
    EXCEPTION WHEN SQLSTATE 'N3001' THEN NULL;
    END;
    BEGIN
        PERFORM public.update_profile(a.user_id,a.company_id,a.profile_id,b.profile_id,'{"description":"Ajena"}');
        RAISE EXCEPTION 'Se modificó un perfil ajeno';
    EXCEPTION WHEN SQLSTATE 'N2001' THEN NULL;
    END;
    BEGIN
        PERFORM public.set_profile_permission(a.user_id,a.company_id,a.profile_id,b.profile_id,'client.read',false);
        RAISE EXCEPTION 'Se retiró un permiso en otra empresa';
    EXCEPTION WHEN SQLSTATE 'N2001' THEN NULL;
    END;
    BEGIN
        PERFORM public.set_profile_permission(a.user_id,a.company_id,a.profile_id,target,'company.hierarchy.manage',true);
        RAISE EXCEPTION 'Se concedieron permisos ausentes del perfil activo';
    EXCEPTION WHEN SQLSTATE 'N3001' THEN NULL;
    END;
    BEGIN
        PERFORM public.set_profile_permission(a.user_id,a.company_id,a.profile_id,target,'platform.company.approve',true);
        RAISE EXCEPTION 'Se concedieron permisos de plataforma';
    EXCEPTION WHEN SQLSTATE 'N2002' THEN NULL;
    END;
    ASSERT public.set_profile_permission(a.user_id,a.company_id,a.profile_id,target,'client.read',true) = 'ASSIGN';
    ASSERT public.set_profile_permission(a.user_id,a.company_id,a.profile_id,target,'client.read',true) = 'NOOP';
    ASSERT public.set_profile_permission(a.user_id,a.company_id,a.profile_id,target,'client.read',false) = 'REVOKE';
    ASSERT public.set_profile_permission(a.user_id,a.company_id,a.profile_id,target,'client.read',false) = 'NOOP';
    ASSERT public.set_profile_permission(a.user_id,a.company_id,a.profile_id,target,'client.read',true) = 'REACTIVATE';
    ASSERT (SELECT array_agg(operation_code::text ORDER BY profile_permission_audit_id)
            FROM public.profile_permission_audit WHERE company_id = a.company_id AND profile_id = target
              AND actor = a.user_id::text) = ARRAY['ASSIGN','REVOKE','REACTIVATE'];
    ASSERT public.update_profile(a.user_id,a.company_id,a.profile_id,target,'{"status":"I"}') = 'UPDATE';
    ASSERT (SELECT assigned AND NOT effective FROM public.list_permissions(a.user_id,a.company_id,a.profile_id,target)
            WHERE code = 'client.read');
    BEGIN
        PERFORM public.set_profile_permission(a.user_id,a.company_id,a.profile_id,target,'user.read',true);
        RAISE EXCEPTION 'Se habilitó un permiso en perfil inactivo';
    EXCEPTION WHEN SQLSTATE 'N2002' THEN NULL;
    END;
    ASSERT public.update_profile(a.user_id,a.company_id,a.profile_id,target,'{"status":"A"}') = 'UPDATE';

    ASSERT public.get_company(a.user_id,a.company_id,a.profile_id)->>'representative_name' = 'Ana Sol';
    ASSERT NOT EXISTS (SELECT FROM public.company_audit WHERE company_id = a.company_id);
    FOREACH command IN ARRAY ARRAY['{"identification":"0999999999001"}','{"status":"I"}','{"parent_company_id":null}',
        '{"setup_completed_at":null}','{"currency":"EUR"}','{"email":null}','{"is_accounting_required":"true"}',
        '{"representative_id":null}','{"representative_id":"inválido"}'] LOOP
        BEGIN
            PERFORM public.update_company(a.user_id,a.company_id,a.profile_id,command::jsonb);
            RAISE EXCEPTION 'Se admitió un campo o valor inválido %', command;
        EXCEPTION WHEN SQLSTATE 'N1001' THEN NULL;
        END;
    END LOOP;
    BEGIN
        PERFORM public.update_company(a.user_id,a.company_id,a.profile_id,
            '{"business_name":"Revertida","tax_regime_code":"RIMPE_NP"}');
        RAISE EXCEPTION 'Se admitió un régimen incompatible';
    EXCEPTION WHEN SQLSTATE 'N4003' THEN NULL;
    END;
    BEGIN
        PERFORM public.update_company(a.user_id,a.company_id,a.profile_id,'{"is_special_taxpayer":true}');
        RAISE EXCEPTION 'Se admitió un contribuyente especial sin resolución';
    EXCEPTION WHEN check_violation THEN NULL;
    END;
    BEGIN
        PERFORM public.update_company(a.user_id,a.company_id,a.profile_id,jsonb_build_object('representative_id',b.person_id));
        RAISE EXCEPTION 'Se permitió representante de otra empresa';
    EXCEPTION WHEN SQLSTATE 'N4003' THEN NULL;
    END;
    INSERT INTO public.person(company_id,person_type,first_name,last_name,legal_name,created_by)
    VALUES (a.company_id,'N','Sin','Identificación','Sin Identificación','prueba') RETURNING person_id INTO first_id;
    BEGIN
        PERFORM public.update_company(a.user_id,a.company_id,a.profile_id,jsonb_build_object('representative_id',first_id));
        RAISE EXCEPTION 'Se admitió un representante sin identificación';
    EXCEPTION WHEN SQLSTATE 'N4003' THEN NULL;
    END;
    UPDATE public.person SET status = 'I' WHERE person_id = other.person_id;
    BEGIN
        PERFORM public.update_company(a.user_id,a.company_id,a.profile_id,
            jsonb_build_object('representative_id',other.person_id));
        RAISE EXCEPTION 'Se admitió un representante inactivo';
    EXCEPTION WHEN SQLSTATE 'N4003' THEN NULL;
    END;
    SELECT * INTO STRICT item FROM public.create_client(
        a.user_id, a.company_id, a.profile_id, 'Norte', '0999', 'juridica@example.test',
        p_type_code => 'RUC', p_identification => '1790456789001', p_person_type => 'J',
        p_legal_name => 'Cliente empresa');
    BEGIN
        PERFORM public.update_company(a.user_id,a.company_id,a.profile_id,
            jsonb_build_object('representative_id',item.person_id));
        RAISE EXCEPTION 'Se admitió una persona jurídica como representante';
    EXCEPTION WHEN SQLSTATE 'N4003' THEN NULL;
    END;
    ASSERT NOT EXISTS (SELECT FROM public.company_audit WHERE company_id = a.company_id);
    ASSERT public.update_company(a.user_id,a.company_id,a.profile_id,
        jsonb_build_object('representative_id',customer.person_id,'email','empresa@example.test',
            'main_address','Norte','tax_regime_code','RIMPE_NP','taxpayer_type_id','N',
            'is_special_taxpayer',true,'special_taxpayer_resolution','123','timezone','Pacific/Galapagos')) = 'UPDATE';
    ASSERT public.update_company(a.user_id,a.company_id,a.profile_id,'{"email":"empresa@example.test"}') = 'NOOP';
    ASSERT (SELECT previous_values->>'representative_id' = a.person_id::text
                AND new_values->>'representative_id' = customer.person_id::text
                AND NOT new_values ? 'business_name' AND new_values->>'special_taxpayer_resolution' = '123'
                AND actor = a.user_id::text AND database_user = session_user
            FROM public.company_audit WHERE company_id = a.company_id);
    ASSERT public.get_company(a.user_id,a.company_id,a.profile_id) @> '{"business_name":"Empresa A",
        "representative_name":"Sara Luna","representative_identification":"1000000042","tax_regime_code":"RIMPE_NP",
        "timezone":"Pacific/Galapagos","main_address":"Norte"}'::jsonb;
    ASSERT (SELECT address FROM public.company_branch WHERE company_id = a.company_id AND is_main) = 'Centro';
    ASSERT (SELECT email FROM public.app_user WHERE user_id = a.user_id) = 'a@example.test';
    ASSERT (SELECT user_id = a.user_id AND profiles->0->>'name' = 'ADMIN'
            FROM public.list_company_members(a.user_id,a.company_id,a.profile_id));
    ASSERT public.update_company(a.user_id,a.company_id,a.profile_id,'{"is_special_taxpayer":false}') = 'UPDATE';
    ASSERT (SELECT special_taxpayer_resolution IS NULL FROM public.company WHERE company_id = a.company_id);
    ASSERT (SELECT count(*) FROM public.company_audit WHERE company_id = a.company_id) = 2;

    -- Un gestor ajeno a ADMIN tampoco puede alterar los permisos del administrador.
    ASSERT public.set_profile_permission(a.user_id,a.company_id,a.profile_id,target,'permission.assign',true) = 'ASSIGN';
    INSERT INTO public.user_company(user_id, company_id, person_id, created_by)
    VALUES (b.user_id, a.company_id, customer.person_id, 'prueba');
    INSERT INTO public.user_profile(user_id, company_id, profile_id, created_by)
    VALUES (b.user_id, a.company_id, target, 'prueba');
    UPDATE public.user_session SET company_id = a.company_id, profile_id = target WHERE user_id = b.user_id;
    ASSERT public.has_effective_permission(b.user_id,a.company_id,target,'permission.assign');
    ASSERT (SELECT profiles = jsonb_build_array(jsonb_build_object(
        'profile_id',target,'name','Comercial','status','A')) AND legal_name = 'Sara Luna'
        FROM public.get_company_member(a.user_id,a.company_id,a.profile_id,b.user_id));
    BEGIN
        PERFORM public.set_profile_permission(b.user_id,a.company_id,target,a.profile_id,'client.read',false);
        RAISE EXCEPTION 'Otro gestor pudo alterar ADMIN';
    EXCEPTION WHEN SQLSTATE 'N3001' THEN NULL;
    END;
    ASSERT public.set_profile_permission(a.user_id,a.company_id,a.profile_id,target,'permission.assign',false) = 'REVOKE';
    ASSERT NOT public.has_effective_permission(b.user_id,a.company_id,target,'permission.assign');

    -- Con otro perfil activo, los permisos de ADMIN dejan de contar.
    INSERT INTO public.user_profile(user_id, company_id, profile_id, created_by)
    VALUES (a.user_id, a.company_id, target, 'prueba');
    BEGIN
        PERFORM public.set_profile_permission(a.user_id,a.company_id,a.profile_id,target,'user.read',true);
        RAISE EXCEPTION 'Se ampliaron los permisos de un perfil propio';
    EXCEPTION WHEN SQLSTATE 'N3001' THEN NULL;
    END;
    UPDATE public.user_session SET profile_id = target WHERE user_id = a.user_id;
    ASSERT EXISTS (SELECT FROM public.list_clients(a.user_id,a.company_id,target));
    UPDATE public.profile_permission SET status = 'I', updated_by = 'prueba' WHERE profile_id = target;
    FOREACH command IN ARRAY ARRAY[
        'list_clients($1,$2,$3)', 'get_client($1,$2,$3,$4)', 'list_profiles($1,$2,$3)', 'get_profile($1,$2,$3,$3)',
        'list_company_members($1,$2,$3)', 'get_company_member($1,$2,$3,$1)', 'list_permissions($1,$2,$3)',
        'create_profile($1,$2,$3,''Otro'')', 'update_profile($1,$2,$3,$3,''{}'')',
        'set_profile_permission($1,$2,$3,$3,''client.read'',true)',
        'get_company($1,$2,$3)', 'update_company($1,$2,$3,''{}'')'
    ] LOOP
        BEGIN
            EXECUTE 'SELECT public.' || command USING a.user_id, a.company_id, target, customer.client_id;
            RAISE EXCEPTION 'Falta control del perfil activo en %', command;
        EXCEPTION WHEN SQLSTATE 'N3001' THEN NULL;
        END;
    END LOOP;
    UPDATE public.user_session SET revoked_at = clock_timestamp() WHERE token_hash = session_key;
    BEGIN
        PERFORM public.list_session_catalog(session_key,'STATUS');
        RAISE EXCEPTION 'Se admitió una sesión revocada';
    EXCEPTION WHEN SQLSTATE 'N3001' THEN NULL;
    END;
END;
$test$;
ROLLBACK;
