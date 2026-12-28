CREATE TABLE public.province (
    province_code varchar(2) NOT NULL,
    name varchar(100) NOT NULL,
    status char(1) NOT NULL DEFAULT 'A',
    created_at timestamptz(0) NOT NULL DEFAULT statement_timestamp(),
    updated_at timestamptz(0),

    CONSTRAINT pk_province PRIMARY KEY (province_code),
    CONSTRAINT uq_province_name UNIQUE (name),
    CONSTRAINT ck_province_code CHECK (province_code ~ '^[0-9]{2}$'),
    CONSTRAINT ck_province_name CHECK (name ~ '[^[:space:]]'),
    CONSTRAINT fk_province_status FOREIGN KEY (status) REFERENCES public.entity_status (status_code)
);
