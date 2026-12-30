CREATE TABLE public.tax_regime (
    tax_regime_id uuid NOT NULL DEFAULT uuidv7(),
    code varchar(30) NOT NULL,
    name varchar(100) NOT NULL,
    description varchar(150),
    status char(1) NOT NULL DEFAULT 'A',
    created_at timestamptz(0) NOT NULL DEFAULT statement_timestamp(),
    updated_at timestamptz(0),

    CONSTRAINT pk_tax_regime PRIMARY KEY (tax_regime_id),
    CONSTRAINT uq_tax_regime_code UNIQUE (code),
    CONSTRAINT ck_tax_regime_code CHECK (code ~ '^[A-Z][A-Z0-9_]*$'),
    CONSTRAINT uq_tax_regime_name UNIQUE (name),
    CONSTRAINT ck_tax_regime_name CHECK (name ~ '[^[:space:]]'),
    CONSTRAINT fk_tax_regime_status FOREIGN KEY (status) REFERENCES public.entity_status (status_code)
);
