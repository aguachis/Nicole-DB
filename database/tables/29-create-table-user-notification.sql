-- Notificaciones internas de Nicole para asignaciones de perfil e invitaciones recibidas.
CREATE TABLE public.user_notification (
    user_notification_id uuid NOT NULL DEFAULT uuidv7(),
    user_id uuid NOT NULL,
    company_id uuid,
    notification_code varchar(32) NOT NULL,
    payload jsonb NOT NULL,
    created_at timestamptz(3) NOT NULL DEFAULT clock_timestamp(),
    read_at timestamptz(3),

    CONSTRAINT pk_user_notification
        PRIMARY KEY (user_notification_id),
    CONSTRAINT fk_user_notification_user
        FOREIGN KEY (user_id) REFERENCES public.app_user (user_id),
    CONSTRAINT fk_user_notification_company
        FOREIGN KEY (company_id) REFERENCES public.company (company_id),
    CONSTRAINT ck_user_notification_code
        CHECK (notification_code IN ('PROFILE_ASSIGNED', 'INVITATION_RECEIVED')),
    CONSTRAINT ck_user_notification_payload
        CHECK (jsonb_typeof(payload) = 'object'),
    CONSTRAINT ck_user_notification_read
        CHECK (read_at IS NULL OR (isfinite(read_at) AND read_at >= created_at))
);
