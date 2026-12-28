-- Solo en una base desechable con tablas, semillas y funciones de PostgreSQL.
BEGIN;
SET LOCAL plpgsql.check_asserts = on;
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
            'list_session_profiles', 'list_company_branches', 'register_company_for_user', 'assign_company_access',
            'revoke_company_access', 'set_company_access_blocked', 'set_company_parent', 'get_company_hierarchy'
        ) AND acl.grantee = 0 AND acl.privilege_type = 'EXECUTE'
    );
    SELECT count(*) INTO accounts FROM public.app_user;
    SELECT * INTO STRICT a FROM public.register_company('1791000000001', 'Grupo A', 'corp-a@example.test',
        'fixture-hash', 'CEDULA', '1200000001', 'Ana', 'Ruiz');
    UPDATE public.app_user SET email_verified_at = clock_timestamp() WHERE user_id = a.user_id;
    ASSERT (SELECT count(*) FROM public.list_session_profiles(a.user_id)) = 1;
    ASSERT (SELECT parent_company_id IS NULL FROM public.company WHERE company_id = a.company_id);
    SELECT * INTO STRICT b FROM public.register_company_for_user(a.user_id, '1791000001001', 'Empresa B');
    SELECT * INTO STRICT c FROM public.register_company_for_user(a.user_id, '1791000002001', 'Empresa C');
    ASSERT a.user_id = b.user_id AND b.user_id = c.user_id AND a.person_id = c.person_id;
    ASSERT (SELECT count(*) FROM public.app_user) = accounts + 1;
    ASSERT (SELECT count(*) FROM public.list_session_profiles(a.user_id)) = 3;
    ASSERT (SELECT company_emission_point_id FROM public.list_company_branches(a.user_id, a.company_id, a.profile_id))
        = a.company_emission_point_id;
    ASSERT NOT public.has_effective_permission(a.user_id, b.company_id, a.profile_id, 'client.create');
    ASSERT NOT public.has_effective_permission(a.user_id, b.company_id, b.profile_id, 'company.access.assign');
    SELECT * INTO STRICT outsider FROM public.register_company('1791000003001', 'Externa', 'corp-d@example.test',
        'fixture-hash', 'CEDULA', '1200000002', 'Isa', 'Mora');
    UPDATE public.app_user SET email_verified_at = clock_timestamp() WHERE user_id = outsider.user_id;
    BEGIN
        PERFORM public.set_company_parent(a.user_id, b.company_id, b.profile_id, a.company_id, a.profile_id);
        RAISE EXCEPTION 'ADMIN recibió permisos corporativos automáticamente';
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
      AND pm.code IN ('company.access.assign','company.access.revoke','company.hierarchy.read','company.hierarchy.manage');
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
    ASSERT public.set_company_parent(a.user_id,c.company_id,c.profile_id,b.company_id,b.profile_id) = 'LINK';
    ASSERT public.set_company_parent(a.user_id,c.company_id,c.profile_id,b.company_id,b.profile_id) = 'NOOP';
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
    BEGIN
        PERFORM public.assign_company_access(outsider.user_id,outsider.company_id,outsider.profile_id,
                                             a.user_id,outsider.profile_id,true);
        RAISE EXCEPTION 'Se otorgó acceso sin company.access.assign';
    EXCEPTION WHEN SQLSTATE 'N3001' THEN NULL;
    END;
    INSERT INTO public.profile_permission (profile_id, permission_id, created_by)
    SELECT second_profile, permission_id, 'test' FROM public.permission
    WHERE code IN ('profile.assign','user.create');
    INSERT INTO public.user_profile (user_id,company_id,profile_id,created_by)
    VALUES (a.user_id,b.company_id,second_profile,'test');
    BEGIN
        PERFORM public.create_user(a.user_id,b.company_id,second_profile,b.profile_id,
            'extra@example.test','fixture-hash','CEDULA','1200000003','Ana','Sol');
        RAISE EXCEPTION 'Se delegaron permisos corporativos desde otro perfil';
    EXCEPTION WHEN SQLSTATE 'N3001' THEN NULL;
    END;
    BEGIN
        PERFORM public.assign_company_access(a.user_id,b.company_id,b.profile_id,outsider.user_id,reader,false);
        RAISE EXCEPTION 'Se vinculó una cuenta sin confirmar';
    EXCEPTION WHEN SQLSTATE 'N4002' THEN NULL;
    END;
    BEGIN
        PERFORM public.assign_company_access(a.user_id,b.company_id,b.profile_id,outsider.user_id,c.profile_id,true);
        RAISE EXCEPTION 'Se usó un perfil de otra empresa';
    EXCEPTION WHEN SQLSTATE 'N4003' THEN NULL;
    END;
    ASSERT public.assign_company_access(a.user_id,b.company_id,b.profile_id,outsider.user_id,reader,true) = 'ASSIGN';
    -- La cuenta ya vinculada puede consultar establecimientos nuevos sin asignaciones individuales.
    INSERT INTO public.company_branch (company_id, establishment_code, created_by)
    VALUES (b.company_id, '002', 'test') RETURNING company_branch_id INTO new_branch;
    ASSERT EXISTS (SELECT FROM public.list_company_branches(outsider.user_id, b.company_id, reader)
        WHERE company_branch_id = new_branch AND company_emission_point_id IS NULL);
    INSERT INTO public.company_emission_point (company_branch_id, emission_point_code, status, created_by)
    VALUES (new_branch,'001','A','test'), (new_branch,'002','A','test'), (new_branch,'003','I','test');
    ASSERT (SELECT count(*) FROM public.list_company_branches(outsider.user_id, b.company_id, reader)) = 3;
    ASSERT (SELECT count(*) FROM public.list_company_branches(outsider.user_id, b.company_id, reader)
        WHERE company_branch_id = new_branch AND emission_point_code IN ('001','002')) = 2;
    ASSERT (SELECT company_branch_id FROM public.list_company_branches(
        outsider.user_id, outsider.company_id, outsider.profile_id)) = outsider.company_branch_id;
    BEGIN
        PERFORM public.list_company_branches(outsider.user_id, a.company_id, reader);
        RAISE EXCEPTION 'Se consultaron sucursales de otra empresa';
    EXCEPTION WHEN SQLSTATE 'N3001' THEN NULL;
    END;
    UPDATE public.company_branch SET status = 'I' WHERE company_branch_id = new_branch;
    ASSERT (SELECT company_branch_id FROM public.list_company_branches(
        outsider.user_id, b.company_id, reader)) = b.company_branch_id;
    INSERT INTO public.user_session (user_id, company_id, profile_id, token_hash, expires_at) VALUES
        (outsider.user_id, b.company_id, reader, decode(repeat('11',32),'hex'), statement_timestamp() + interval '1 hour');
    ASSERT public.assign_company_access(a.user_id,b.company_id,b.profile_id,outsider.user_id,reader,true) = 'NOOP';
    ASSERT public.assign_company_access(a.user_id,b.company_id,b.profile_id,outsider.user_id,second_profile,true) = 'ASSIGN';
    BEGIN
        PERFORM public.list_company_branches(outsider.user_id, b.company_id, second_profile);
        RAISE EXCEPTION 'Se usó el permiso company.read de otro perfil';
    EXCEPTION WHEN SQLSTATE 'N3001' THEN NULL;
    END;
    ASSERT public.has_effective_permission(outsider.user_id,b.company_id,reader,'client.read');
    ASSERT NOT public.has_effective_permission(outsider.user_id,b.company_id,reader,'client.create');
    ASSERT NOT public.has_effective_permission(outsider.user_id,b.company_id,second_profile,'client.read');
    ASSERT NOT EXISTS (SELECT FROM public.list_session_profiles(outsider.user_id) WHERE company_id=a.company_id);
    ASSERT public.set_company_access_blocked(a.user_id,b.company_id,b.profile_id,outsider.user_id,true) = 'BLOCK';
    ASSERT NOT public.has_effective_permission(outsider.user_id,b.company_id,reader,'client.read');
    ASSERT (SELECT count(*) FROM public.list_session_profiles(outsider.user_id)) = 1;
    BEGIN
        PERFORM public.assign_company_access(a.user_id,b.company_id,b.profile_id,outsider.user_id,reader,true);
        RAISE EXCEPTION 'Asignar de nuevo permitió saltarse el bloqueo';
    EXCEPTION WHEN SQLSTATE 'N3001' THEN NULL;
    END;
    ASSERT public.set_company_access_blocked(a.user_id,b.company_id,b.profile_id,outsider.user_id,false) = 'UNBLOCK';
    ASSERT NOT EXISTS (SELECT FROM nicole_private.active_sessions WHERE user_id = outsider.user_id AND company_id = b.company_id);
    ASSERT EXISTS (SELECT FROM public.list_company_branches(outsider.user_id, b.company_id, reader));
    INSERT INTO public.user_session (user_id, company_id, profile_id, token_hash, expires_at)
    VALUES (outsider.user_id, b.company_id, reader, decode(repeat('33',32),'hex'), statement_timestamp() + interval '1 hour');
    ASSERT public.revoke_company_access(a.user_id,b.company_id,b.profile_id,outsider.user_id) = 'REVOKE';
    ASSERT public.revoke_company_access(a.user_id,b.company_id,b.profile_id,outsider.user_id) = 'NOOP';
    ASSERT NOT public.has_effective_permission(outsider.user_id,b.company_id,reader,'client.read');
    ASSERT public.has_effective_permission(outsider.user_id,outsider.company_id,outsider.profile_id,'client.create');
    ASSERT (SELECT count(*) FROM public.user_profile_audit WHERE user_id=outsider.user_id
        AND company_id=b.company_id AND operation_code='REVOKE') = 2;
    -- La única sesión pasa a otra empresa antes de reactivar la vinculación.
    INSERT INTO public.user_session (user_id, company_id, profile_id, token_hash, expires_at)
    VALUES (outsider.user_id, outsider.company_id, outsider.profile_id,
            decode(repeat('22',32),'hex'), statement_timestamp() + interval '1 hour');
    ASSERT public.assign_company_access(a.user_id,b.company_id,b.profile_id,outsider.user_id,reader,true) = 'REACTIVATE';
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
    ASSERT EXISTS (SELECT FROM public.list_company_branches(outsider.user_id, b.company_id, reader));
    ASSERT (SELECT count(*) FROM public.list_session_profiles(outsider.user_id)) = 2;
    ASSERT NOT EXISTS (SELECT FROM public.list_session_profiles(outsider.user_id) WHERE profile_id=second_profile);
    UPDATE public.app_user SET is_blocked=true WHERE user_id=outsider.user_id;
    ASSERT NOT EXISTS (SELECT FROM public.list_session_profiles(outsider.user_id));
END;
$test$;
ROLLBACK;
