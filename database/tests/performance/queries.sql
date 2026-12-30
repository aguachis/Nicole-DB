-- Se ejecuta dos veces desde index-plans.sql con las mismas variables de psql.
\echo documentos
EXPLAIN (ANALYZE, BUFFERS, COSTS OFF, TIMING OFF, SUMMARY OFF)
SELECT identification FROM public.person_identification WHERE company_id = :'tenant' AND person_id = :'account' ORDER BY person_identification_id;

\echo prefijo
EXPLAIN (ANALYZE, BUFFERS, COSTS OFF, TIMING OFF, SUMMARY OFF)
SELECT person_id FROM public.person_identification
WHERE company_id = :'tenant' AND left(normalized_identification, 10) = '0000000100' AND identification_type_id = '05';

\echo filiales
EXPLAIN (ANALYZE, BUFFERS, COSTS OFF, TIMING OFF, SUMMARY OFF)
SELECT company_id FROM public.company WHERE parent_company_id = :'tenant';

\echo representante
EXPLAIN (ANALYZE, BUFFERS, COSTS OFF, TIMING OFF, SUMMARY OFF)
SELECT representative_id FROM public.company WHERE company_id = :'tenant';

\echo usuarios_empresa
EXPLAIN (ANALYZE, BUFFERS, COSTS OFF, TIMING OFF, SUMMARY OFF)
SELECT user_id FROM public.user_company
WHERE company_id = :'tenant' AND status = 'A' ORDER BY user_id LIMIT 25;

\echo usuarios_perfil
EXPLAIN (ANALYZE, BUFFERS, COSTS OFF, TIMING OFF, SUMMARY OFF)
SELECT user_id FROM public.user_profile
WHERE profile_id = :'small_tenant' AND company_id = :'small_tenant' AND status = 'A';

\echo perfiles_usuario
EXPLAIN (ANALYZE, BUFFERS, COSTS OFF, TIMING OFF, SUMMARY OFF)
SELECT profile_id FROM public.user_profile
WHERE user_id = :'account' AND company_id = :'tenant' AND status = 'A';

\echo perfiles_permiso
EXPLAIN (ANALYZE, BUFFERS, COSTS OFF, TIMING OFF, SUMMARY OFF)
SELECT profile_id FROM public.profile_permission WHERE permission_id = :'perm';

\echo sesiones
EXPLAIN (ANALYZE, BUFFERS, COSTS OFF, TIMING OFF, SUMMARY OFF)
SELECT user_session_id FROM public.user_session
WHERE user_id = :'account' AND company_id = :'tenant' AND revoked_at IS NULL;

\echo recuperacion
EXPLAIN (ANALYZE, BUFFERS, COSTS OFF, TIMING OFF, SUMMARY OFF)
SELECT account_token_id FROM public.account_token
WHERE user_id = :'account' AND purpose = 'PASSWORD_RESET' AND used_at IS NULL AND revoked_at IS NULL;

\echo clientes
EXPLAIN (ANALYZE, BUFFERS, COSTS OFF, TIMING OFF, SUMMARY OFF)
SELECT client_id, person_id FROM public.client
WHERE company_id = :'tenant' AND status = 'A' ORDER BY created_at DESC, client_id DESC LIMIT 25;

\echo cliente_persona
EXPLAIN (ANALYZE, BUFFERS, COSTS OFF, TIMING OFF, SUMMARY OFF)
SELECT client_id FROM public.client WHERE company_id = :'tenant' AND person_id = :'account';

\echo historial_perfiles
EXPLAIN (ANALYZE, BUFFERS, COSTS OFF, TIMING OFF, SUMMARY OFF)
SELECT operation_code FROM public.user_profile_audit WHERE user_id = :'account' AND company_id = :'tenant'
ORDER BY occurred_at DESC, user_profile_audit_id DESC LIMIT 25;

\echo historial_accesos
EXPLAIN (ANALYZE, BUFFERS, COSTS OFF, TIMING OFF, SUMMARY OFF)
SELECT operation_code FROM public.user_company_audit WHERE user_id = :'account' AND company_id = :'tenant'
ORDER BY occurred_at DESC, user_company_audit_id DESC LIMIT 25;

\echo historial_permisos
EXPLAIN (ANALYZE, BUFFERS, COSTS OFF, TIMING OFF, SUMMARY OFF)
SELECT operation_code FROM public.profile_permission_audit WHERE profile_id = :'tenant' AND company_id = :'tenant'
ORDER BY occurred_at DESC, profile_permission_audit_id DESC LIMIT 25;

\echo historial_cuenta
EXPLAIN (ANALYZE, BUFFERS, COSTS OFF, TIMING OFF, SUMMARY OFF)
SELECT operation_code FROM public.user_security_audit WHERE user_id = :'account'
ORDER BY occurred_at DESC, user_security_audit_id DESC LIMIT 25;

\echo historial_jerarquia
EXPLAIN (ANALYZE, BUFFERS, COSTS OFF, TIMING OFF, SUMMARY OFF)
SELECT actor FROM public.company_hierarchy_audit WHERE company_id = :'small_tenant'
ORDER BY occurred_at DESC, company_hierarchy_audit_id DESC LIMIT 25;

\echo usuarios_empresa_pequena
EXPLAIN (ANALYZE, BUFFERS, COSTS OFF, TIMING OFF, SUMMARY OFF)
SELECT user_id FROM public.user_company
WHERE company_id = :'small_tenant' AND status = 'A' ORDER BY user_id LIMIT 25;

\echo perfiles_permiso_restringido
EXPLAIN (ANALYZE, BUFFERS, COSTS OFF, TIMING OFF, SUMMARY OFF)
SELECT profile_id FROM public.profile_permission WHERE permission_id = :'rare_perm';
