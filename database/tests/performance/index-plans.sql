-- Solo con psql sobre una base desechable con tablas y semillas. No instalar primero los índices secundarios.
-- Se comparan los planes sobre los mismos datos y estadísticas. Las secuencias pueden avanzar.
\set ON_ERROR_STOP on
BEGIN;
DO $check$
BEGIN
    IF EXISTS (SELECT FROM public.company) OR EXISTS (SELECT FROM public.person)
        OR EXISTS (SELECT FROM pg_index i JOIN pg_class t ON t.oid = i.indrelid
                   WHERE t.relnamespace = 'public'::regnamespace AND NOT i.indisunique) THEN
        RAISE EXCEPTION 'Use una base desechable vacía con las tablas y semillas, sin índices secundarios';
    END IF;
END;
$check$;

-- Identificadores reproducibles para las consultas de comparación.
CREATE FUNCTION pg_temp.sample_id(n integer) RETURNS uuid
LANGUAGE sql IMMUTABLE AS $$ SELECT lpad(n::text, 32, '0')::uuid $$;

INSERT INTO public.company (company_id, identification, business_name, created_by)
SELECT pg_temp.sample_id(n), lpad(n::text, 10, '0') || '001', 'Empresa ' || n, 'test'
FROM generate_series(1,1000) n;
UPDATE public.company SET parent_company_id = pg_temp.sample_id(1)
WHERE company_id BETWEEN pg_temp.sample_id(2) AND pg_temp.sample_id(15);

INSERT INTO public.person (person_id, company_id, person_type, legal_name, created_by)
SELECT pg_temp.sample_id(n), pg_temp.sample_id(CASE WHEN n <= 6000 THEN 1 ELSE 2 + n % 999 END),
       'N', 'Persona ' || n, 'test' FROM generate_series(1,12000) n;
INSERT INTO public.person_identification (company_id, person_id, identification_type_id, identification, is_primary)
SELECT p.company_id, p.person_id, '05', lpad(n::text, 10, '0'), true
FROM generate_series(1,12000) n JOIN public.person p ON p.person_id = pg_temp.sample_id(n);
INSERT INTO public.person_identification (company_id, person_id, identification_type_id, identification)
SELECT p.company_id, p.person_id, '06', 'TEST' || n
FROM generate_series(1,12000,3) n JOIN public.person p ON p.person_id = pg_temp.sample_id(n);
UPDATE public.company c SET representative_id = r.person_id
FROM (SELECT DISTINCT ON (company_id) company_id, person_id FROM public.person ORDER BY company_id, person_id) r
WHERE r.company_id = c.company_id;

INSERT INTO public.app_user (user_id, first_name, last_name, email, password_hash, created_by)
SELECT pg_temp.sample_id(n), 'Nombre', 'Prueba', n || '@example.test', 'fixture-hash', 'test'
FROM generate_series(1,4000) n;

-- Dos empresas grandes y dos pequeñas por cuenta. Una ficha propia en cada empresa.
WITH memberships AS (
    SELECT pg_temp.sample_id(n) AS user_id, pg_temp.sample_id(c) AS company_id,
           pg_temp.sample_id(12000 + 1000*n + c) AS person_id
    FROM generate_series(1,4000) n
    CROSS JOIN LATERAL (VALUES (1),(2),(3 + n % 998),(3 + (n+13) % 998)) companies(c)
), local_people AS (
    INSERT INTO public.person (company_id, person_id, person_type, legal_name, created_by)
    SELECT company_id, person_id, 'N', 'Usuario de prueba', 'test' FROM memberships
    RETURNING company_id, person_id
)
INSERT INTO public.user_company (user_id, company_id, person_id, created_by)
SELECT m.user_id, m.company_id, m.person_id, 'test'
FROM memberships m JOIN local_people p USING (company_id, person_id);
INSERT INTO public.profile (profile_id, company_id, name, created_by)
SELECT pg_temp.sample_id(n+1000*k), pg_temp.sample_id(n), 'Perfil ' || k, 'test'
FROM generate_series(1,1000) n CROSS JOIN generate_series(0,1) k;
INSERT INTO public.user_profile (user_id, company_id, profile_id, created_by)
SELECT u.user_id, u.company_id, p.profile_id, 'test'
FROM public.user_company u JOIN public.profile p USING (company_id);
INSERT INTO public.profile_permission (profile_id, permission_id, created_by)
-- Un permiso muy extendido y otro reservado a pocos perfiles permiten contrastar la selectividad.
SELECT profile_id, permission_id, 'test' FROM public.profile CROSS JOIN public.permission
WHERE code NOT LIKE 'company.access.%' AND code NOT LIKE 'company.hierarchy.%'
   OR (code = 'company.access.assign' AND profile_id <= pg_temp.sample_id(20));

INSERT INTO public.user_session (user_id, session_scope, company_id, profile_id, token_hash, expires_at, revoked_at)
SELECT user_id, 'COMPANY', company_id, profile_id, decode(lpad(to_hex(row_number() OVER ()),64,'0'),'hex'),
       statement_timestamp() + interval '1 day',
       CASE WHEN row_number() OVER (PARTITION BY user_id ORDER BY company_id, profile_id, k) > 1
            THEN statement_timestamp() END
FROM public.user_profile CROSS JOIN generate_series(1,2) k;
INSERT INTO public.account_token (user_id, purpose, token_hash, expires_at, used_at)
SELECT user_id, 'PASSWORD_RESET', decode(lpad(to_hex(row_number() OVER ()),64,'0'),'hex'),
       statement_timestamp() + interval '10 minutes', CASE WHEN k < 3 THEN statement_timestamp() END
FROM public.app_user CROSS JOIN generate_series(1,3) k;

INSERT INTO public.client (company_id, person_id, default_billing_identification_id,
                           billing_address, phone, email, status, created_by)
SELECT i.company_id, i.person_id, i.person_identification_id, 'Dirección', '01', n || '@example.test',
       CASE WHEN n % 5 = 0 THEN 'I' ELSE 'A' END, 'test'
FROM generate_series(1,12000) n JOIN public.person_identification i ON i.person_id = pg_temp.sample_id(n)
WHERE i.is_primary;

INSERT INTO public.user_profile_audit (user_id, company_id, profile_id, operation_code, actor)
SELECT user_id, company_id, profile_id, op, 'test' FROM public.user_profile
CROSS JOIN (VALUES ('ASSIGN'),('REVOKE'),('REACTIVATE')) ops(op);
INSERT INTO public.user_company_audit (user_id, company_id, operation_code, actor)
SELECT user_id, company_id, 'ASSIGN', 'test' FROM public.user_company;
INSERT INTO public.profile_permission_audit (profile_id, company_id, permission_id, operation_code, actor)
SELECT profile_id, company_id, permission_id, 'ASSIGN', 'test'
FROM public.profile_permission JOIN public.profile USING (profile_id);
INSERT INTO public.user_security_audit (user_id, operation_code, actor)
SELECT user_id, 'LOGIN_SUCCESS', 'test' FROM public.app_user CROSS JOIN generate_series(1,10);
INSERT INTO public.company_hierarchy_audit (company_id, new_parent_id, actor)
SELECT company_id, pg_temp.sample_id(1), 'test' FROM public.company CROSS JOIN generate_series(1,10)
WHERE company_id <> pg_temp.sample_id(1);

ANALYZE public.person_identification, public.company, public.user_company, public.user_profile,
        public.profile_permission, public.user_session, public.account_token, public.client,
        public.user_profile_audit, public.user_company_audit, public.profile_permission_audit,
        public.user_security_audit, public.company_hierarchy_audit;

SELECT pg_temp.sample_id(100) AS account, pg_temp.sample_id(1) AS tenant,
       pg_temp.sample_id(103) AS small_tenant,
       (SELECT permission_id FROM public.permission WHERE code = 'client.read') AS perm,
       (SELECT permission_id FROM public.permission WHERE code = 'company.access.assign') AS rare_perm \gset
\echo === Claves primarias y unicidad ===
\ir queries.sql
\ir ../../tables/indexes/02-recommended-indexes.sql
\echo === Con índices secundarios ===
\ir queries.sql
ROLLBACK;
