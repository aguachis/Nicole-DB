-- Cambios posteriores al cierre de la configuración. La jerarquía tiene un historial propio.
CREATE TABLE public.company_audit (
    company_audit_id bigint GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
    company_id uuid NOT NULL REFERENCES public.company (company_id),
    actor varchar(80) NOT NULL CHECK (actor ~ '[^[:space:]]'),
    database_user name NOT NULL DEFAULT session_user,
    occurred_at timestamptz(3) NOT NULL DEFAULT clock_timestamp(),
    previous_values jsonb NOT NULL CHECK (jsonb_typeof(previous_values) = 'object'),
    new_values jsonb NOT NULL CHECK (jsonb_typeof(new_values) = 'object'),
    CONSTRAINT ck_company_audit_change CHECK (previous_values <> new_values)
);
