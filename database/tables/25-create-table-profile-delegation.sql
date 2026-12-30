-- Matriz local de delegaciones por empresa: qué perfiles puede ofrecer o asignar un perfil origen.
CREATE TABLE public.profile_delegation (
    company_id uuid NOT NULL,
    grantor_profile_id uuid NOT NULL,
    target_profile_id uuid NOT NULL,
    status char(1) NOT NULL DEFAULT 'A',
    created_by varchar(80) NOT NULL,
    created_at timestamptz(0) NOT NULL DEFAULT statement_timestamp(),
    updated_by varchar(80),
    updated_at timestamptz(0),

    CONSTRAINT pk_profile_delegation
        PRIMARY KEY (grantor_profile_id, target_profile_id),
    CONSTRAINT fk_profile_delegation_grantor
        FOREIGN KEY (grantor_profile_id, company_id)
        REFERENCES public.profile (profile_id, company_id),
    CONSTRAINT fk_profile_delegation_target
        FOREIGN KEY (target_profile_id, company_id)
        REFERENCES public.profile (profile_id, company_id),
    CONSTRAINT fk_profile_delegation_status
        FOREIGN KEY (status)
        REFERENCES public.entity_status (status_code)
);
