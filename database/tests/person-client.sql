-- Solo en una base de pruebas desechable. ROLLBACK no revierte las secuencias.
BEGIN;
SET LOCAL plpgsql.check_asserts = on;
\ir fixtures/platform-admin.sql
DO $test$
DECLARE
    a record;
    b record;
    cust record;
    other record;
    staff record;
    identity_found record;
    linked bigint;
    restricted uuid;
    other_doc bigint;
BEGIN
    ASSERT NOT has_schema_privilege('public','nicole_private','USAGE');
    ASSERT NOT EXISTS (
        SELECT FROM pg_proc p
        JOIN pg_namespace n ON n.oid = p.pronamespace
        CROSS JOIN LATERAL aclexplode(coalesce(p.proacl, acldefault('f',p.proowner))) acl_entry
        WHERE (n.nspname='nicole_private' OR (n.nspname='public' AND p.proname IN (
            'has_effective_permission','validate_identification','resolve_person','add_person_identification','update_person',
            'register_company','create_client','update_client','deactivate_client','reactivate_client',
            'set_profile_delegation','assign_user_profile','revoke_user_profile',
            'create_company_invitation','resend_company_invitation','cancel_company_invitation',
            'accept_company_invitation','reject_company_invitation'
        ))) AND acl_entry.grantee=0 AND acl_entry.privilege_type='EXECUTE'
    );
    ASSERT (SELECT normalized_identification FROM public.validate_identification(
        'pasaporte', ' ab-1.2 ', 'N')) = 'AB12';
    BEGIN
        PERFORM public.validate_identification('CEDULA', '123456789X', 'N');
        RAISE EXCEPTION 'Se aceptó una cédula con letras';
    EXCEPTION WHEN SQLSTATE 'N1001' THEN NULL;
    END;
    BEGIN
        PERFORM public.validate_identification('CEDULA', '1234567890', 'J');
        RAISE EXCEPTION 'Se aceptó una cédula para una entidad';
    EXCEPTION WHEN SQLSTATE 'N1001' THEN NULL;
    END;
    BEGIN
        PERFORM public.validate_identification('RUC', '123', 'P');
        RAISE EXCEPTION 'Se aceptó un RUC corto';
    EXCEPTION WHEN SQLSTATE 'N1001' THEN NULL;
    END;

    BEGIN
        UPDATE public.permission SET code='client.test' WHERE code='client.reactivate';
        PERFORM public.register_company('1790000000001','Incompleta','f@example.test','fixture-hash',
            'CEDULA','1000000001','Ana','Sol');
        RAISE EXCEPTION 'El registro aceptó un catálogo incompleto';
    EXCEPTION WHEN SQLSTATE 'N4003' THEN NULL;
    END;
    SELECT * INTO STRICT a FROM public.register_company(
        '1790000000001','Empresa A','A@example.test','fixture-hash','CEDULA','1000000001','Ana','Sol');
    PERFORM public.approve_company(sha256('platform-fixture'), a.company_id);
    SELECT * INTO STRICT b FROM public.register_company(
        '1790000001001','Empresa B','b@example.test','fixture-hash','CEDULA','1000000002','José','Díaz');
    PERFORM public.approve_company(sha256('platform-fixture'), b.company_id);
    UPDATE public.app_user SET email_verified_at = clock_timestamp() WHERE user_id IN (a.user_id,b.user_id);
    INSERT INTO public.user_session (user_id, session_scope, company_id, profile_id, token_hash, expires_at)
    SELECT user_id, 'COMPANY', company_id, profile_id, sha256(uuid_send(user_id)), statement_timestamp() + interval '1 hour'
    FROM public.user_profile WHERE user_id IN (a.user_id, b.user_id);
    ASSERT EXISTS (SELECT FROM public.company_branch br JOIN public.company_emission_point ep USING (company_branch_id)
        WHERE br.company_id=a.company_id AND ep.company_emission_point_id=a.company_emission_point_id
          AND br.establishment_code='001' AND ep.emission_point_code='001');
    ASSERT (SELECT count(*) FROM public.profile_permission WHERE profile_id=a.profile_id) = 23;
    PERFORM public.complete_company_setup(up.user_id, up.company_id, up.profile_id,
        '{"main_address":"Centro","branch_phone":"01","province_code":"01","canton_code":"0101",
          "taxpayer_type_id":"S","tax_regime_code":"GENERAL","is_accounting_required":false,
          "is_special_taxpayer":false,"is_withholding_agent":false,"is_qualified_artisan":false}')
    FROM public.user_profile up WHERE up.profile_id IN (a.profile_id, b.profile_id);
    ASSERT EXISTS (SELECT FROM public.user_profile_audit WHERE user_id=a.user_id AND operation_code='ASSIGN');
    ASSERT public.has_effective_permission(a.user_id, a.company_id, a.profile_id, 'client.create');
    ASSERT NOT public.has_effective_permission(a.user_id, b.company_id, a.profile_id, 'client.create');
    ASSERT NOT public.has_effective_permission(a.user_id, a.company_id, b.profile_id, 'client.create');

    BEGIN
        PERFORM public.register_company('1790000002001','Fallida','a@example.test','fixture-hash',
            'CEDULA','1000000003','Registro','Fallido');
        RAISE EXCEPTION 'Se duplicó el correo';
    EXCEPTION WHEN unique_violation THEN NULL;
    END;
    ASSERT NOT EXISTS (SELECT FROM public.company WHERE identification='1790000002001');
    ASSERT NOT EXISTS (SELECT FROM public.person WHERE legal_name='Registro Fallido');

    INSERT INTO public.profile (company_id, name, created_by)
    VALUES (a.company_id, 'CONSULTA', 'test') RETURNING profile_id INTO restricted;
    INSERT INTO public.user_profile (company_id, user_id, profile_id, created_by)
    VALUES (a.company_id, a.user_id, restricted, 'test');
    BEGIN
        PERFORM public.resolve_person(a.user_id,a.company_id,restricted,'CEDULA','1000000001');
        RAISE EXCEPTION 'Se combinaron permisos de varios perfiles';
    EXCEPTION WHEN SQLSTATE 'N3001' THEN NULL;
    END;
    BEGIN
        PERFORM public.create_client(a.user_id,b.company_id,a.profile_id,'A','01','a@example.test');
        RAISE EXCEPTION 'Se aceptó un alta cruzada';
    EXCEPTION WHEN SQLSTATE 'N3001' THEN NULL;
    END;
    UPDATE public.app_user SET is_blocked=true WHERE user_id=a.user_id;
    ASSERT NOT public.has_effective_permission(a.user_id,a.company_id,a.profile_id,'client.create');
    UPDATE public.app_user SET is_blocked=false WHERE user_id=a.user_id;
    INSERT INTO public.user_session (user_id, session_scope, company_id, profile_id, token_hash, expires_at)
    VALUES (a.user_id, 'COMPANY', a.company_id, a.profile_id, sha256(uuid_send(a.profile_id)), statement_timestamp() + interval '1 hour');

    ASSERT NOT EXISTS (SELECT FROM public.resolve_person(a.user_id,a.company_id,a.profile_id,'CEDULA','1100000000'));
    SELECT * INTO STRICT cust FROM public.create_client(
        a.user_id,a.company_id,a.profile_id,'Quito','099','factura@example.test',
        p_type_code=>'CEDULA',p_identification=>'110-000-0000',p_person_type=>'N',
        p_first_name=>'Eva',p_middle_name=>'María',p_last_name=>'Paz',
        p_credit_limit=>1200,p_payment_term_days=>30,p_remarks=>'Inicial');
    ASSERT NOT EXISTS (SELECT FROM public.resolve_person(
        b.user_id,b.company_id,b.profile_id,'CEDULA','1100000000'));
    SELECT * INTO STRICT identity_found FROM public.resolve_person(
        a.user_id,a.company_id,a.profile_id,'CEDULA','1100000000');
    ASSERT identity_found.person_id=cust.person_id AND identity_found.legal_name='Eva María Paz';
    ASSERT NOT (to_jsonb(identity_found) ? 'phone');
    ASSERT NOT (SELECT to_jsonb(p) ? 'phone' FROM public.person p WHERE p.person_id=cust.person_id);
    ASSERT (SELECT phone FROM public.client WHERE client_id=cust.client_id)='099';
    ASSERT (SELECT is_primary FROM public.person_identification
            WHERE person_identification_id=cust.default_billing_identification_id);
    BEGIN
        INSERT INTO public.person_identification(company_id, person_id, identification_type_id, identification)
        VALUES (a.company_id, cust.person_id,'05','123');
        RAISE EXCEPTION 'Se aceptó una inserción directa inválida';
    EXCEPTION WHEN SQLSTATE 'N1001' THEN NULL;
    END;
    BEGIN
        PERFORM public.create_client(a.user_id,a.company_id,a.profile_id,'Cuenca','01','b@example.test',
            p_type_code=>'RUC',p_identification=>'1100000000001',p_person_type=>'N',
            p_first_name=>'Duplicada',p_last_name=>'Paz');
        RAISE EXCEPTION 'Se creó una persona natural duplicada con RUC';
    EXCEPTION WHEN SQLSTATE 'N4002' THEN NULL;
    END;
    ASSERT NOT EXISTS (SELECT FROM public.person WHERE first_name='Duplicada');
    BEGIN
        PERFORM public.add_person_identification(a.user_id,a.company_id,a.profile_id,cust.person_id,
            'CEDULA','1100000000','RUC','1100000000001',false);
        RAISE EXCEPTION 'Se vinculó sin confirmar';
    EXCEPTION WHEN SQLSTATE 'N4002' THEN NULL;
    END;
    BEGIN
        PERFORM public.add_person_identification(a.user_id,a.company_id,a.profile_id,cust.person_id,
            'CEDULA','1000000001','RUC','1100000000001',true);
        RAISE EXCEPTION 'Se aceptó el documento de referencia de otra persona';
    EXCEPTION WHEN SQLSTATE 'N4003' THEN NULL;
    END;
    linked := public.add_person_identification(a.user_id,a.company_id,a.profile_id,cust.person_id,
        'CEDULA','1100000000','RUC','1100000000001',true);
    ASSERT linked = public.add_person_identification(a.user_id,a.company_id,a.profile_id,cust.person_id,
        'CEDULA','1100000000','RUC','1100000000001',true);
    ASSERT NOT (SELECT is_primary FROM public.person_identification WHERE person_identification_id=linked);
    BEGIN
        PERFORM public.add_person_identification(a.user_id,a.company_id,a.profile_id,cust.person_id,
            'CEDULA','1100000000','CEDULA','1000000001',true);
        RAISE EXCEPTION 'Se reasignó la identificación de otra persona';
    EXCEPTION WHEN SQLSTATE 'N4001' THEN NULL;
    END;
    -- La coincidencia de prefijo entre una cédula de A y un RUC de B es irrelevante.
    PERFORM public.create_client(b.user_id,b.company_id,b.profile_id,'Cuenca','01','b@example.test',
        p_type_code=>'RUC',p_identification=>'1000000001001',p_person_type=>'N',
        p_first_name=>'Cliente',p_last_name=>'Local');
    ASSERT NOT EXISTS (SELECT FROM public.resolve_person(
        a.user_id,a.company_id,a.profile_id,'RUC','1000000001001'));
    -- Incluso con los dos identificadores internos válidos, B no puede utilizar la ficha de A.
    BEGIN
        PERFORM public.create_client(b.user_id,b.company_id,b.profile_id,'Cuenca','088','other@example.test',
            cust.person_id,linked);
        RAISE EXCEPTION 'Se usó una persona ajena en un cliente';
    EXCEPTION WHEN SQLSTATE 'N4003' THEN NULL;
    END;
    BEGIN
        PERFORM public.create_client(b.user_id,b.company_id,b.profile_id,'Cuenca','  ','other@example.test',
            p_type_code=>'CEDULA',p_identification=>'1100000000',p_person_type=>'N',
            p_first_name=>'Eva',p_last_name=>'Paz');
        RAISE EXCEPTION 'Se creó un cliente sin teléfono comercial';
    EXCEPTION WHEN check_violation THEN NULL;
    END;
    SELECT * INTO STRICT other FROM public.create_client(
        b.user_id,b.company_id,b.profile_id,'Cuenca','088','other@example.test',
        p_type_code=>'CEDULA',p_identification=>'1100000000',p_person_type=>'N',
        p_first_name=>'Eva',p_last_name=>'Paz');
    ASSERT other.client_id<>cust.client_id AND other.person_id<>cust.person_id;
    ASSERT (SELECT legal_name FROM public.resolve_person(
        b.user_id,b.company_id,b.profile_id,'CEDULA','1100000000'))='Eva Paz';
    ASSERT NOT EXISTS (SELECT FROM public.resolve_person(
        b.user_id,b.company_id,b.profile_id,'RUC','1100000000001'));
    BEGIN
        PERFORM public.add_person_identification(b.user_id,b.company_id,b.profile_id,cust.person_id,
            'CEDULA','1100000000','RUC','1100000000001',true);
        RAISE EXCEPTION 'B vinculó un documento a una persona de A';
    EXCEPTION WHEN SQLSTATE 'N4003' THEN NULL;
    END;
    ASSERT public.add_person_identification(b.user_id,b.company_id,b.profile_id,other.person_id,
        'CEDULA','1100000000','RUC','1100000000001',true) <> linked;
    BEGIN
        PERFORM public.update_client(b.user_id,b.company_id,b.profile_id,other.client_id,
            jsonb_build_object('default_billing_identification_id',linked));
        RAISE EXCEPTION 'Se facturó con el RUC de otra empresa';
    EXCEPTION WHEN SQLSTATE 'N4003' THEN NULL;
    END;
    UPDATE public.person SET legal_name='Eva Paz B', status='I' WHERE person_id=other.person_id;
    ASSERT (SELECT legal_name FROM public.resolve_person(
        a.user_id,a.company_id,a.profile_id,'CEDULA','1100000000'))='Eva María Paz';
    ASSERT public.set_profile_delegation(a.user_id, a.company_id, a.profile_id, a.profile_id, restricted, true) = 'ASSIGN';
    PERFORM public.create_company_invitation(a.user_id, a.company_id, a.profile_id, restricted,
        'eva@example.test', 'CEDULA', '1100000000', 'No cambiar', 'Nombre', sha256('eva-inv'));
    SELECT acc.user_id, inv.person_id INTO STRICT staff
    FROM public.accept_company_invitation(sha256('eva-inv'), NULL, 'fixture-hash') acc
    JOIN public.company_invitation inv ON inv.company_id = acc.company_id AND inv.token_hash = sha256('eva-inv');
    ASSERT staff.person_id=cust.person_id AND
        (SELECT legal_name FROM public.person WHERE person_id=staff.person_id)='Eva María Paz';
    -- La cuenta no hereda los teléfonos comerciales de ninguna empresa.
    ASSERT (SELECT phone IS NULL AND must_update AND NOT requires_new_password FROM public.app_user WHERE user_id=staff.user_id);
    UPDATE public.app_user SET phone='+593 99 000 0000' WHERE user_id=staff.user_id;
    ASSERT (SELECT phone FROM public.client WHERE client_id=cust.client_id)='099';
    BEGIN
        PERFORM public.create_client(a.user_id,a.company_id,a.profile_id,'Quito','09','e@example.test',
            p_type_code=>'PASAPORTE',p_identification=>'FAIL123',p_person_type=>'N',
            p_first_name=>'Prueba',p_last_name=>'Fallida',p_credit_limit=>-1);
        RAISE EXCEPTION 'Se aceptó crédito negativo';
    EXCEPTION WHEN check_violation THEN NULL;
    END;
    ASSERT NOT EXISTS (SELECT FROM public.person WHERE legal_name='Prueba Fallida');
    ASSERT NOT EXISTS (SELECT FROM public.person_identification WHERE identification='FAIL123');
    BEGIN
        PERFORM public.update_client(b.user_id,b.company_id,b.profile_id,cust.client_id,'{"phone":"099"}');
        RAISE EXCEPTION 'Se editó el cliente de otra empresa';
    EXCEPTION WHEN SQLSTATE 'N2001' THEN NULL;
    END;
    SELECT person_identification_id INTO other_doc FROM public.person_identification WHERE person_id=a.person_id;
    BEGIN
        PERFORM public.update_client(a.user_id,a.company_id,a.profile_id,cust.client_id,
            jsonb_build_object('default_billing_identification_id',other_doc));
        RAISE EXCEPTION 'Se aceptó el documento de otra persona';
    EXCEPTION WHEN SQLSTATE 'N4003' THEN NULL;
    END;
    ASSERT public.update_client(a.user_id,a.company_id,a.profile_id,cust.client_id,
        jsonb_build_object('phone','011','remarks',NULL,'default_billing_identification_id',linked))='UPDATE';
    ASSERT public.update_client(a.user_id,a.company_id,a.profile_id,cust.client_id,'{"phone":"011"}')='NOOP';
    ASSERT (SELECT phone FROM public.client WHERE client_id=other.client_id)='088';
    ASSERT (SELECT phone FROM public.client WHERE client_id=cust.client_id)='011';
    ASSERT (SELECT phone FROM public.app_user WHERE user_id=staff.user_id)='+593 99 000 0000';

    BEGIN
        PERFORM public.create_company_invitation(a.user_id,a.company_id,a.profile_id,restricted,
            'generic@example.test','CONSUMIDOR_FINAL','9999999999999','Nombre','Genérico', sha256('gen-inv'));
        RAISE EXCEPTION 'Se permitió invitar con consumidor final';
    EXCEPTION WHEN SQLSTATE 'N1001' THEN NULL;
    END;
    BEGIN
        PERFORM public.update_client(a.user_id,a.company_id,a.profile_id,cust.client_id,'{"status":"I"}');
        RAISE EXCEPTION 'Se cambió el estado a través de un parche comercial';
    EXCEPTION WHEN SQLSTATE 'N1001' THEN NULL;
    END;
    UPDATE public.identification_type SET is_billing_allowed=false WHERE code='RUC';
    ASSERT public.update_client(a.user_id,a.company_id,a.profile_id,cust.client_id,'{"email":"new@example.test"}')='UPDATE';
    ASSERT (SELECT default_billing_identification_id FROM public.client WHERE client_id=cust.client_id)=linked;
    ASSERT public.deactivate_client(a.user_id,a.company_id,a.profile_id,cust.client_id)='DEACTIVATE';
    ASSERT public.deactivate_client(a.user_id,a.company_id,a.profile_id,cust.client_id)='NOOP';
    UPDATE public.identification_type SET is_billing_allowed=true WHERE code='RUC';
    BEGIN
        PERFORM public.create_client(a.user_id,a.company_id,a.profile_id,'Quito','09','c@example.test',
            cust.person_id,linked);
        RAISE EXCEPTION 'Se duplicó un cliente inactivo';
    EXCEPTION WHEN SQLSTATE 'N4001' THEN NULL;
    END;
    UPDATE public.permission SET status='I' WHERE code='client.reactivate';
    BEGIN
        PERFORM public.reactivate_client(a.user_id,a.company_id,a.profile_id,cust.client_id);
        RAISE EXCEPTION 'Se reactivó sin permiso';
    EXCEPTION WHEN SQLSTATE 'N3001' THEN NULL;
    END;
    UPDATE public.permission SET status='A' WHERE code='client.reactivate';
    UPDATE public.identification_type SET is_billing_allowed=false WHERE code='RUC';
    BEGIN
        PERFORM public.reactivate_client(a.user_id,a.company_id,a.profile_id,cust.client_id);
        RAISE EXCEPTION 'Se reactivó con un documento no facturable';
    EXCEPTION WHEN SQLSTATE 'N4003' THEN NULL;
    END;
    UPDATE public.identification_type SET is_billing_allowed=true WHERE code='RUC';
    ASSERT public.reactivate_client(a.user_id,a.company_id,a.profile_id,cust.client_id)='REACTIVATE';
    ASSERT public.reactivate_client(a.user_id,a.company_id,a.profile_id,cust.client_id)='NOOP';
    ASSERT EXISTS (SELECT FROM public.client WHERE client_id=cust.client_id AND status='A'
        AND phone='011' AND credit_limit=1200 AND payment_term_days=30 AND remarks IS NULL);
    PERFORM public.create_client(a.user_id,a.company_id,a.profile_id,'Quito','09','p@example.test',
        p_type_code=>'RUC',p_identification=>'1791234567001',p_person_type=>'P',p_legal_name=>'Entidad de prueba');
    PERFORM public.create_client(a.user_id,a.company_id,a.profile_id,'Quito','09','j@example.test',
        p_type_code=>'RUC',p_identification=>'1791234568001',p_person_type=>'J',p_legal_name=>'Sociedad de prueba');
    BEGIN
        PERFORM public.create_client(a.user_id,a.company_id,a.profile_id,'Quito','09','x@example.test',
            p_type_code=>'CEDULA',p_identification=>'1100000000',p_person_type=>'N');
        RAISE EXCEPTION 'Se duplicó el alta manual de una persona existente en la misma empresa';
    EXCEPTION WHEN SQLSTATE 'N4001' THEN NULL;
    END;
    UPDATE public.identification_type SET status='I' WHERE code='RUC';
    BEGIN
        PERFORM public.resolve_person(a.user_id,a.company_id,a.profile_id,'RUC','1791234567001');
        RAISE EXCEPTION 'Se consultó un tipo inactivo';
    EXCEPTION WHEN SQLSTATE 'N2002' THEN NULL;
    END;
    UPDATE public.identification_type SET status='A' WHERE code='RUC';

    -- Corrección auditada de ficha local (person.update + person_audit).
    DECLARE
        audit_row record;
        entity_person uuid;
        commercial_only uuid;
        audit_count_before bigint;
        account_first text;
    BEGIN
        SELECT first_name INTO STRICT account_first FROM public.app_user WHERE user_id = staff.user_id;
        INSERT INTO public.profile (company_id, name, created_by)
        VALUES (a.company_id, 'COMERCIAL', 'test') RETURNING profile_id INTO commercial_only;
        INSERT INTO public.profile_permission (profile_id, permission_id, created_by)
        SELECT commercial_only, permission_id, 'test' FROM public.permission WHERE code = 'client.update';
        INSERT INTO public.user_profile (company_id, user_id, profile_id, created_by)
        VALUES (a.company_id, a.user_id, commercial_only, 'test');
        UPDATE public.user_session SET revoked_at = clock_timestamp()
        WHERE user_id = a.user_id AND revoked_at IS NULL;
        INSERT INTO public.user_session (user_id, session_scope, company_id, profile_id, token_hash, expires_at)
        VALUES (a.user_id, 'COMPANY', a.company_id, commercial_only, sha256(uuid_send(commercial_only)), statement_timestamp() + interval '1 hour');
        BEGIN
            PERFORM public.update_person(a.user_id, a.company_id, commercial_only, cust.person_id, '{"first_name":"No"}');
            RAISE EXCEPTION 'Un perfil con solo client.update corrigió la ficha local';
        EXCEPTION WHEN SQLSTATE 'N3001' THEN NULL;
        END;

        UPDATE public.user_session SET revoked_at = clock_timestamp()
        WHERE user_id = a.user_id AND revoked_at IS NULL;
        INSERT INTO public.user_session (user_id, session_scope, company_id, profile_id, token_hash, expires_at)
        VALUES (a.user_id, 'COMPANY', a.company_id, a.profile_id, sha256(uuid_send(a.profile_id) || '\x01'::bytea), statement_timestamp() + interval '1 hour');
        -- Persona ajena (de B) y persona inactiva.
        BEGIN
            PERFORM public.update_person(a.user_id, a.company_id, a.profile_id, other.person_id, '{"trade_name":"Ajena"}');
            RAISE EXCEPTION 'Se corrigió una ficha de otra empresa';
        EXCEPTION WHEN SQLSTATE 'N2001' THEN NULL;
        END;
        BEGIN
            PERFORM public.update_person(b.user_id, b.company_id, b.profile_id, other.person_id, '{"trade_name":"Inactiva"}');
            RAISE EXCEPTION 'Se corrigió una persona inactiva';
        EXCEPTION WHEN SQLSTATE 'N2002' THEN NULL;
        END;
        -- Campo no permitido y nombres vacíos o en persona jurídica.
        BEGIN
            PERFORM public.update_person(a.user_id, a.company_id, a.profile_id, cust.person_id, '{"status":"I"}');
            RAISE EXCEPTION 'Se cambió el estado mediante update_person';
        EXCEPTION WHEN SQLSTATE 'N1001' THEN NULL;
        END;
        SELECT person_id INTO STRICT entity_person FROM public.person
        WHERE company_id = a.company_id AND legal_name = 'Sociedad de prueba';
        BEGIN
            PERFORM public.update_person(a.user_id, a.company_id, a.profile_id, entity_person, '{"first_name":"Soc"}');
            RAISE EXCEPTION 'Se aceptó first_name en una persona jurídica';
        EXCEPTION WHEN SQLSTATE 'N1001' THEN NULL;
        END;
        -- NOOP no registra evento en person_audit.
        SELECT count(*) INTO audit_count_before FROM public.person_audit
        WHERE company_id = a.company_id AND person_id = cust.person_id;
        ASSERT public.update_person(a.user_id, a.company_id, a.profile_id, cust.person_id,
            '{"first_name":"Eva","middle_name":"María","last_name":"Paz"}') = 'NOOP';
        ASSERT (SELECT count(*) FROM public.person_audit
                WHERE company_id = a.company_id AND person_id = cust.person_id) = audit_count_before;
        -- Corrección válida: recalcula legal_name, conserva app_user, documentos y empresa B.
        ASSERT public.update_person(a.user_id, a.company_id, a.profile_id, cust.person_id,
            '{"middle_name":"Lucía","trade_name":"Eva L."}') = 'UPDATE';
        SELECT * INTO STRICT audit_row FROM public.person_audit
        WHERE company_id = a.company_id AND person_id = cust.person_id
        ORDER BY person_audit_id DESC LIMIT 1;
        ASSERT audit_row.operation_code = 'UPDATE' AND audit_row.actor = a.user_id::text
            AND audit_row.database_user = session_user
            AND audit_row.previous_values = '{"middle_name":"María","legal_name":"Eva María Paz","trade_name":null}'::jsonb
            AND audit_row.new_values = '{"middle_name":"Lucía","legal_name":"Eva Lucía Paz","trade_name":"Eva L."}'::jsonb;
        ASSERT (SELECT legal_name FROM public.person WHERE person_id = cust.person_id) = 'Eva Lucía Paz';
        ASSERT (SELECT first_name FROM public.app_user WHERE user_id = staff.user_id) = account_first;
        ASSERT (SELECT legal_name FROM public.person WHERE person_id = other.person_id) = 'Eva Paz B';
        ASSERT (SELECT count(*) FROM public.person_identification
                WHERE company_id = a.company_id AND person_id = cust.person_id) = 2;
    END;
END;
$test$;
ROLLBACK;
