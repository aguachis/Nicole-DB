-- El prefijo del código DPA identifica a la provincia y conserva los ceros iniciales.
CREATE TABLE public.canton (
    canton_code varchar(4) NOT NULL,
    province_code varchar(2) GENERATED ALWAYS AS (left(canton_code, 2)) STORED NOT NULL,
    name varchar(100) NOT NULL,
    status char(1) NOT NULL DEFAULT 'A',
    created_at timestamptz(0) NOT NULL DEFAULT statement_timestamp(),
    updated_at timestamptz(0),

    CONSTRAINT pk_canton PRIMARY KEY (canton_code),
    CONSTRAINT uq_canton_province_name UNIQUE (province_code, name),
    CONSTRAINT ck_canton_code CHECK (canton_code ~ '^[0-9]{4}$'),
    CONSTRAINT ck_canton_name CHECK (name ~ '[^[:space:]]'),
    CONSTRAINT fk_canton_province FOREIGN KEY (province_code) REFERENCES public.province (province_code),
    CONSTRAINT fk_canton_status FOREIGN KEY (status) REFERENCES public.entity_status (status_code)
);
