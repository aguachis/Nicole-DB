CREATE TABLE public.profile_permission (
    profile_permission_id uuid NOT NULL DEFAULT uuidv7(),
    profile_id uuid NOT NULL,
    permission_id uuid NOT NULL,
    status char(1) NOT NULL DEFAULT 'A',
    created_by varchar(80) NOT NULL,
    created_at timestamptz(0) NOT NULL DEFAULT statement_timestamp(),
    updated_by varchar(80),
    updated_at timestamptz(0),

    CONSTRAINT pk_profile_permission
        PRIMARY KEY (profile_permission_id),
    CONSTRAINT uq_profile_permission_profile_permission
        UNIQUE (profile_id, permission_id),
    CONSTRAINT fk_profile_permission_permission
        FOREIGN KEY (permission_id)
        REFERENCES public.permission (permission_id),
    CONSTRAINT fk_profile_permission_profile
        FOREIGN KEY (profile_id)
        REFERENCES public.profile (profile_id),
    CONSTRAINT fk_profile_permission_status
        FOREIGN KEY (status)
        REFERENCES public.entity_status (status_code)
);
