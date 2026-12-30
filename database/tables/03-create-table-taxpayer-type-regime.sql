CREATE TABLE public.taxpayer_type_regime (
    taxpayer_type_id char(1) NOT NULL,
    tax_regime_id uuid NOT NULL,
    status char(1) NOT NULL DEFAULT 'A',
    created_at timestamptz(0) NOT NULL DEFAULT statement_timestamp(),
    updated_at timestamptz(0),

    CONSTRAINT pk_taxpayer_type_regime PRIMARY KEY (taxpayer_type_id, tax_regime_id),
    CONSTRAINT fk_taxpayer_type_regime_type
        FOREIGN KEY (taxpayer_type_id) REFERENCES public.taxpayer_type (taxpayer_type_id),
    CONSTRAINT fk_taxpayer_type_regime_regime
        FOREIGN KEY (tax_regime_id) REFERENCES public.tax_regime (tax_regime_id),
    CONSTRAINT fk_taxpayer_type_regime_status FOREIGN KEY (status) REFERENCES public.entity_status (status_code)
);
