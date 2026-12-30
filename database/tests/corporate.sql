-- Solo en una base desechable con tablas, semillas y funciones de PostgreSQL.
BEGIN;
SET LOCAL plpgsql.check_asserts = on;
\ir fixtures/platform-admin.sql
CREATE FUNCTION pg_temp.login_as(p_user uuid, p_company uuid, p_profile uuid)
RETURNS void LANGUAGE plpgsql AS $$
DECLARE
    proof bytea := sha256(uuid_send(gen_random_uuid()));
BEGIN
    ASSERT public.finish_login(p_user, (SELECT credential_version FROM public.app_user WHERE user_id = p_user),
                               true, proof) = 'SELECT_PROFILE';
    ASSERT EXISTS (SELECT FROM public.open_session(proof, p_company, p_profile, sha256(uuid_send(gen_random_uuid()))));
END;
$$;

DO $test$
DECLARE
    a record;
    b record;
    c record;
    outsider record;
    reader uuid;
    second_profile uuid;
    new_branch uuid;
    accounts integer;
BEGIN
    ASSERT NOT EXISTS (
        SELECT FROM pg_proc p
        CROSS JOIN LATERAL aclexplode(coalesce(p.proacl, acldefault('f', p.proowner))) acl
        WHERE p.pronamespace = 'public'::regnamespace AND p.proname IN (
            'list_session_profiles', 'list_company_branches', 'register_company_for_user',
            'revoke_company_access', 'set_company_access_blocked', 'set_company_parent', 'get_company_hierarchy'
        ) AND acl.grantee = 0 AND acl.privilege_type = 'EXECUTE'
    );
    SELECT count(*) INTO accounts FROM public.app_user;
    SELECT * INTO STRICT a FROM public.register_company('1791000000001', 'Grupo A', 'corp-a@example.test',
        'fixture-hash', 'CEDULA', '1200000001', 'Ana', 'Ruiz');
    ASSERT NOT EXISTS (SELECT FROM public.company_approval WHERE company_id = a.company_id);
    PERFORM public.approve_company(sha256('platform-fixture'), a.company_id);
    UPDATE public.app_user SET email_verified_at = clock_timestamp() WHERE user_id = a.user_id;
    ASSERT (SELECT count(*) FROM public.list_session_profiles(a.user_id)) = 1;
    ASSERT (SELECT parent_company_id IS NULL FROM public.company WHERE company_id = a.company_id);
    SELECT * INTO STRICT b FROM public.register_company_for_user(a.user_id, '1791000001001', 'Empresa B');
    ASSERT NOT EXISTS (SELECT FROM public.company_approval WHERE company_id = b.company_id);
    ASSERT (SELECT count(*) = 2 AND bool_and(name = 'ADMIN' AND status = 'A')
            FROM public.profile WHERE company_id IN (a.company_id, b.company_id));
    ASSERT (SELECT count(*) = 2 AND bool_and(user_id = a.user_id AND status = 'A')
            FROM public.user_profile WHERE company_id IN (a.company_id, b.company_id));
    ASSERT NOT EXISTS (SELECT FROM public.user_platform_role WHERE user_id = a.user_id);
    PERFORM public.approve_company(sha256('platform-fixture'), b.company_id);
    SELECT * INTO STRICT c FROM public.register_company_for_user(a.user_id, '1791000002001', 'Empresa C');
    PERFORM public.approve_company(sha256('platform-fixture'), c.company_id);
    ASSERT a.user_id = b.user_id AND b.user_id = c.user_id AND a.person_id <> c.person_id;
    ASSERT (SELECT count(DISTINCT person_id) FROM public.user_company WHERE user_id=a.user_id)=3;
    ASSERT (SELECT count(*) FROM public.company co JOIN public.user_company uc
        ON (uc.company_id,uc.person_id)=(co.company_id,co.representative_id)
        WHERE uc.user_id=a.user_id)=3;
    ASSERT (SELECT count(*) FROM public.app_user) = accounts + 1;
    ASSERT (SELECT count(*) FROM public.list_session_profiles(a.user_id)) = 3;
    PERFORM pg_temp.login_as(a.user_id, b.company_id, b.profile_id);
    PERFORM public.complete_company_setup(a.user_id, b.company_id, b.profile_id,
        '{"representative_type_code":"CEDULA","representative_identification":"1200000001",
          "main_address":"Centro","branch_phone":"01","province_code":"01","canton_code":"0101",
          "taxpayer_type_id":"S","tax_regime_code":"GENERAL","is_accounting_required":false,
          "is_special_taxpayer":false,"is_withholding_agent":false,"is_qualified_artisan":false}',
        'CEDULA', '1200000001');
    PERFORM pg_temp.login_as(a.user_id, c.company_id, c.profile_id);
    PERFORM public.complete_company_setup(a.user_id, c.company_id, c.profile_id,
        '{"representative_type_code":"CEDULA","representative_identification":"1200000001",
          "main_address":"Centro","branch_phone":"01","province_code":"01","canton_code":"0101",
          "taxpayer_type_id":"S","tax_regime_code":"GENERAL","is_accounting_required":false,
          "is_special_taxpayer":false,"is_withholding_agent":false,"is_qualified_artisan":false}',
        'CEDULA', '1200000001');
    PERFORM pg_temp.login_as(a.user_id, a.company_id, a.profile_id);
    PERFORM public.complete_company_setup(a.user_id, a.company_id, a.profile_id,
        '{"main_address":"Centro","branch_phone":"01","province_code":"01","canton_code":"0101",
          "taxpayer_type_id":"S","tax_regime_code":"GENERAL","is_accounting_required":false,
          "is_special_taxpayer":false,"is_withholding_agent":false,"is_qualified_artisan":false}');
    ASSERT (SELECT company_emission_point_id FROM public.list_company_branches(a.user_id, a.company_id, a.profile_id))
        = a.company_emission_point_id;
    ASSERT NOT public.has_effective_permission(a.user_id, b.company_id, a.profile_id, 'client.create');
    ASSERT NOT public.has_effective_permission(a.user_id, b.company_id, b.profile_id, 'company.access.assign');
    SELECT * INTO STRICT outsider FROM public.register_company('1791000003001', 'Externa', 'corp-d@example.test',
        'fixture-hash', 'CEDULA', '1200000002', 'Isa', 'Mora');
    PERFORM public.approve_company(sha256('platform-fixture'), outsider.company_id);
    UPDATE public.app_user SET email_verified_at = clock_timestamp() WHERE user_id = outsider.user_id;
    PERFORM pg_temp.login_as(outsider.user_id, outsider.company_id, outsider.profile_id);
    PERFORM public.complete_company_setup(outsider.user_id, outsider.company_id, outsider.profile_id,
        '{"main_address":"Centro","branch_phone":"01","province_code":"01","canton_code":"0101",
          "taxpayer_type_id":"S","tax_regime_code":"GENERAL","is_accounting_required":false,
          "is_special_taxpayer":false,"is_withholding_agent":false,"is_qualified_artisan":false}');
    PERFORM pg_temp.login_as(a.user_id, b.company_id, b.profile_id);
    ASSERT public.has_effective_permission(a.user_id, b.company_id, b.profile_id, 'company.access.assign');
    ASSERT public.has_effective_permission(a.user_id, b.company_id, b.profile_id, 'company.access.revoke');
    ASSERT NOT public.has_effective_permission(a.user_id, b.company_id, b.profile_id, 'company.hierarchy.read');
    BEGIN
        PERFORM public.set_company_parent(a.user_id, b.company_id, b.profile_id, a.company_id, a.profile_id);
        RAISE EXCEPTION 'ADMIN recibió permisos de jerarquía automáticamente';
    EXCEPTION WHEN SQLSTATE 'N3001' THEN NULL;
    END;
    BEGIN
        INSERT INTO public.user_profile (user_id, company_id, profile_id, created_by)
        VALUES (outsider.user_id, b.company_id, b.profile_id, 'test');
        RAISE EXCEPTION 'Se asignó un perfil sin vinculación empresarial';
    EXCEPTION WHEN foreign_key_violation THEN NULL;
    END;

    -- El propietario habilita expresamente estos tres perfiles, solo para la prueba.
    INSERT INTO public.profile_permission (profile_id, permission_id, created_by)
    SELECT pr.profile_id, pm.permission_id, 'test'
    FROM public.profile pr CROSS JOIN public.permission pm
    WHERE pr.profile_id IN (a.profile_id, b.profile_id, c.profile_id)
      AND pm.code IN ('company.hierarchy.read','company.hierarchy.manage');
    BEGIN
        PERFORM public.set_company_parent(a.user_id, b.company_id, b.profile_id, outsider.company_id, outsider.profile_id);
        RAISE EXCEPTION 'Se vinculó una matriz sin permiso';
    EXCEPTION WHEN SQLSTATE 'N3001' THEN NULL;
    END;
    ASSERT public.set_company_parent(a.user_id,b.company_id,b.profile_id,a.company_id,a.profile_id) = 'LINK';
    -- Aunque conozca los UUID, el usuario externo no tiene estos perfiles.
    BEGIN
        PERFORM public.get_company_hierarchy(outsider.user_id,a.company_id,a.profile_id,ARRAY[b.profile_id]);
        RAISE EXCEPTION 'Se expuso una jerarquía ajena';
    EXCEPTION WHEN SQLSTATE 'N3001' THEN NULL;
    END;
    PERFORM pg_temp.login_as(a.user_id, c.company_id, c.profile_id);
    ASSERT public.set_company_parent(a.user_id,c.company_id,c.profile_id,b.company_id,b.profile_id) = 'LINK';
    ASSERT public.set_company_parent(a.user_id,c.company_id,c.profile_id,b.company_id,b.profile_id) = 'NOOP';
    PERFORM pg_temp.login_as(a.user_id, a.company_id, a.profile_id);
    ASSERT (SELECT count(*) FROM public.get_company_hierarchy(a.user_id,a.company_id,a.profile_id)) = 1;
    ASSERT (SELECT count(*) FROM public.get_company_hierarchy(
        a.user_id,a.company_id,a.profile_id,ARRAY[c.profile_id])) = 1;
    ASSERT (SELECT depth FROM public.get_company_hierarchy(
        a.user_id,a.company_id,a.profile_id,ARRAY[b.profile_id,c.profile_id]) WHERE company_id=c.company_id) = 2;
    BEGIN
        PERFORM public.set_company_parent(a.user_id,a.company_id,a.profile_id,c.company_id,c.profile_id);
        RAISE EXCEPTION 'Se aceptó un ciclo indirecto';
    EXCEPTION WHEN SQLSTATE 'N4003' THEN NULL;
    END;
    BEGIN
        UPDATE public.company SET parent_company_id = company_id WHERE company_id = a.company_id;
        RAISE EXCEPTION 'Se aceptó una autorreferencia';
    EXCEPTION WHEN check_violation THEN NULL;
    END;
    BEGIN
        UPDATE public.company SET parent_company_id = CASE company_id
            WHEN a.company_id THEN outsider.company_id ELSE a.company_id END
        WHERE company_id IN (a.company_id, outsider.company_id);
        RAISE EXCEPTION 'Se aceptó un ciclo en una actualización de varias filas';
    EXCEPTION WHEN SQLSTATE 'N4003' THEN NULL;
    END;
    PERFORM pg_temp.login_as(a.user_id, c.company_id, c.profile_id);
    BEGIN
        PERFORM public.set_company_parent(a.user_id,c.company_id,c.profile_id,a.company_id,a.profile_id);
        RAISE EXCEPTION 'Se omitió la autorización de la matriz anterior';
    EXCEPTION WHEN SQLSTATE 'N3001' THEN NULL;
    END;
    ASSERT public.set_company_parent(a.user_id,c.company_id,c.profile_id,a.company_id,a.profile_id,b.profile_id) = 'REPARENT';
    ASSERT public.set_company_parent(a.user_id,c.company_id,c.profile_id,NULL,NULL,a.profile_id) = 'UNLINK';
    ASSERT (SELECT count(*) FROM public.company_hierarchy_audit WHERE company_id = c.company_id) = 3;
    ASSERT EXISTS (SELECT FROM public.company_hierarchy_audit WHERE company_id = c.company_id
        AND previous_parent_id = b.company_id AND new_parent_id = a.company_id AND actor = a.user_id::text);
    BEGIN
        DELETE FROM public.company_hierarchy_audit WHERE company_id = c.company_id;
        RAISE EXCEPTION 'Se pudo borrar el historial';
    EXCEPTION WHEN SQLSTATE 'N4003' THEN NULL;
    END;

    INSERT INTO public.profile (company_id, name, created_by) VALUES (b.company_id,'Lector','test')
    RETURNING profile_id INTO reader;
    INSERT INTO public.profile (company_id, name, created_by) VALUES (b.company_id,'Otro','test')
    RETURNING profile_id INTO second_profile;
    INSERT INTO public.profile_permission (profile_id, permission_id, created_by)
    SELECT reader, permission_id, 'test' FROM public.permission WHERE code IN ('client.read','company.read');
    -- Configurar delegaciones en la sesión de la empresa B.
    PERFORM pg_temp.login_as(a.user_id, b.company_id, b.profile_id);
    ASSERT public.set_profile_delegation(a.user_id, b.company_id, b.profile_id, b.profile_id, reader, true) = 'ASSIGN';
    ASSERT public.set_profile_delegation(a.user_id, b.company_id, b.profile_id, b.profile_id, second_profile, true) = 'ASSIGN';

    -- El permiso de acceso local no sustituye a la delegación.
    BEGIN
        PERFORM public.create_company_invitation(outsider.user_id, outsider.company_id, outsider.profile_id,
            outsider.profile_id, 'x@example.test', 'CEDULA', '1200000098', 'No', 'Perm', sha256('out-inv'));
        RAISE EXCEPTION 'Se invitó sin delegación vigente';
    EXCEPTION WHEN SQLSTATE 'N3001' THEN NULL;
    END;
    INSERT INTO public.profile_permission (profile_id, permission_id, created_by)
    SELECT second_profile, permission_id, 'test' FROM public.permission
    WHERE code IN ('profile.assign','user.create');
    INSERT INTO public.user_profile (user_id,company_id,profile_id,created_by)
    VALUES (a.user_id,b.company_id,second_profile,'test');
    PERFORM pg_temp.login_as(a.user_id, b.company_id, second_profile);
    BEGIN
        PERFORM public.create_company_invitation(a.user_id,b.company_id,second_profile,b.profile_id,
            'extra@example.test','CEDULA','1200000003','Ana','Sol', sha256('extra-inv'));
        RAISE EXCEPTION 'Se delegó un perfil sin autorización en la matriz';
    EXCEPTION WHEN SQLSTATE 'N3001' THEN NULL;
    END;
    PERFORM pg_temp.login_as(a.user_id, b.company_id, b.profile_id);
    -- Perfil de otra empresa rechazado.
    BEGIN
        PERFORM public.create_company_invitation(a.user_id,b.company_id,b.profile_id,c.profile_id,
            'nope@example.test','CEDULA','1200000002','Out','Sider', sha256('bad-prof'));
        RAISE EXCEPTION 'Se usó un perfil de otra empresa';
    EXCEPTION WHEN SQLSTATE 'N3001' THEN NULL;
    END;
    -- Incorporación mediante invitación aceptada por la cuenta existente (outsider).
    PERFORM pg_temp.login_as(outsider.user_id, outsider.company_id, outsider.profile_id);
    DECLARE
        inv_id uuid;
        out_sess bytea;
    BEGIN
        SELECT token_hash INTO STRICT out_sess FROM public.user_session
        WHERE user_id = outsider.user_id AND revoked_at IS NULL;
        PERFORM pg_temp.login_as(a.user_id, b.company_id, b.profile_id);
        SELECT i.company_invitation_id INTO STRICT inv_id FROM public.create_company_invitation(
            a.user_id, b.company_id, b.profile_id, reader,
            (SELECT email FROM public.app_user WHERE user_id = outsider.user_id),
            'CEDULA', '1200000002', 'Out', 'Sider', sha256('outsider-b-inv')) i;
        ASSERT (SELECT status FROM public.accept_company_invitation(sha256('outsider-b-inv'), out_sess)) = 'ACCEPTED';
    END;
    ASSERT (SELECT person_id FROM public.user_company
        WHERE company_id=b.company_id AND user_id=outsider.user_id) <> outsider.person_id;
    -- No se permite vincular otra cuenta o ficha mientras el vínculo está activo.
    BEGIN
        PERFORM public.create_company_invitation(a.user_id,b.company_id,b.profile_id,reader,
            'otra-cuenta@example.test','CEDULA','1200000002','Out','Sider', sha256('dup-active'));
        RAISE EXCEPTION 'Se permitió invitar a una persona local con vínculo activo';
    EXCEPTION WHEN SQLSTATE 'N4001' THEN NULL;
    END;
    -- La cuenta ya vinculada puede consultar establecimientos nuevos sin asignaciones individuales.
    ASSERT (SELECT company_branch_id FROM public.list_company_branches(
        outsider.user_id, outsider.company_id, outsider.profile_id)) = outsider.company_branch_id;
    PERFORM pg_temp.login_as(outsider.user_id, b.company_id, reader);
    INSERT INTO public.company_branch (company_id, establishment_code, created_by)
    VALUES (b.company_id, '002', 'test') RETURNING company_branch_id INTO new_branch;
    ASSERT EXISTS (SELECT FROM public.list_company_branches(outsider.user_id, b.company_id, reader)
        WHERE company_branch_id = new_branch AND company_emission_point_id IS NULL);
    INSERT INTO public.company_emission_point (company_branch_id, emission_point_code, status, created_by)
    VALUES (new_branch,'001','A','test'), (new_branch,'002','A','test'), (new_branch,'003','I','test');
    ASSERT (SELECT count(*) FROM public.list_company_branches(outsider.user_id, b.company_id, reader)) = 3;
    ASSERT (SELECT count(*) FROM public.list_company_branches(outsider.user_id, b.company_id, reader)
        WHERE company_branch_id = new_branch AND emission_point_code IN ('001','002')) = 2;
    BEGIN
        PERFORM public.list_company_branches(outsider.user_id, outsider.company_id, outsider.profile_id);
        RAISE EXCEPTION 'Se usó otra empresa autorizada fuera de la sesión';
    EXCEPTION WHEN SQLSTATE 'N3001' THEN NULL;
    END;
    BEGIN
        PERFORM public.list_company_branches(outsider.user_id, a.company_id, reader);
        RAISE EXCEPTION 'Se consultaron sucursales de otra empresa';
    EXCEPTION WHEN SQLSTATE 'N3001' THEN NULL;
    END;
    UPDATE public.company_branch SET status = 'I' WHERE company_branch_id = new_branch;
    ASSERT (SELECT company_branch_id FROM public.list_company_branches(
        outsider.user_id, b.company_id, reader)) = b.company_branch_id;
    -- Perfil adicional a miembro activo con notificación.
    ASSERT (SELECT action FROM public.assign_user_profile(a.user_id,b.company_id,b.profile_id,outsider.user_id,reader)) = 'NOOP';
    ASSERT (SELECT action FROM public.assign_user_profile(a.user_id,b.company_id,b.profile_id,outsider.user_id,second_profile)) = 'ASSIGN';
    BEGIN
        PERFORM public.list_company_branches(outsider.user_id, b.company_id, second_profile);
        RAISE EXCEPTION 'Se usó el permiso company.read de otro perfil';
    EXCEPTION WHEN SQLSTATE 'N3001' THEN NULL;
    END;
    ASSERT public.has_effective_permission(outsider.user_id,b.company_id,reader,'client.read');
    ASSERT NOT public.has_effective_permission(outsider.user_id,b.company_id,reader,'client.create');
    ASSERT NOT public.has_effective_permission(outsider.user_id,b.company_id,second_profile,'client.read');
    ASSERT NOT EXISTS (SELECT FROM public.list_session_profiles(outsider.user_id) WHERE company_id=a.company_id);
    ASSERT public.set_company_access_blocked(a.user_id,b.company_id,b.profile_id,outsider.user_id,true,'Revisión interna') = 'BLOCK';
    ASSERT NOT public.has_effective_permission(outsider.user_id,b.company_id,reader,'client.read');
    ASSERT (SELECT count(*) FROM public.list_session_profiles(outsider.user_id)) = 1;
    BEGIN
        PERFORM public.assign_user_profile(a.user_id,b.company_id,b.profile_id,outsider.user_id,reader);
        RAISE EXCEPTION 'Asignar de nuevo permitió saltarse el bloqueo';
    EXCEPTION WHEN SQLSTATE 'N3001' THEN NULL;
    END;
    ASSERT public.set_company_access_blocked(a.user_id,b.company_id,b.profile_id,outsider.user_id,false,'Fin revisión') = 'UNBLOCK';
    ASSERT NOT EXISTS (SELECT FROM nicole_private.active_sessions WHERE user_id = outsider.user_id AND company_id = b.company_id);
    PERFORM pg_temp.login_as(outsider.user_id, b.company_id, reader);
    ASSERT EXISTS (SELECT FROM public.list_company_branches(outsider.user_id, b.company_id, reader));
    ASSERT public.revoke_company_access(a.user_id,b.company_id,b.profile_id,outsider.user_id,'Fin de relación') = 'REVOKE';
    ASSERT public.revoke_company_access(a.user_id,b.company_id,b.profile_id,outsider.user_id,'Repetida') = 'NOOP';
    ASSERT NOT public.has_effective_permission(outsider.user_id,b.company_id,reader,'client.read');
    PERFORM pg_temp.login_as(outsider.user_id, outsider.company_id, outsider.profile_id);
    ASSERT public.has_effective_permission(outsider.user_id,outsider.company_id,outsider.profile_id,'client.create');
    ASSERT (SELECT count(*) FROM public.user_profile_audit WHERE user_id=outsider.user_id
        AND company_id=b.company_id AND operation_code='REVOKE') = 2;
    -- Reincorporación exige nueva invitación aceptada y habilita solo el perfil ofrecido.
    DECLARE
        out_sess bytea;
    BEGIN
        SELECT token_hash INTO STRICT out_sess FROM public.user_session
        WHERE user_id = outsider.user_id AND revoked_at IS NULL;
        PERFORM public.create_company_invitation(
            a.user_id, b.company_id, b.profile_id, reader,
            (SELECT email FROM public.app_user WHERE user_id = outsider.user_id),
            'CEDULA', '1200000002', 'Out', 'Sider', sha256('outsider-rejoin'));
        ASSERT (SELECT status FROM public.accept_company_invitation(sha256('outsider-rejoin'), out_sess)) = 'ACCEPTED';
    END;
    ASSERT (SELECT array_agg(operation_code::text ORDER BY user_company_audit_id)
        FROM public.user_company_audit WHERE user_id = outsider.user_id AND company_id = b.company_id)
        = ARRAY['ASSIGN', 'BLOCK', 'UNBLOCK', 'REVOKE', 'REACTIVATE'];
    ASSERT (SELECT array_agg(operation_code::text ORDER BY user_profile_audit_id)
        FROM public.user_profile_audit WHERE user_id = outsider.user_id AND profile_id = reader)
        = ARRAY['ASSIGN', 'REVOKE', 'REACTIVATE'];
    ASSERT (SELECT count(*) FROM public.user_security_audit WHERE user_id = outsider.user_id
        AND company_id = b.company_id AND operation_code = 'SESSION_REVOKED' AND actor = a.user_id::text) = 2;
    ASSERT NOT EXISTS (SELECT FROM nicole_private.active_sessions WHERE user_id = outsider.user_id AND company_id = b.company_id);
    ASSERT EXISTS (SELECT FROM nicole_private.active_sessions WHERE user_id = outsider.user_id AND company_id = outsider.company_id);
    ASSERT NOT public.has_effective_permission(outsider.user_id, b.company_id, reader, 'company.read');
    PERFORM pg_temp.login_as(outsider.user_id, b.company_id, reader);
    ASSERT EXISTS (SELECT FROM public.list_company_branches(outsider.user_id, b.company_id, reader));
    ASSERT (SELECT count(*) FROM public.list_session_profiles(outsider.user_id)) = 2;
    ASSERT NOT EXISTS (SELECT FROM public.list_session_profiles(outsider.user_id) WHERE profile_id=second_profile);
    -- Una cuenta sustituta ocupa la ficha una vez revocada la vinculación anterior.
    ASSERT public.revoke_company_access(a.user_id,b.company_id,b.profile_id,outsider.user_id,'Reemplazo') = 'REVOKE';
    PERFORM public.create_company_invitation(a.user_id,b.company_id,b.profile_id,reader,
        'sustituta@example.test','CEDULA','1200000002','Isa','Mora', sha256('sustituta-inv'));
    PERFORM public.accept_company_invitation(sha256('sustituta-inv'), NULL, 'fixture-hash');
    BEGIN
        INSERT INTO public.user_company (user_id, company_id, person_id, created_by)
        SELECT outsider.user_id, b.company_id, uc.person_id, 'test'
        FROM public.user_company uc WHERE uc.company_id = b.company_id AND uc.status = 'A' LIMIT 1;
        RAISE EXCEPTION 'Se activaron dos cuentas para la misma persona';
    EXCEPTION WHEN unique_violation THEN
        NULL;
    END;
    UPDATE public.app_user SET is_blocked=true WHERE user_id=outsider.user_id;
    ASSERT NOT EXISTS (SELECT FROM public.list_session_profiles(outsider.user_id));
END;
$test$;
ROLLBACK;
