-- Pruebas del bloque 6.3: delegaciones, invitaciones, consentimiento,
-- asignación/retiro individual, bloqueo con retiros intermedios y reincorporación.
BEGIN;
SET LOCAL plpgsql.check_asserts = on;
\ir fixtures/platform-admin.sql

-- Simula un fallo al registrar la aceptación, después de insertar el vínculo y el perfil.
CREATE FUNCTION pg_temp.fail_invitation_acceptance() RETURNS trigger LANGUAGE plpgsql AS $$
BEGIN
    IF current_setting('nicole_test.fail_acceptance', true) = 'on' AND NEW.status = 'ACCEPTED' THEN
        ASSERT EXISTS (SELECT FROM public.user_profile
                       WHERE user_id = NEW.resolved_by_user_id AND company_id = NEW.company_id
                         AND profile_id = NEW.offered_profile_id);
        RAISE EXCEPTION 'Fallo de prueba al aceptar' USING ERRCODE = 'N9999';
    END IF;
    RETURN NEW;
END;
$$;
CREATE TRIGGER fail_invitation_acceptance BEFORE UPDATE OF status ON public.company_invitation
FOR EACH ROW EXECUTE FUNCTION pg_temp.fail_invitation_acceptance();

DO $test$
DECLARE
    a record;
    b record;
    op2 record;
    sales uuid;
    accounting uuid;
    supervisor uuid;
    inv record;
    inv2 record;
    res record;
    sess_a bytea := sha256('inv-sess-a');
    sess_op2 bytea := sha256('inv-sess-op2');
    sess_b bytea := sha256('inv-sess-b');
    sess_new bytea := sha256('inv-sess-new');
    notif_id uuid;
    version_id uuid;
    proof bytea;
BEGIN
    SELECT * INTO STRICT a FROM public.register_company(
        '0995000000001', 'Invitadora A', 'admin-a@example.test', 'hash-a', 'CEDULA', '1500000001', 'Ana', 'Paz');
    PERFORM public.approve_company(sha256('platform-fixture'), a.company_id);
    SELECT * INTO STRICT b FROM public.register_company(
        '0995000001001', 'Externa B', 'ext-b@example.test', 'hash-b', 'CEDULA', '1500000002', 'Beto', 'Sol');
    PERFORM public.approve_company(sha256('platform-fixture'), b.company_id);
    UPDATE public.app_user SET email_verified_at = clock_timestamp() WHERE user_id IN (a.user_id, b.user_id);

    SELECT credential_version INTO version_id FROM public.app_user WHERE user_id = a.user_id;
    proof := sha256('proof-a');
    ASSERT public.finish_login(a.user_id, version_id, true, proof) = 'SELECT_PROFILE';
    ASSERT EXISTS (SELECT FROM public.open_session(proof, a.company_id, a.profile_id, sess_a));
    PERFORM public.complete_company_setup(a.user_id, a.company_id, a.profile_id,
        '{"main_address":"Centro","branch_phone":"01","province_code":"01","canton_code":"0101",
          "taxpayer_type_id":"S","tax_regime_code":"GENERAL","is_accounting_required":false,
          "is_special_taxpayer":false,"is_withholding_agent":false,"is_qualified_artisan":false}');

    SELECT credential_version INTO version_id FROM public.app_user WHERE user_id = b.user_id;
    proof := sha256('proof-b');
    ASSERT public.finish_login(b.user_id, version_id, true, proof) = 'SELECT_PROFILE';
    ASSERT EXISTS (SELECT FROM public.open_session(proof, b.company_id, b.profile_id, sess_b));

    INSERT INTO public.profile (company_id, name, created_by)
    VALUES (a.company_id, 'Ventas', 'test') RETURNING profile_id INTO sales;
    INSERT INTO public.profile (company_id, name, created_by)
    VALUES (a.company_id, 'Contabilidad', 'test') RETURNING profile_id INTO accounting;
    INSERT INTO public.profile (company_id, name, created_by)
    VALUES (a.company_id, 'Supervisor', 'test') RETURNING profile_id INTO supervisor;
    INSERT INTO public.profile_permission (profile_id, permission_id, created_by)
    SELECT sales, permission_id, 'test' FROM public.permission WHERE code IN ('client.read');
    INSERT INTO public.profile_permission (profile_id, permission_id, created_by)
    SELECT accounting, permission_id, 'test' FROM public.permission WHERE code IN ('company.read', 'client.read');
    INSERT INTO public.profile_permission (profile_id, permission_id, created_by)
    SELECT supervisor, permission_id, 'test' FROM public.permission
    WHERE code IN ('profile.delegation.manage', 'user.create', 'profile.assign', 'company.access.revoke');

    -- 6.12: Matriz de delegaciones. Los perfiles nuevos parten sin delegaciones.
    ASSERT NOT EXISTS (SELECT FROM public.list_profile_delegations(a.user_id, a.company_id, a.profile_id));
    BEGIN
        PERFORM public.create_company_invitation(a.user_id, a.company_id, a.profile_id, sales,
            'nuevo@example.test', 'CEDULA', '1500000003', 'Luis', 'Vega', sha256('tok-1'));
        RAISE EXCEPTION 'Se invitó sin delegación vigente';
    EXCEPTION WHEN SQLSTATE 'N3001' THEN NULL;
    END;

    ASSERT public.set_profile_delegation(a.user_id, a.company_id, a.profile_id, a.profile_id, sales, true) = 'ASSIGN';
    ASSERT public.set_profile_delegation(a.user_id, a.company_id, a.profile_id, a.profile_id, sales, true) = 'NOOP';
    ASSERT public.set_profile_delegation(a.user_id, a.company_id, a.profile_id, a.profile_id, accounting, true) = 'ASSIGN';
    ASSERT public.set_profile_delegation(a.user_id, a.company_id, a.profile_id, a.profile_id, a.profile_id, true) = 'ASSIGN';
    ASSERT public.set_profile_delegation(a.user_id, a.company_id, a.profile_id, supervisor, sales, true) = 'ASSIGN';
    ASSERT (SELECT count(*) FROM public.profile_delegation_audit WHERE company_id = a.company_id) = 4;

    -- No se permite autoasignación.
    BEGIN
        PERFORM public.assign_user_profile(a.user_id, a.company_id, a.profile_id, a.user_id, sales);
        RAISE EXCEPTION 'Se permitió autoasignar un perfil';
    EXCEPTION WHEN SQLSTATE 'N3001' THEN NULL;
    END;

    -- 6.9 y 6.11: Invitación a cuenta nueva, duplicado, reenvío con cambio de perfil e invalidación de token.
    SELECT * INTO STRICT inv FROM public.create_company_invitation(
        a.user_id, a.company_id, a.profile_id, sales,
        'nuevo@example.test', 'CEDULA', '1500000003', 'Luis', 'Vega', sha256('tok-1'));
    ASSERT inv.status = 'PENDING' AND NOT inv.duplicate AND inv.expires_at > clock_timestamp() + interval '6 days 23 hours';
    SELECT * INTO STRICT inv2 FROM public.create_company_invitation(
        a.user_id, a.company_id, a.profile_id, accounting,
        'nuevo@example.test', 'CEDULA', '1500000003', 'Luis', 'Vega', sha256('tok-dup'));
    ASSERT inv2.duplicate AND inv2.company_invitation_id = inv.company_invitation_id;

    -- Reenvío con cambio de perfil invalida tok-1 y conserva created_by_user_id.
    ASSERT (SELECT status FROM public.resend_company_invitation(
        a.user_id, a.company_id, a.profile_id, inv.company_invitation_id, sha256('tok-2'), accounting)) = 'PENDING';
    BEGIN
        PERFORM public.accept_company_invitation(sha256('tok-1'), NULL, 'hash-luis');
        RAISE EXCEPTION 'Se aceptó un enlace invalidado';
    EXCEPTION WHEN SQLSTATE 'N2001' THEN NULL;
    END;
    ASSERT EXISTS (SELECT FROM public.company_invitation_history
        WHERE company_invitation_id = inv.company_invitation_id AND event_code = 'PROFILE_CHANGED'
          AND invalidated_token_hash = sha256('tok-1'));

    -- Caducidad exacta impide aceptar y reenviar.
    UPDATE public.company_invitation
    SET created_at = statement_timestamp() - interval '8 days',
        sent_at = statement_timestamp() - interval '7 days',
        expires_at = statement_timestamp()
    WHERE company_invitation_id = inv.company_invitation_id;
    -- Probar ambas transiciones a partir del mismo vencimiento.
    BEGIN
        ASSERT (SELECT status FROM public.resend_company_invitation(
            a.user_id, a.company_id, a.profile_id, inv.company_invitation_id, sha256('late-resend'))) = 'EXPIRED';
        RAISE EXCEPTION 'Revertir el reenvío de prueba' USING ERRCODE = 'N9999';
    EXCEPTION WHEN SQLSTATE 'N9999' THEN NULL;
    END;
    ASSERT (SELECT status FROM public.accept_company_invitation(sha256('tok-2'), NULL, 'hash-luis')) = 'EXPIRED';
    ASSERT (SELECT status FROM public.company_invitation WHERE company_invitation_id = inv.company_invitation_id) = 'EXPIRED';

    -- Nueva invitación explícita tras vencimiento; aceptación de cuenta nueva exige must_update y verificación.
    SELECT * INTO STRICT inv FROM public.create_company_invitation(
        a.user_id, a.company_id, a.profile_id, accounting,
        'nuevo@example.test', 'CEDULA', '1500000003', 'Luis', 'Vega', sha256('tok-3'));
    SELECT * INTO STRICT res FROM public.accept_company_invitation(sha256('tok-3'), NULL, 'hash-luis');
    ASSERT res.status = 'ACCEPTED' AND res.profile_id = accounting;
    ASSERT (SELECT must_update AND email_verified_at IS NULL FROM public.app_user WHERE user_id = res.user_id);
    ASSERT (SELECT consent_evidence->>'mode' = 'NEW_ACCOUNT' FROM public.company_invitation
            WHERE company_invitation_id = inv.company_invitation_id);

    -- Crear un segundo operador autorizado (op2) con perfil ADMIN para probar revalidación y cancelación ajena.
    SELECT * INTO STRICT inv FROM public.create_company_invitation(
        a.user_id, a.company_id, a.profile_id, a.profile_id,
        'op2@example.test', 'CEDULA', '1500000004', 'Olga', 'Cruz', sha256('tok-op2'));
    SELECT * INTO STRICT op2 FROM public.accept_company_invitation(sha256('tok-op2'), NULL, 'hash-op2');
    UPDATE public.app_user SET email_verified_at = clock_timestamp(), must_update = false WHERE user_id = op2.user_id;

    -- 6.12: Pérdida de autorización del responsable antes de aceptar + revalidación por otro operador.
    SELECT * INTO STRICT inv FROM public.create_company_invitation(
        a.user_id, a.company_id, a.profile_id, sales,
        'ext-b@example.test', 'CEDULA', '1500000002', 'Beto', 'Sol', sha256('tok-b-1'));
    ASSERT (SELECT count(*) FROM public.list_my_invitations(sess_b)) = 1;
    ASSERT (SELECT count(*) FROM public.list_my_notifications(sess_b, true)) = 1;

    -- Si a pierde la delegación hacia sales, Beto no puede aceptar y la oferta sigue PENDING.
    ASSERT public.set_profile_delegation(a.user_id, a.company_id, a.profile_id, a.profile_id, sales, false) = 'REVOKE';
    BEGIN
        PERFORM public.accept_company_invitation(sha256('tok-b-1'), sess_b);
        RAISE EXCEPTION 'Se aceptó una oferta cuyo responsable perdió delegación';
    EXCEPTION WHEN SQLSTATE 'N3001' THEN NULL;
    END;
    ASSERT (SELECT status FROM public.company_invitation WHERE company_invitation_id = inv.company_invitation_id) = 'PENDING';

    -- Supervisor no puede ampliar sus propias facultades delegándose a ADMIN (permisos que no posee).
    ASSERT public.set_profile_delegation(a.user_id, a.company_id, a.profile_id, a.profile_id, supervisor, true) = 'ASSIGN';
    SELECT credential_version INTO version_id FROM public.app_user WHERE user_id = op2.user_id;
    proof := sha256('proof-op2');
    ASSERT public.finish_login(op2.user_id, version_id, true, proof) = 'SELECT_PROFILE';
    ASSERT EXISTS (SELECT FROM public.open_session(proof, a.company_id, a.profile_id, sess_op2));
    ASSERT (SELECT action FROM public.assign_user_profile(op2.user_id, a.company_id, a.profile_id, res.user_id, supervisor)) = 'ASSIGN';
    SELECT credential_version INTO version_id FROM public.app_user WHERE user_id = res.user_id;
    UPDATE public.app_user SET email_verified_at = clock_timestamp(), must_update = false WHERE user_id = res.user_id;
    proof := sha256('proof-luis-sup');
    ASSERT public.finish_login(res.user_id, version_id, true, proof) = 'SELECT_PROFILE';
    ASSERT EXISTS (SELECT FROM public.open_session(proof, a.company_id, supervisor, sess_new));
    BEGIN
        PERFORM public.set_profile_delegation(res.user_id, a.company_id, supervisor, supervisor, a.profile_id, true);
        RAISE EXCEPTION 'Supervisor amplió sus propias facultades hacia ADMIN';
    EXCEPTION WHEN SQLSTATE 'N3001' THEN NULL;
    END;

    -- Otro responsable autorizado (luis con supervisor) reenvía y revalida conservando autor original (a).
    ASSERT (SELECT status FROM public.resend_company_invitation(
        res.user_id, a.company_id, supervisor, inv.company_invitation_id, sha256('tok-b-2'))) = 'PENDING';
    ASSERT (SELECT created_by_user_id = a.user_id AND responsible_user_id = res.user_id
            FROM public.company_invitation WHERE company_invitation_id = inv.company_invitation_id);
    -- La consulta o una sesión por sí sola no autorizan la aceptación.
    BEGIN
        PERFORM public.accept_company_invitation(NULL, sess_b);
        RAISE EXCEPTION 'Se aceptó una invitación sin el enlace';
    EXCEPTION WHEN SQLSTATE 'N1001' THEN NULL;
    END;
    BEGIN
        PERFORM public.accept_company_invitation(sha256('tok-b-2'), sess_op2);
        RAISE EXCEPTION 'Otra cuenta aceptó la invitación';
    EXCEPTION WHEN SQLSTATE 'N4002' THEN NULL;
    END;
    ASSERT NOT EXISTS (SELECT FROM public.user_company WHERE user_id = b.user_id AND company_id = a.company_id);
    BEGIN
        SET LOCAL nicole_test.fail_acceptance = 'on';
        PERFORM public.accept_company_invitation(sha256('tok-b-2'), sess_b);
        RAISE EXCEPTION 'La concesión sobrevivió al fallo de aceptación';
    EXCEPTION WHEN SQLSTATE 'N9999' THEN NULL;
    END;
    ASSERT NOT EXISTS (SELECT FROM public.user_company WHERE user_id = b.user_id AND company_id = a.company_id);
    ASSERT NOT EXISTS (SELECT FROM public.user_profile_audit WHERE user_id = b.user_id AND company_id = a.company_id);
    ASSERT NOT EXISTS (SELECT FROM public.company_invitation_history
                       WHERE company_invitation_id = inv.company_invitation_id AND event_code = 'ACCEPTED');
    ASSERT (SELECT status FROM public.company_invitation WHERE company_invitation_id = inv.company_invitation_id) = 'PENDING';
    -- Cuenta existente Beto acepta sin perder su clave ni su acceso a B.
    ASSERT (SELECT status FROM public.accept_company_invitation(sha256('tok-b-2'), sess_b)) = 'ACCEPTED';
    ASSERT (SELECT password_hash = 'hash-b' FROM public.app_user WHERE user_id = b.user_id);
    ASSERT (SELECT count(*) FROM public.list_session_profiles(b.user_id)) = 2;

    -- Ambos administradores comparten el perfil y el permiso efectivo, sin cambiar al representante.
    ASSERT op2.profile_id = a.profile_id AND op2.user_id <> a.user_id;
    ASSERT (SELECT permissions FROM public.get_session_context(sess_op2))
         = (SELECT permissions FROM public.get_session_context(sess_a));
    ASSERT NOT EXISTS (SELECT FROM public.user_platform_role WHERE user_id IN (a.user_id, op2.user_id));
    ASSERT (SELECT representative_id FROM public.company WHERE company_id = a.company_id) = a.person_id;
    ASSERT NOT public.has_effective_permission(op2.user_id, a.company_id, a.profile_id, 'company.hierarchy.manage');
    ASSERT NOT public.has_effective_permission(op2.user_id, a.company_id, a.profile_id, 'company.setup');
    BEGIN
        PERFORM public.set_company_access_blocked(op2.user_id, b.company_id, b.profile_id, b.user_id, true, 'Ajena');
        RAISE EXCEPTION 'Se modificó un acceso de otra empresa';
    EXCEPTION WHEN SQLSTATE 'N3001' THEN NULL;
    END;
    BEGIN
        PERFORM public.revoke_company_access(op2.user_id, a.company_id, a.profile_id, op2.user_id, 'Propia');
        RAISE EXCEPTION 'Se permitió la desvinculación propia';
    EXCEPTION WHEN SQLSTATE 'N3001' THEN NULL;
    END;

    -- Un miembro activo recibe el mismo ADMIN sin otra invitación ni rotación de su sesión en B.
    ASSERT (SELECT action FROM public.assign_user_profile(a.user_id,a.company_id,a.profile_id,b.user_id,a.profile_id)) = 'ASSIGN';
    ASSERT (SELECT action FROM public.assign_user_profile(a.user_id,a.company_id,a.profile_id,b.user_id,a.profile_id)) = 'NOOP';
    ASSERT (SELECT count(*) FROM public.list_my_notifications(sess_b, true)
            WHERE notification_code = 'PROFILE_ASSIGNED' AND payload->>'profile_id' = a.profile_id::text) = 1;
    ASSERT (SELECT company_id = b.company_id AND profile_id = b.profile_id FROM public.get_session_context(sess_b));
    ASSERT (SELECT representative_id FROM public.company WHERE company_id = a.company_id) = a.person_id;
    ASSERT NOT EXISTS (SELECT FROM public.user_platform_role WHERE user_id = b.user_id);
    ASSERT public.revoke_user_profile(a.user_id,a.company_id,a.profile_id,b.user_id,a.profile_id) = 'REVOKE';

    -- Cancelación por otro operador (op2) de una oferta creada por a.
    SELECT * INTO STRICT inv FROM public.create_company_invitation(
        op2.user_id, a.company_id, a.profile_id, accounting,
        'rechazo@example.test', 'CEDULA', '1500000005', 'Carla', 'Mora', sha256('tok-cancel'));
    ASSERT public.cancel_company_invitation(a.user_id, a.company_id, a.profile_id, inv.company_invitation_id) = 'CANCELLED';
    ASSERT public.cancel_company_invitation(a.user_id, a.company_id, a.profile_id, inv.company_invitation_id) = 'NOOP';

    -- Rechazo explícito no concede acceso.
    SELECT * INTO STRICT inv FROM public.create_company_invitation(
        op2.user_id, a.company_id, a.profile_id, accounting,
        'rechazo@example.test', 'CEDULA', '1500000005', 'Carla', 'Mora', sha256('tok-rej'));
    ASSERT public.reject_company_invitation(sha256('tok-rej')) = 'REJECTED';
    ASSERT NOT EXISTS (SELECT FROM public.app_user WHERE email = 'rechazo@example.test');

    -- 6.13: Retiro individual, último perfil, bloqueo con retiros intermedios y reincorporación.
    ASSERT public.set_profile_delegation(a.user_id, a.company_id, a.profile_id, a.profile_id, sales, true) IN ('ASSIGN','REACTIVATE');
    SELECT action, recipient_email INTO STRICT res
    FROM public.assign_user_profile(op2.user_id, a.company_id, a.profile_id, b.user_id, accounting);
    ASSERT res.action = 'ASSIGN' AND res.recipient_email = 'ext-b@example.test';
    SELECT user_notification_id INTO notif_id FROM public.list_my_notifications(sess_b, true)
    WHERE notification_code = 'PROFILE_ASSIGNED' AND payload->>'profile_id' = accounting::text;
    ASSERT notif_id IS NOT NULL AND public.mark_notification_read(sess_b, notif_id);

    -- Retirar perfil durante bloqueo.
    BEGIN
        PERFORM public.set_company_access_blocked(op2.user_id, a.company_id, a.profile_id, b.user_id, true);
        RAISE EXCEPTION 'Se admitió el bloqueo sin motivo';
    EXCEPTION WHEN SQLSTATE 'N1001' THEN NULL;
    END;
    ASSERT public.set_company_access_blocked(op2.user_id, a.company_id, a.profile_id, b.user_id, true, 'Auditoría') = 'BLOCK';
    ASSERT EXISTS (SELECT FROM public.user_company_audit WHERE user_id = b.user_id AND company_id = a.company_id
                   AND operation_code = 'BLOCK' AND reason = 'Auditoría' AND actor = op2.user_id::text);
    ASSERT public.revoke_user_profile(op2.user_id, a.company_id, a.profile_id, b.user_id, accounting) = 'REVOKE';
    ASSERT public.set_company_access_blocked(op2.user_id, a.company_id, a.profile_id, b.user_id, false) = 'UNBLOCK';
    ASSERT (SELECT count(*) FROM public.list_session_profiles(b.user_id) WHERE company_id = a.company_id) = 1;
    ASSERT EXISTS (SELECT FROM public.list_session_profiles(b.user_id) WHERE company_id = a.company_id AND profile_id = sales);

    -- Retirar el último perfil conserva user_company activo (status = 'A').
    ASSERT public.revoke_user_profile(op2.user_id, a.company_id, a.profile_id, b.user_id, sales) = 'REVOKE';
    ASSERT (SELECT status = 'A' FROM public.user_company WHERE user_id = b.user_id AND company_id = a.company_id);
    ASSERT NOT EXISTS (SELECT FROM public.list_session_profiles(b.user_id) WHERE company_id = a.company_id);
    -- Como el vínculo sigue activo, se puede asignar sin invitación.
    ASSERT (SELECT action FROM public.assign_user_profile(op2.user_id, a.company_id, a.profile_id, b.user_id, accounting)) = 'REACTIVATE';

    -- Desvincular con motivo y reincorporar por invitación: solo se habilita el perfil aceptado.
    BEGIN
        PERFORM public.revoke_company_access(op2.user_id, a.company_id, a.profile_id, b.user_id, '  ');
        RAISE EXCEPTION 'Se admitió la desvinculación sin motivo';
    EXCEPTION WHEN SQLSTATE 'N1001' THEN NULL;
    END;
    ASSERT public.revoke_company_access(op2.user_id, a.company_id, a.profile_id, b.user_id, 'Salida') = 'REVOKE';
    ASSERT (SELECT reason = 'Salida' FROM public.user_company_audit
            WHERE user_id = b.user_id AND company_id = a.company_id AND operation_code = 'REVOKE'
            ORDER BY user_company_audit_id DESC LIMIT 1);
    PERFORM public.create_company_invitation(
        op2.user_id, a.company_id, a.profile_id, sales,
        'ext-b@example.test', 'CEDULA', '1500000002', 'Beto', 'Sol', sha256('tok-rejoin'));
    SELECT credential_version INTO version_id FROM public.app_user WHERE user_id = b.user_id;
    proof := sha256('proof-b-re');
    ASSERT public.finish_login(b.user_id, version_id, true, proof) = 'SELECT_PROFILE';
    ASSERT EXISTS (SELECT FROM public.open_session(proof, b.company_id, b.profile_id, sha256('sess-b-re')));
    ASSERT (SELECT status FROM public.accept_company_invitation(sha256('tok-rejoin'), sha256('sess-b-re'))) = 'ACCEPTED';
    ASSERT (SELECT array_agg(profile_id) FROM public.list_session_profiles(b.user_id) WHERE company_id = a.company_id)
        = ARRAY[sales];
END;
$test$;
ROLLBACK;
