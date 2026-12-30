-- Solo el propietario puede asignar roles globales. El alta empresarial nunca escribe aquí.
CREATE TABLE public.user_platform_role (
    user_id uuid NOT NULL,
    role_code varchar(50) NOT NULL,
    status char(1) NOT NULL DEFAULT 'A',
    granted_at timestamptz(3) NOT NULL DEFAULT statement_timestamp(),
    granted_by name NOT NULL DEFAULT session_user,

    CONSTRAINT pk_user_platform_role PRIMARY KEY (user_id, role_code),
    CONSTRAINT fk_user_platform_role_user FOREIGN KEY (user_id) REFERENCES public.app_user (user_id),
    CONSTRAINT fk_user_platform_role_role FOREIGN KEY (role_code) REFERENCES public.platform_role (role_code),
    CONSTRAINT fk_user_platform_role_status FOREIGN KEY (status) REFERENCES public.entity_status (status_code)
);
