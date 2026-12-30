-- Base desechable con todas las tablas, semillas y funciones instaladas.
BEGIN;
SET LOCAL plpgsql.check_asserts = on;
\ir fixtures/platform-admin.sql

DO $tax$
DECLARE
    a record;
    pair record;
    violation text;
    field text;
    number_field text;
    flag text;
BEGIN
    SELECT * INTO STRICT a FROM public.register_company(
        '0991234572001', 'Tributos', 'tax@example.test', 'fixture', 'CEDULA', '1300000003', 'Eva', 'Sol');
    PERFORM public.approve_company(sha256('platform-fixture'), a.company_id);
    ASSERT (SELECT setup_completed_at IS NULL AND taxpayer_type_id IS NULL AND tax_regime_id IS NULL
        AND is_accounting_required IS NULL AND is_special_taxpayer IS NULL AND is_withholding_agent IS NULL
        AND is_qualified_artisan IS NULL AND special_taxpayer_resolution IS NULL
        AND withholding_agent_resolution IS NULL AND artisan_qualification IS NULL
        FROM public.company WHERE company_id = a.company_id);
    ASSERT (SELECT count(*) FROM public.taxpayer_type) = 2;
    ASSERT (SELECT count(*) FROM public.tax_regime) = 4;
    ASSERT (SELECT count(*) FROM public.taxpayer_type_regime) = 6;
    BEGIN
        UPDATE public.company SET taxpayer_type_id = 'J' WHERE company_id = a.company_id;
        RAISE EXCEPTION 'Se aceptó un tipo de persona como tipo de contribuyente';
    EXCEPTION WHEN foreign_key_violation THEN NULL;
    END;
    BEGIN
        UPDATE public.company SET tax_regime_id = uuidv7() WHERE company_id = a.company_id;
        RAISE EXCEPTION 'Se aceptó un régimen desconocido en un borrador parcial';
    EXCEPTION WHEN foreign_key_violation THEN NULL;
    END;
    UPDATE public.company SET taxpayer_type_id = 'N', is_special_taxpayer = true WHERE company_id = a.company_id;
    FOR pair IN SELECT * FROM (VALUES
        ('N','GENERAL',true), ('N','RIMPE_EM',true), ('N','RIMPE_NP',true), ('N','SIMPLIFIED',false),
        ('S','GENERAL',true), ('S','RIMPE_EM',true), ('S','RIMPE_NP',false), ('S','SIMPLIFIED',true)
    ) AS cases(type_id, code, valid) LOOP
        BEGIN
            UPDATE public.company SET taxpayer_type_id = pair.type_id,
                tax_regime_id = (SELECT tax_regime_id FROM public.tax_regime WHERE code = pair.code AND status = 'A')
            WHERE company_id = a.company_id;
            ASSERT pair.valid AND (SELECT tax_regime_id IS NOT NULL AND setup_completed_at IS NULL
                                   FROM public.company WHERE company_id = a.company_id);
        EXCEPTION WHEN foreign_key_violation THEN
            GET STACKED DIAGNOSTICS violation = CONSTRAINT_NAME;
            ASSERT NOT pair.valid AND violation = 'fk_company_taxpayer_type_regime';
        END;
    END LOOP;

    UPDATE public.company SET main_address = 'Centro', is_accounting_required = false, is_special_taxpayer = false,
        is_withholding_agent = false, is_qualified_artisan = false WHERE company_id = a.company_id;
    FOREACH field IN ARRAY ARRAY['taxpayer_type_id', 'tax_regime_id', 'is_accounting_required',
        'is_special_taxpayer', 'is_withholding_agent', 'is_qualified_artisan'] LOOP
        BEGIN
            EXECUTE format('UPDATE public.company SET %I = NULL, setup_completed_at = now(),
                            setup_completed_by = $2 WHERE company_id = $1', field) USING a.company_id, a.user_id;
            RAISE EXCEPTION 'Se finalizó sin %', field;
        EXCEPTION WHEN check_violation THEN
            GET STACKED DIAGNOSTICS violation = CONSTRAINT_NAME;
            ASSERT violation = 'ck_company_tax_setup';
        END;
    END LOOP;
    UPDATE public.company SET setup_completed_at = now(), setup_completed_by = a.user_id WHERE company_id = a.company_id;
    FOR flag, number_field IN VALUES
        ('is_special_taxpayer','special_taxpayer_resolution'),
        ('is_withholding_agent','withholding_agent_resolution'),
        ('is_qualified_artisan','artisan_qualification')
    LOOP
        BEGIN
            EXECUTE format('UPDATE public.company SET %I = $2 WHERE company_id = $1', number_field)
                USING a.company_id, '001';
            RAISE EXCEPTION 'Se aceptó % con respuesta negativa', number_field;
        EXCEPTION WHEN check_violation THEN NULL;
        END;
        BEGIN
            EXECUTE format('UPDATE public.company SET %I = true WHERE company_id = $1', flag) USING a.company_id;
            RAISE EXCEPTION 'Se aceptó % sin su número', flag;
        EXCEPTION WHEN check_violation THEN NULL;
        END;
        BEGIN
            EXECUTE format('UPDATE public.company SET %I = true, %I = $2 WHERE company_id = $1', flag, number_field)
                USING a.company_id, E' \t';
            RAISE EXCEPTION 'Se aceptó % en blanco', number_field;
        EXCEPTION WHEN check_violation THEN NULL;
        END;
        EXECUTE format('UPDATE public.company SET %I = true, %I = $2 WHERE company_id = $1', flag, number_field)
            USING a.company_id, '001';
    END LOOP;
END;
$tax$;

DO $test$
DECLARE
    a record;
    b record;
    other_user record;
    violation text;
    invalid_ruc text;
    invalid_code text;
    local_representative uuid;
BEGIN
    SELECT * INTO STRICT a FROM public.register_company(
        '099-123.4567 001', 'Empresa A', ' Ana@Example.Test ', 'fixture-hash',
        'CEDULA', '1300000001', 'Ana', 'Luz',
        p_establishment_code => '002', p_emission_point_code => '003');
    PERFORM public.approve_company(sha256('platform-fixture'), a.company_id);
    ASSERT EXISTS (SELECT FROM public.app_user WHERE user_id = a.user_id
        AND email = 'ana@example.test' AND phone IS NULL AND failed_login_attempts = 0 AND locked_until IS NULL
        AND last_login_at IS NULL AND password_changed_at IS NULL AND email_verified_at IS NULL);
    BEGIN
        UPDATE public.app_user SET phone = '   ' WHERE user_id = a.user_id;
        RAISE EXCEPTION 'Se admitió un teléfono de cuenta en blanco';
    EXCEPTION WHEN check_violation THEN
        GET STACKED DIAGNOSTICS violation = CONSTRAINT_NAME;
        ASSERT violation = 'ck_app_user_phone_not_blank';
    END;
    UPDATE public.app_user SET email_verified_at = clock_timestamp() WHERE user_id = a.user_id;
    INSERT INTO public.user_session (user_id, session_scope, company_id, profile_id, token_hash, expires_at)
    VALUES (a.user_id, 'COMPANY', a.company_id, a.profile_id, sha256(uuid_send(a.user_id)), statement_timestamp() + interval '1 hour');
    ASSERT EXISTS (SELECT FROM public.company WHERE company_id = a.company_id
        AND identification = '0991234567001' AND environment = 'TEST'
        AND currency = 'USD' AND timezone = 'America/Guayaquil' AND language_code = 'es');
    ASSERT EXISTS (SELECT FROM public.company_branch br JOIN public.company_emission_point ep USING (company_branch_id)
        WHERE br.company_id = a.company_id AND br.is_main
          AND br.establishment_code = '002' AND ep.emission_point_code = '003'
          AND br.branch_name = 'Matriz' AND ep.name = 'Punto de emisión principal'
          AND br.email = 'ana@example.test');
    FOREACH invalid_code IN ARRAY ARRAY['', '12', '1A3', '001 ', '1234'] LOOP
        BEGIN
            PERFORM public.register_company_for_user(a.user_id, '0991234573001', 'Código', invalid_code);
            RAISE EXCEPTION 'Se aceptó el establecimiento %', invalid_code;
        EXCEPTION WHEN SQLSTATE 'N1001' THEN NULL;
        END;
        BEGIN
            PERFORM public.register_company_for_user(a.user_id, '0991234573001', 'Código', '001', invalid_code);
            RAISE EXCEPTION 'Se aceptó el punto %', invalid_code;
        EXCEPTION WHEN SQLSTATE 'N1001' THEN NULL;
        END;
    END LOOP;
    BEGIN
        INSERT INTO public.company_branch (company_id, establishment_code, created_by)
        VALUES (a.company_id, '002', 'test');
        RAISE EXCEPTION 'Se duplicó el código de establecimiento en la empresa';
    EXCEPTION WHEN unique_violation THEN NULL;
    END;
    BEGIN
        INSERT INTO public.company_emission_point (company_branch_id, emission_point_code, created_by)
        VALUES (a.company_branch_id, '003', 'test');
        RAISE EXCEPTION 'Se duplicó el código de punto en el establecimiento';
    EXCEPTION WHEN unique_violation THEN NULL;
    END;
    SET CONSTRAINTS company_requires_main_branch IMMEDIATE;
    SET CONSTRAINTS company_requires_main_branch DEFERRED;
    BEGIN
        INSERT INTO public.company (identification, business_name, created_by)
        VALUES ('0991234569001', 'Sin matriz', 'test');
        SET CONSTRAINTS company_requires_main_branch IMMEDIATE;
        RAISE EXCEPTION 'Se aceptó una empresa sin matriz';
    EXCEPTION WHEN check_violation THEN
        GET STACKED DIAGNOSTICS violation = CONSTRAINT_NAME;
        ASSERT violation = 'company_requires_main_branch';
    END;

    -- El nombre y el código 001 pueden pertenecer a otra sucursal.
    PERFORM public.complete_company_setup(a.user_id, a.company_id, a.profile_id,
        '{"main_address":"Centro","branch_phone":"01","province_code":"01","canton_code":"0101",
          "taxpayer_type_id":"S","tax_regime_code":"GENERAL","is_accounting_required":false,
          "is_special_taxpayer":false,"is_withholding_agent":false,"is_qualified_artisan":false}');
    UPDATE public.company_branch SET branch_name = 'Oficina central' WHERE company_branch_id = a.company_branch_id;
    INSERT INTO public.company_branch (company_id, establishment_code, branch_name, created_by)
    VALUES (a.company_id, '001', 'Matriz', 'test');
    ASSERT EXISTS (SELECT FROM public.list_company_branches(a.user_id, a.company_id, a.profile_id)
        WHERE company_branch_id = a.company_branch_id AND is_main AND branch_name = 'Oficina central');
    ASSERT EXISTS (SELECT FROM public.list_company_branches(a.user_id, a.company_id, a.profile_id)
        WHERE establishment_code = '001' AND NOT is_main AND company_emission_point_id IS NULL);
    BEGIN
        UPDATE public.company_branch SET is_main = true WHERE company_id = a.company_id AND establishment_code = '001';
        RAISE EXCEPTION 'Se aceptaron dos matrices';
    EXCEPTION WHEN unique_violation THEN
        GET STACKED DIAGNOSTICS violation = CONSTRAINT_NAME;
        ASSERT violation = 'ux_company_branch_one_main';
    END;
    BEGIN
        UPDATE public.company_branch SET status = 'I' WHERE company_branch_id = a.company_branch_id;
        SET CONSTRAINTS company_branch_keep_main IMMEDIATE;
        RAISE EXCEPTION 'Se desactivó la única matriz';
    EXCEPTION WHEN check_violation THEN
        GET STACKED DIAGNOSTICS violation = CONSTRAINT_NAME;
        ASSERT violation = 'company_branch_keep_main';
    END;
    UPDATE public.company_branch SET is_main = false WHERE company_branch_id = a.company_branch_id;
    UPDATE public.company_branch SET is_main = true WHERE company_id = a.company_id AND establishment_code = '001';
    SET CONSTRAINTS company_branch_keep_main IMMEDIATE;
    BEGIN
        DELETE FROM public.company_branch WHERE company_id = a.company_id AND is_main;
        RAISE EXCEPTION 'Se eliminó la única matriz';
    EXCEPTION WHEN check_violation THEN
        GET STACKED DIAGNOSTICS violation = CONSTRAINT_NAME;
        ASSERT violation = 'company_branch_keep_main';
    END;
    SET CONSTRAINTS company_branch_keep_main DEFERRED;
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

    -- La cuenta es global. Las identificaciones se repiten en empresas independientes.
    SELECT * INTO STRICT other_user FROM public.register_company(
        '0991234571001', 'Independiente', 'otro@example.test','fixture-hash','CEDULA','1300000001','Otra','Persona');
    ASSERT other_user.user_id <> a.user_id AND other_user.person_id <> a.person_id;
    BEGIN
        INSERT INTO public.user_company (user_id, company_id, person_id, created_by)
        VALUES (other_user.user_id, a.company_id, a.person_id, 'test');
        RAISE EXCEPTION 'Se duplicó la cuenta activa en user_company';
    EXCEPTION WHEN unique_violation THEN
        GET STACKED DIAGNOSTICS violation = CONSTRAINT_NAME;
        ASSERT violation = 'uq_user_company_active_person';
    END;
    BEGIN
        UPDATE public.company SET representative_id = other_user.person_id WHERE company_id=a.company_id;
        RAISE EXCEPTION 'Se asignó un representante de otra empresa';
    EXCEPTION WHEN foreign_key_violation THEN NULL;
    END;
    BEGIN
        UPDATE public.user_company SET person_id = other_user.person_id WHERE company_id=a.company_id;
        RAISE EXCEPTION 'Se vinculó la cuenta a una persona de otra empresa';
    EXCEPTION WHEN foreign_key_violation THEN NULL;
    END;
    BEGIN
        UPDATE public.person_identification SET company_id=other_user.company_id WHERE person_id=a.person_id;
        RAISE EXCEPTION 'Se trasladó una identificación entre empresas';
    EXCEPTION WHEN SQLSTATE 'N2002' THEN NULL;
    END;
    UPDATE public.user_company SET is_blocked=true WHERE user_id=a.user_id AND company_id=a.company_id;
    BEGIN
        INSERT INTO public.user_company(user_id,company_id,person_id,created_by)
        VALUES (other_user.user_id,a.company_id,a.person_id,'test');
        RAISE EXCEPTION 'Una segunda cuenta eludió el bloqueo';
    EXCEPTION WHEN unique_violation THEN
        GET STACKED DIAGNOSTICS violation = CONSTRAINT_NAME;
        ASSERT violation='uq_user_company_active_person';
    END;
    UPDATE public.user_company SET is_blocked=false WHERE user_id=a.user_id AND company_id=a.company_id;
    SELECT * INTO STRICT b FROM public.register_company_for_user(a.user_id, '0991234568001', 'Empresa B');
    PERFORM public.approve_company(sha256('platform-fixture'), b.company_id);
    UPDATE public.user_session SET company_id = b.company_id, profile_id = b.profile_id WHERE user_id = a.user_id;
    ASSERT (SELECT is_main FROM public.company_branch WHERE company_branch_id = b.company_branch_id);
    ASSERT NOT EXISTS (SELECT FROM public.person_identification WHERE company_id=b.company_id);
    ASSERT (SELECT legal_name FROM public.person WHERE person_id=b.person_id)='Ana Luz';
    -- Si ya existe el representante acreditado, reutilizarlo sin dar acceso ni completar
    -- el documento del creador con el de otra persona.
    SELECT person_id INTO STRICT local_representative FROM nicole_private.resolve_or_create_person(
        b.company_id, 'CEDULA', '1300000004', 'N', 'test', a.user_id, 'Leo', NULL, 'Sol');
    PERFORM public.complete_company_setup(a.user_id, b.company_id, b.profile_id,
        '{"replace_representative":true,"representative_type_code":"CEDULA","representative_identification":"1300000004",
          "representative_first_name":"Leo","representative_last_name":"Sol",
          "main_address":"Centro","branch_phone":"01","province_code":"01","canton_code":"0101",
          "taxpayer_type_id":"S","tax_regime_code":"GENERAL","is_accounting_required":false,
          "is_special_taxpayer":false,"is_withholding_agent":false,"is_qualified_artisan":false}',
        'CEDULA', '1300000004');
    ASSERT (SELECT representative_id = local_representative FROM public.company WHERE company_id = b.company_id);
    ASSERT NOT EXISTS (SELECT FROM public.user_company WHERE person_id = local_representative);
    ASSERT NOT EXISTS (SELECT FROM public.person_identification WHERE person_id = b.person_id);
    BEGIN
        PERFORM public.add_person_identification(a.user_id,b.company_id,b.profile_id,a.person_id,
            NULL,NULL,'CEDULA','1300000001',true);
        RAISE EXCEPTION 'Se completó la ficha de otra empresa';
    EXCEPTION WHEN SQLSTATE 'N4003' THEN NULL;
    END;
    PERFORM public.add_person_identification(a.user_id,b.company_id,b.profile_id,b.person_id,
        NULL,NULL,'CEDULA','1300000001',true);
    ASSERT (SELECT is_primary FROM public.person_identification WHERE company_id=b.company_id AND person_id=b.person_id);
    BEGIN
        PERFORM public.add_person_identification(a.user_id,b.company_id,b.profile_id,b.person_id,
            NULL,NULL,'RUC','1300000001001',true);
        RAISE EXCEPTION 'Se omitió el documento de referencia de una persona ya identificada';
    EXCEPTION WHEN SQLSTATE 'N4003' THEN NULL;
    END;
    UPDATE public.person SET legal_name='Nombre local' WHERE person_id=b.person_id;
    ASSERT (SELECT legal_name FROM public.person WHERE person_id=a.person_id)='Ana Luz';
    ASSERT (SELECT first_name FROM public.app_user WHERE user_id=a.user_id)='Ana';
    UPDATE public.person SET status='I' WHERE person_id=b.person_id;
    ASSERT NOT public.has_effective_permission(a.user_id,b.company_id,b.profile_id,'client.read');
    UPDATE public.user_session SET company_id = a.company_id, profile_id = a.profile_id WHERE user_id = a.user_id;
    ASSERT public.has_effective_permission(a.user_id,a.company_id,a.profile_id,'client.read');
    UPDATE public.person SET status='A' WHERE person_id=b.person_id;
    ASSERT a.person_id <> b.person_id AND a.user_id = b.user_id AND a.company_id <> b.company_id;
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
    PERFORM public.approve_company(sha256('platform-fixture'), other_user.company_id);
    UPDATE public.app_user SET email_verified_at = clock_timestamp() WHERE user_id = other_user.user_id;
    INSERT INTO public.user_session (user_id, session_scope, company_id, profile_id, token_hash, expires_at)
    VALUES (other_user.user_id, 'COMPANY', other_user.company_id, other_user.profile_id,
            sha256(uuid_send(other_user.user_id)), statement_timestamp() + interval '1 hour');
    PERFORM public.complete_company_setup(other_user.user_id, other_user.company_id, other_user.profile_id,
        '{"main_address":"Centro","branch_phone":"01","province_code":"01","canton_code":"0101",
          "taxpayer_type_id":"S","tax_regime_code":"GENERAL","is_accounting_required":false,
          "is_special_taxpayer":false,"is_withholding_agent":false,"is_qualified_artisan":false}');
    UPDATE public.user_session SET company_id = b.company_id, profile_id = b.profile_id WHERE user_id = a.user_id;
    -- Con delegación válida, la asignación directa aún exige un vínculo activo.
    ASSERT public.set_profile_delegation(other_user.user_id, other_user.company_id, other_user.profile_id,
                                        other_user.profile_id, other_user.profile_id, true) = 'ASSIGN';
    UPDATE public.app_user SET locked_until = statement_timestamp() + interval '1 hour' WHERE user_id = a.user_id;
    ASSERT NOT EXISTS (SELECT FROM public.list_session_profiles(a.user_id));
    ASSERT NOT public.has_effective_permission(a.user_id, b.company_id, b.profile_id, 'client.read');
    BEGIN
        PERFORM public.register_company_for_user(a.user_id, '0991234570001', 'Empresa D');
        RAISE EXCEPTION 'Una cuenta bloqueada registró otra empresa';
    EXCEPTION WHEN SQLSTATE 'N3001' THEN NULL;
    END;
    BEGIN
        PERFORM public.assign_user_profile(other_user.user_id, other_user.company_id, other_user.profile_id,
                                           a.user_id, other_user.profile_id);
        RAISE EXCEPTION 'Se asignó un perfil sin vínculo activo';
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
