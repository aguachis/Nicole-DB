-- Invitaciones para incorporar o reincorporar personas con consentimiento explícito.
CREATE TABLE public.company_invitation (
    company_invitation_id uuid NOT NULL DEFAULT uuidv7(),
    company_id uuid NOT NULL,
    person_id uuid NOT NULL,
    email varchar(254) NOT NULL,
    offered_profile_id uuid NOT NULL,
    created_by_user_id uuid NOT NULL,
    created_by_profile_id uuid NOT NULL,
    responsible_user_id uuid NOT NULL,
    responsible_profile_id uuid NOT NULL,
    token_hash bytea NOT NULL,
    status varchar(16) NOT NULL DEFAULT 'PENDING',
    created_at timestamptz(3) NOT NULL DEFAULT statement_timestamp(),
    sent_at timestamptz(3) NOT NULL DEFAULT statement_timestamp(),
    expires_at timestamptz(3) NOT NULL,
    resolved_at timestamptz(3),
    resolved_by_user_id uuid,
    consent_evidence jsonb,
    updated_at timestamptz(3),

    CONSTRAINT pk_company_invitation
        PRIMARY KEY (company_invitation_id),
    CONSTRAINT uq_company_invitation_company_id
        UNIQUE (company_id, company_invitation_id),
    CONSTRAINT uq_company_invitation_token_hash
        UNIQUE (token_hash),
    CONSTRAINT fk_company_invitation_company
        FOREIGN KEY (company_id) REFERENCES public.company (company_id),
    CONSTRAINT fk_company_invitation_person
        FOREIGN KEY (company_id, person_id) REFERENCES public.person (company_id, person_id),
    CONSTRAINT fk_company_invitation_profile
        FOREIGN KEY (offered_profile_id, company_id) REFERENCES public.profile (profile_id, company_id),
    CONSTRAINT fk_company_invitation_creator_user
        FOREIGN KEY (created_by_user_id) REFERENCES public.app_user (user_id),
    CONSTRAINT fk_company_invitation_creator_profile
        FOREIGN KEY (created_by_profile_id, company_id) REFERENCES public.profile (profile_id, company_id),
    CONSTRAINT fk_company_invitation_responsible_user
        FOREIGN KEY (responsible_user_id) REFERENCES public.app_user (user_id),
    CONSTRAINT fk_company_invitation_responsible_profile
        FOREIGN KEY (responsible_profile_id, company_id) REFERENCES public.profile (profile_id, company_id),
    CONSTRAINT fk_company_invitation_resolved_user
        FOREIGN KEY (resolved_by_user_id) REFERENCES public.app_user (user_id),
    CONSTRAINT ck_company_invitation_email
        CHECK (email = lower(btrim(email)) AND email ~ '^[^[:space:]@]+@[^[:space:]@]+[.][^[:space:]@]+$'),
    CONSTRAINT ck_company_invitation_token_hash
        CHECK (octet_length(token_hash) = 32),
    CONSTRAINT ck_company_invitation_status
        CHECK (status IN ('PENDING', 'ACCEPTED', 'REJECTED', 'CANCELLED', 'EXPIRED')),
    CONSTRAINT ck_company_invitation_period
        CHECK (isfinite(created_at) AND isfinite(sent_at) AND isfinite(expires_at)
               AND sent_at >= created_at AND expires_at > sent_at),
    CONSTRAINT ck_company_invitation_outcome
        CHECK ((status = 'PENDING') = (resolved_at IS NULL)),
    CONSTRAINT ck_company_invitation_evidence
        CHECK (consent_evidence IS NULL OR jsonb_typeof(consent_evidence) = 'object')
);

-- Una sola invitación pendiente por empresa y ficha local.
CREATE UNIQUE INDEX uq_company_invitation_pending
    ON public.company_invitation (company_id, person_id)
    WHERE status = 'PENDING';
