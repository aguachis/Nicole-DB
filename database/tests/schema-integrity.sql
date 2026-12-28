-- Base desechable con todas las tablas, semillas y funciones instaladas.
BEGIN;
SET LOCAL plpgsql.check_asserts = on;

DO $test$
DECLARE
    a record;
    b record;
    other_user record;
    violation text;
    invalid_ruc text;
BEGIN
    SELECT * INTO STRICT a FROM public.register_company(
        '099-123.4567 001', 'Empresa A', ' Ana@Example.Test ', 'fixture-hash',
        'CEDULA', '1300000001', 'Ana', 'Luz',
        p_establishment_code => '002', p_emission_point_code => '003');
    ASSERT EXISTS (SELECT FROM public.app_user WHERE user_id = a.user_id
        AND email = 'ana@example.test' AND failed_login_attempts = 0 AND locked_until IS NULL
        AND last_login_at IS NULL AND password_changed_at IS NULL AND email_verified_at IS NULL);
    UPDATE public.app_user SET email_verified_at = clock_timestamp() WHERE user_id = a.user_id;
    ASSERT EXISTS (SELECT FROM public.company WHERE company_id = a.company_id
        AND identification = '0991234567001' AND environment = 'TEST'
        AND currency = 'USD' AND timezone = 'America/Guayaquil' AND language_code = 'es');
    ASSERT EXISTS (SELECT FROM public.company_branch br JOIN public.company_emission_point ep USING (company_branch_id)
        WHERE br.company_id = a.company_id AND br.establishment_code = '002' AND ep.emission_point_code = '003');
    ASSERT (SELECT count(*) FROM public.province) = 24;
    ASSERT (SELECT count(*) FROM public.canton) = 223;
    ASSERT EXISTS (SELECT FROM public.canton WHERE province_code = '08' AND canton_code = '0809' AND name = 'BORBÓN');
    ASSERT EXISTS (SELECT FROM public.canton WHERE province_code = '14' AND canton_code = '1413' AND name = 'SEVILLA DON BOSCO');
    UPDATE public.company_branch SET canton_code = '0101' WHERE company_branch_id = a.company_branch_id;
    ASSERT EXISTS (SELECT FROM public.company_branch br JOIN public.canton ca USING (canton_code)
        JOIN public.province pr USING (province_code)
        WHERE br.company_branch_id = a.company_branch_id AND pr.province_code = '01' AND ca.name = 'CUENCA');
    BEGIN
        UPDATE public.company_branch SET canton_code = '9999' WHERE company_branch_id = a.company_branch_id;
        RAISE EXCEPTION 'Se asignó un cantón inexistente';
    EXCEPTION WHEN foreign_key_violation THEN NULL;
    END;

    -- Los dos caminos de alta deben respetar la misma cuenta, incluso con otro correo.
    BEGIN
        PERFORM public.register_company('0991234568001', 'Empresa B', 'otro@example.test',
            'fixture-hash', 'CEDULA', '1300000001', 'Ana', 'Luz');
        RAISE EXCEPTION 'Se duplicó la cuenta durante el registro de la empresa';
    EXCEPTION WHEN unique_violation THEN
        GET STACKED DIAGNOSTICS violation = CONSTRAINT_NAME;
        ASSERT violation = 'uq_app_user_person';
    END;
    BEGIN
        PERFORM public.create_user(a.user_id, a.company_id, a.profile_id, a.profile_id,
            'otro@example.test', 'fixture-hash', 'CEDULA', '1300000001');
        RAISE EXCEPTION 'Se duplicó la cuenta durante el alta de usuario';
    EXCEPTION WHEN unique_violation THEN
        GET STACKED DIAGNOSTICS violation = CONSTRAINT_NAME;
        ASSERT violation = 'uq_app_user_person';
    END;
    SELECT * INTO STRICT b FROM public.register_company_for_user(a.user_id, '0991234568001', 'Empresa B');
    ASSERT a.person_id = b.person_id AND a.user_id = b.user_id AND a.company_id <> b.company_id;
    ASSERT (SELECT count(*) FROM public.list_session_profiles(a.user_id)) = 2;

    -- La unicidad del perfil se limita a cada empresa.
    INSERT INTO public.profile (company_id, name, created_by)
    VALUES (a.company_id, 'Crédito', 'test'), (b.company_id, 'CRÉDITO', 'test');
    BEGIN
        INSERT INTO public.profile (company_id, name, created_by) VALUES (a.company_id, 'crédito', 'test');
        RAISE EXCEPTION 'Se duplicó un perfil cambiando mayúsculas';
    EXCEPTION WHEN unique_violation THEN
        GET STACKED DIAGNOSTICS violation = CONSTRAINT_NAME;
        ASSERT violation = 'uq_profile_company_name';
    END;

    FOREACH invalid_ruc IN ARRAY ARRAY[NULL, '', '1300000001', '099123456700X', '09912345670012'] LOOP
        BEGIN
            PERFORM public.register_company_for_user(a.user_id, invalid_ruc, 'Empresa inválida');
            RAISE EXCEPTION 'Se aceptó el RUC %', invalid_ruc;
        EXCEPTION WHEN SQLSTATE 'N1001' THEN NULL;
        END;
    END LOOP;
    BEGIN
        PERFORM public.register_company_for_user(a.user_id, '0991234567001', 'Empresa duplicada');
        RAISE EXCEPTION 'Se duplicó un RUC normalizado';
    EXCEPTION WHEN unique_violation THEN
        GET STACKED DIAGNOSTICS violation = CONSTRAINT_NAME;
        ASSERT violation = 'uq_company_identification';
    END;

    -- Las restricciones también se aplican a escrituras directas.
    BEGIN
        UPDATE public.company SET identification = '099123456700X' WHERE company_id = a.company_id;
        RAISE EXCEPTION 'Se guardó un RUC con letras';
    EXCEPTION WHEN check_violation THEN NULL;
    END;
    BEGIN
        UPDATE public.company SET environment = 'OTRO' WHERE company_id = a.company_id;
        RAISE EXCEPTION 'Se guardó un ambiente desconocido';
    EXCEPTION WHEN check_violation THEN NULL;
    END;
    BEGIN
        UPDATE public.app_user SET email = 'Ana@Example.Test' WHERE user_id = a.user_id;
        RAISE EXCEPTION 'Se almacenó un correo sin normalizar';
    EXCEPTION WHEN check_violation THEN NULL;
    END;
    BEGIN
        UPDATE public.app_user SET failed_login_attempts = -1 WHERE user_id = a.user_id;
        RAISE EXCEPTION 'Se aceptaron intentos negativos';
    EXCEPTION WHEN check_violation THEN NULL;
    END;

    SELECT * INTO STRICT other_user FROM public.register_company(
        '0991234569001', 'Empresa C', 'c@example.test', 'fixture-hash', 'CEDULA', '1300000002', 'Lía', 'Paz');
    UPDATE public.app_user SET email_verified_at = clock_timestamp() WHERE user_id = other_user.user_id;
    INSERT INTO public.profile_permission (profile_id, permission_id, created_by)
    SELECT other_user.profile_id, permission_id, 'test' FROM public.permission WHERE code = 'company.access.assign';
    UPDATE public.app_user SET locked_until = statement_timestamp() + interval '1 hour' WHERE user_id = a.user_id;
    ASSERT NOT EXISTS (SELECT FROM public.list_session_profiles(a.user_id));
    ASSERT NOT public.has_effective_permission(a.user_id, b.company_id, b.profile_id, 'client.read');
    BEGIN
        PERFORM public.register_company_for_user(a.user_id, '0991234570001', 'Empresa D');
        RAISE EXCEPTION 'Una cuenta bloqueada registró otra empresa';
    EXCEPTION WHEN SQLSTATE 'N3001' THEN NULL;
    END;
    BEGIN
        PERFORM public.assign_company_access(other_user.user_id, other_user.company_id, other_user.profile_id,
                                             a.user_id, other_user.profile_id, true);
        RAISE EXCEPTION 'Se vinculó una cuenta temporalmente bloqueada';
    EXCEPTION WHEN SQLSTATE 'N4003' THEN NULL;
    END;
    UPDATE public.app_user SET locked_until = statement_timestamp() - interval '1 second' WHERE user_id = a.user_id;
    ASSERT (SELECT count(*) FROM public.list_session_profiles(a.user_id)) = 2;
    ASSERT public.has_effective_permission(a.user_id, b.company_id, b.profile_id, 'client.read');
    UPDATE public.app_user SET is_blocked = true WHERE user_id = a.user_id;
    ASSERT NOT EXISTS (SELECT FROM public.list_session_profiles(a.user_id));
END;
$test$;
ROLLBACK;
