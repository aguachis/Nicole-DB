CREATE TABLE public.person_audit (
    person_audit_id bigint GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
    company_id uuid NOT NULL,
    person_id uuid NOT NULL,
    operation_code varchar(20) NOT NULL,
    actor varchar(80) NOT NULL,
    database_user name NOT NULL DEFAULT session_user,
    occurred_at timestamptz(3) NOT NULL DEFAULT clock_timestamp(),
    previous_values jsonb NOT NULL,
    new_values jsonb NOT NULL,

    CONSTRAINT fk_person_audit_person
        FOREIGN KEY (company_id, person_id)
        REFERENCES public.person (company_id, person_id),
    CONSTRAINT ck_person_audit_operation
        CHECK (operation_code IN ('UPDATE')),
    CONSTRAINT ck_person_audit_actor
        CHECK (actor ~ '[^[:space:]]'),
    CONSTRAINT ck_person_audit_previous_values
        CHECK (jsonb_typeof(previous_values) = 'object'),
    CONSTRAINT ck_person_audit_new_values
        CHECK (jsonb_typeof(new_values) = 'object')
);
