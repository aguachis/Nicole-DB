CREATE TABLE public.platform_role_permission (
    role_code varchar(50) NOT NULL,
    permission_code varchar(80) NOT NULL,
    status char(1) NOT NULL DEFAULT 'A',
    created_at timestamptz(3) NOT NULL DEFAULT statement_timestamp(),

    CONSTRAINT pk_platform_role_permission PRIMARY KEY (role_code, permission_code),
    CONSTRAINT fk_platform_role_permission_role FOREIGN KEY (role_code) REFERENCES public.platform_role (role_code),
    CONSTRAINT fk_platform_role_permission_permission FOREIGN KEY (permission_code)
        REFERENCES public.platform_permission (permission_code),
    CONSTRAINT fk_platform_role_permission_status FOREIGN KEY (status) REFERENCES public.entity_status (status_code)
);
