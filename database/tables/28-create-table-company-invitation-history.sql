-- Historial inmutable de acciones, responsables y enlaces invalidados de cada invitación.
CREATE TABLE public.company_invitation_history (
    company_invitation_history_id bigint GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
    company_id uuid NOT NULL,
    company_invitation_id uuid NOT NULL,
    event_code varchar(20) NOT NULL,
    actor_user_id uuid,
    actor_profile_id uuid,
    offered_profile_id uuid NOT NULL,
    invalidated_token_hash bytea,
    expires_at timestamptz(3) NOT NULL,
    details jsonb,
    database_user name NOT NULL DEFAULT session_user,
    occurred_at timestamptz(3) NOT NULL DEFAULT clock_timestamp(),

    CONSTRAINT fk_company_invitation_history_invitation
        FOREIGN KEY (company_id, company_invitation_id)
        REFERENCES public.company_invitation (company_id, company_invitation_id),
    CONSTRAINT fk_company_invitation_history_actor_user
        FOREIGN KEY (actor_user_id) REFERENCES public.app_user (user_id),
    CONSTRAINT fk_company_invitation_history_actor_profile
        FOREIGN KEY (actor_profile_id, company_id) REFERENCES public.profile (profile_id, company_id),
    CONSTRAINT fk_company_invitation_history_profile
        FOREIGN KEY (offered_profile_id, company_id) REFERENCES public.profile (profile_id, company_id),
    CONSTRAINT ck_company_invitation_history_event
        CHECK (event_code IN ('CREATED', 'RESENT', 'PROFILE_CHANGED', 'CANCELLED', 'ACCEPTED', 'REJECTED', 'EXPIRED')),
    CONSTRAINT ck_company_invitation_history_token_hash
        CHECK (invalidated_token_hash IS NULL OR octet_length(invalidated_token_hash) = 32),
    CONSTRAINT ck_company_invitation_history_details
        CHECK (details IS NULL OR jsonb_typeof(details) = 'object')
);
