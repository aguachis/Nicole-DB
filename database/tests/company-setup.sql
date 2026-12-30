-- PostgreSQL 18, propietario de una instalación desechable completa.
BEGIN;
SET LOCAL plpgsql.check_asserts = on;
\ir fixtures/platform-admin.sql

DO $setup$
DECLARE
    a record;
    b record;
    helper record;
    local_helper uuid;
    alternate uuid;
    result jsonb;
    invalid jsonb;
    identity_change constant jsonb := '{
        "replace_representative":true,"representative_type_code":"CEDULA",
        "representative_identification":"1200000210","representative_first_name":"Eva",
        "representative_last_name":"Sol"
    }';
    details constant jsonb := '{
        "business_name":"Nueva razón social","email":"empresa@example.test",
        "branch_name":"Central","branch_phone":"0123","branch_email":"local@example.test",
        "establishment_code":"007","emission_point_code":"009","emission_point_name":"Caja",
        "province_code":"01","canton_code":"0101","timezone":"Pacific/Galapagos",
        "taxpayer_type_id":"N","tax_regime_code":"RIMPE_NP","is_accounting_required":false,
        "is_special_taxpayer":true,"special_taxpayer_resolution":"001-A",
        "is_withholding_agent":true,"withholding_agent_resolution":"002-B",
        "is_qualified_artisan":true,"artisan_qualification":"003"
    }';
    previous_form jsonb;
    version_id uuid;
BEGIN
    SELECT * INTO STRICT a FROM public.register_company(
        '0992345600001','Empresa A','owner@example.test','fixture','CEDULA','1200000200','Ana','Luz');
    PERFORM public.approve_company(sha256('platform-fixture'), a.company_id);
    UPDATE public.app_user SET email_verified_at = clock_timestamp() WHERE user_id = a.user_id
        RETURNING credential_version INTO version_id;
    ASSERT public.finish_login(a.user_id, version_id, true, sha256('setup-a')) = 'SELECT_PROFILE';
    ASSERT EXISTS (SELECT FROM public.open_session(sha256('setup-a'), a.company_id, a.profile_id, sha256('erp-a')));
    result := public.get_company_setup(a.user_id, a.company_id, a.profile_id);
    ASSERT result @> '{"currency":"USD","language_code":"es","identification":"0992345600001",
        "form":{"establishment_code":"001","emission_point_code":"001","branch_name":"Matriz",
            "branch_email":"owner@example.test","email":"owner@example.test","timezone":"America/Guayaquil",
            "representative_identification":"1200000200","representative_first_name":"Ana",
            "is_accounting_required":null,"is_qualified_artisan":null}}';
    ASSERT jsonb_array_length(result->'tax_options') = 6 AND jsonb_array_length(result->'locations') = 223;
    ASSERT NOT EXISTS (SELECT FROM jsonb_array_elements(result->'tax_options') opt
        WHERE (opt->>'taxpayer_type_id', opt->>'tax_regime_code') IN (('S','RIMPE_NP'),('N','SIMPLIFIED')));
    BEGIN
        PERFORM public.create_client(a.user_id, a.company_id, a.profile_id, 'Centro', '01', 'x@example.test');
        RAISE EXCEPTION 'Se operó antes de completar la empresa';
    EXCEPTION WHEN SQLSTATE 'N3001' THEN NULL;
    END;
    BEGIN
        PERFORM public.create_company_invitation(a.user_id, a.company_id, a.profile_id, a.profile_id,
            'early@example.test','CEDULA','1200000211','Leo','Paz', sha256('early-inv'));
        RAISE EXCEPTION 'Se administraron usuarios con configuración pendiente';
    EXCEPTION WHEN SQLSTATE 'N3001' THEN NULL;
    END;
    UPDATE public.app_user SET must_update = true WHERE user_id = a.user_id;
    ASSERT (SELECT must_update AND requires_setup AND permissions = '{}'::text[]
            FROM public.get_session_context(sha256('erp-a')));
    BEGIN
        PERFORM public.get_company_setup(a.user_id, a.company_id, a.profile_id);
        RAISE EXCEPTION 'Se omitió la confirmación personal';
    EXCEPTION WHEN SQLSTATE 'N3001' THEN NULL;
    END;
    ASSERT public.confirm_account_data(sha256('erp-a'));

    -- Guardar una propuesta incompleta no vincula al representante ni adelanta la copia de dirección.
    ASSERT public.save_company_setup(a.user_id, a.company_id, a.profile_id,
        identity_change || jsonb_build_object('main_address', repeat('á',500), 'province_code','01',
            'taxpayer_type_id','N','is_special_taxpayer',true)) = 'DRAFT';
    ASSERT (SELECT representative_id = a.person_id AND setup_completed_at IS NULL AND setup_completed_by IS NULL
        FROM public.company WHERE company_id = a.company_id);
    ASSERT NOT EXISTS (SELECT FROM public.person_identification WHERE company_id = a.company_id
        AND normalized_identification = '1200000210');
    ASSERT (SELECT address IS NULL FROM public.company_branch WHERE company_branch_id = a.company_branch_id);
    ASSERT (SELECT requires_setup FROM public.get_session_context(sha256('erp-a')));
    BEGIN
        PERFORM public.complete_company_setup(a.user_id, a.company_id, a.profile_id);
        RAISE EXCEPTION 'Se finalizó con datos faltantes';
    EXCEPTION WHEN SQLSTATE 'N1001' THEN NULL;
    END;
    FOR invalid IN SELECT * FROM (VALUES
        ('{"identification":"0992345601001"}'::jsonb), ('{"currency":"EUR"}'), ('{"language_code":"en"}'),
        ('{"timezone":"UTC"}'), ('{"email":"invalido"}'), ('{"branch_email":"sin@dominio"}'),
        ('{"branch_phone":"  "}'), ('{"establishment_code":"01"}'), ('{"emission_point_code":1}'),
        ('{"province_code":"02","canton_code":"0101"}'), ('{"representative_identification":"123"}'),
        ('{"is_accounting_required":"false"}'), ('{"tax_regime_code":"SIMPLIFIED"}'),
        ('{"taxpayer_type_id":"S","tax_regime_code":"RIMPE_NP"}'), ('{"accredited":true}'),
        (jsonb_build_object('main_address', repeat('a',501)))
    ) AS cases(changes) LOOP
        BEGIN
            PERFORM public.save_company_setup(a.user_id, a.company_id, a.profile_id, invalid);
            RAISE EXCEPTION 'Se guardó un formato o dato de solo lectura inválido %', invalid;
        EXCEPTION WHEN SQLSTATE 'N1001' OR SQLSTATE 'N4003' OR check_violation THEN NULL;
        END;
    END LOOP;
    BEGIN
        UPDATE public.canton SET status = 'I' WHERE canton_code = '0101';
        PERFORM public.save_company_setup(a.user_id, a.company_id, a.profile_id, details);
        RAISE EXCEPTION 'Se aceptó un cantón inactivo';
    EXCEPTION WHEN SQLSTATE 'N4003' THEN NULL;
    END;
    BEGIN
        UPDATE public.tax_regime SET status = 'I' WHERE code = 'RIMPE_NP';
        ASSERT jsonb_array_length(public.get_company_setup(a.user_id,a.company_id,a.profile_id)->'tax_options') = 5;
        PERFORM public.save_company_setup(a.user_id, a.company_id, a.profile_id, details);
        RAISE EXCEPTION 'Se aceptó un régimen inactivo';
    EXCEPTION WHEN SQLSTATE 'N2002' THEN NULL;
    END;

    -- El propietario prepara un segundo responsable local con sesión independiente.
    SELECT * INTO STRICT helper FROM public.register_company(
        '0992345601001','Otra empresa','helper@example.test','fixture','CEDULA','1200000201','Leo','Paz');
    UPDATE public.app_user SET email_verified_at = clock_timestamp() WHERE user_id = helper.user_id;
    SELECT person_id INTO STRICT local_helper FROM nicole_private.resolve_or_create_person(
        a.company_id,'CEDULA','1200000201','N','test',helper.user_id,'Leo',NULL,'Paz');
    PERFORM nicole_private.assign_company_profile(helper.user_id,a.company_id,a.profile_id,local_helper,'test');
    INSERT INTO public.user_session (user_id,session_scope,company_id,profile_id,token_hash,expires_at)
    VALUES (helper.user_id,'COMPANY',a.company_id,a.profile_id,sha256('helper'),clock_timestamp()+interval '1 hour');
    BEGIN
        PERFORM public.get_company_setup(helper.user_id,helper.company_id,helper.profile_id);
        RAISE EXCEPTION 'Se accedió a otra empresa fuera de la sesión';
    EXCEPTION WHEN SQLSTATE 'N3001' THEN NULL;
    END;
    previous_form := public.get_company_setup(helper.user_id,a.company_id,a.profile_id)->'form';
    ASSERT previous_form @> identity_change AND previous_form->>'province_code' = '01'
        AND previous_form->>'main_address' = repeat('á',500);
    BEGIN
        UPDATE public.profile_permission SET status = 'I' WHERE profile_id = a.profile_id
            AND permission_id = (SELECT permission_id FROM public.permission WHERE code = 'company.setup');
        ASSERT NOT public.has_effective_permission(helper.user_id,a.company_id,a.profile_id,'company.setup');
        PERFORM public.complete_company_setup(helper.user_id,a.company_id,a.profile_id,details,'CEDULA','1200000210');
        RAISE EXCEPTION 'company.update sustituyó a company.setup';
    EXCEPTION WHEN SQLSTATE 'N3001' THEN NULL;
    END;
    BEGIN
        PERFORM public.complete_company_setup(helper.user_id,a.company_id,a.profile_id,details,'CEDULA','1200000200');
        RAISE EXCEPTION 'El documento acreditado no correspondía al representante';
    EXCEPTION WHEN SQLSTATE 'N4002' THEN NULL;
    END;
    -- El último UPDATE falla después del alta local y de las escrituras en matriz y punto.
    BEGIN
        PERFORM public.complete_company_setup(helper.user_id,a.company_id,a.profile_id,
            details - 'withholding_agent_resolution','CEDULA','1200000210');
        RAISE EXCEPTION 'Se finalizó sin resolución de retención';
    EXCEPTION WHEN check_violation THEN NULL;
    END;
    ASSERT public.get_company_setup(a.user_id,a.company_id,a.profile_id)->'form' = previous_form;
    ASSERT (SELECT count(*) FROM public.person WHERE company_id = a.company_id) = 2;
    ASSERT (SELECT address IS NULL FROM public.company_branch WHERE company_branch_id = a.company_branch_id);

    ASSERT public.save_company_setup(helper.user_id,a.company_id,a.profile_id,details) = 'DRAFT';
    ASSERT public.complete_company_setup(helper.user_id,a.company_id,a.profile_id,
        '{"is_special_taxpayer":false,"is_withholding_agent":false,"is_qualified_artisan":false}',
        'CEDULA','1200000210') = 'COMPLETED';
    SELECT representative_id INTO STRICT alternate FROM public.company WHERE company_id = a.company_id;
    ASSERT alternate <> a.person_id AND NOT EXISTS (SELECT FROM public.user_company WHERE person_id = alternate);
    ASSERT (SELECT first_name = 'Eva' FROM public.person WHERE person_id = alternate);
    ASSERT (SELECT setup_completed_at IS NOT NULL AND setup_completed_by = helper.user_id AND setup_draft IS NULL
        AND email = 'empresa@example.test' AND timezone = 'Pacific/Galapagos' AND environment = 'TEST'
        AND special_taxpayer_resolution IS NULL AND withholding_agent_resolution IS NULL AND artisan_qualification IS NULL
        AND main_address = repeat('á',500) FROM public.company WHERE company_id = a.company_id);
    ASSERT (SELECT email = 'owner@example.test' FROM public.app_user WHERE user_id = a.user_id);
    ASSERT (SELECT br.address = repeat('á',500) AND br.branch_name = 'Central' AND br.establishment_code = '007'
        AND br.email = 'local@example.test' AND ep.emission_point_code = '009' AND ep.name = 'Caja'
        FROM public.company_branch br JOIN public.company_emission_point ep USING (company_branch_id)
        WHERE br.company_id = a.company_id AND br.is_main);
    ASSERT (SELECT NOT requires_setup AND 'company.update' = ANY(permissions) AND NOT 'company.setup' = ANY(permissions)
            FROM public.get_session_context(sha256('erp-a')));
    BEGIN
        PERFORM public.save_company_setup(a.user_id,a.company_id,a.profile_id,'{"main_address":"Otra"}');
        RAISE EXCEPTION 'Se reabrió la configuración finalizada';
    EXCEPTION WHEN SQLSTATE 'N3001' THEN NULL;
    END;
    UPDATE public.company SET main_address = 'Nueva dirección' WHERE company_id = a.company_id;
    ASSERT (SELECT address = repeat('á',500) FROM public.company_branch WHERE company_branch_id = a.company_branch_id);
    UPDATE public.company_branch SET address = 'Local' WHERE company_branch_id = a.company_branch_id;
    ASSERT (SELECT main_address = 'Nueva dirección' FROM public.company WHERE company_id = a.company_id);

    -- Interrumpir una segunda empresa no bloquea la primera ni importa el documento del titular.
    SELECT * INTO STRICT b FROM public.register_company_for_user(a.user_id,'0992345602001','Empresa B');
    PERFORM public.approve_company(sha256('platform-fixture'), b.company_id);
    ASSERT public.switch_session(sha256('erp-a'),sha256('erp-b'),b.company_id,b.profile_id,
        version_id,true,sha256('a-b')) = 'COMPANY';
    ASSERT public.save_company_setup(a.user_id,b.company_id,b.profile_id,
        '{"trade_name":"Guardado","representative_type_code":"CEDULA","representative_identification":"1200000200"}') = 'DRAFT';
    ASSERT NOT public.has_effective_permission(a.user_id,b.company_id,b.profile_id,'client.create');
    ASSERT public.switch_session(sha256('erp-b'),sha256('back-a'),a.company_id,a.profile_id,
        version_id,true,sha256('b-a')) = 'COMPANY';
    ASSERT public.has_effective_permission(a.user_id,a.company_id,a.profile_id,'client.create');
    ASSERT public.switch_session(sha256('back-a'),sha256('back-b'),b.company_id,b.profile_id,
        version_id,true,sha256('a-b2')) = 'COMPANY';
    ASSERT public.get_company_setup(a.user_id,b.company_id,b.profile_id)->'form'->>'trade_name' = 'Guardado';
    ASSERT NOT EXISTS (SELECT FROM public.person_identification WHERE company_id = b.company_id);
    BEGIN
        PERFORM public.complete_company_setup(a.user_id,b.company_id,b.profile_id,
            details || '{"main_address":"Centro"}');
        RAISE EXCEPTION 'Se agregó el primer documento sin confirmar titularidad';
    EXCEPTION WHEN SQLSTATE 'N4002' THEN NULL;
    END;
    ASSERT public.complete_company_setup(a.user_id,b.company_id,b.profile_id,
        details || '{"main_address":"Centro"}','CEDULA','1200000200') = 'COMPLETED';
    ASSERT (SELECT person_id = b.person_id AND is_primary FROM public.person_identification WHERE company_id = b.company_id);
END;
$setup$;
ROLLBACK;
