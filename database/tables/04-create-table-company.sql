CREATE TABLE public.company (
    company_id uuid NOT NULL DEFAULT uuidv7(),
    identification varchar(13) NOT NULL,
    trade_name varchar(150),
    business_name varchar(200) NOT NULL,
    main_address varchar(500),
    email varchar(150),
    taxpayer_type_id char(1),
    tax_regime_id uuid,
    is_accounting_required boolean,
    is_special_taxpayer boolean,
    special_taxpayer_resolution varchar(50),
    is_withholding_agent boolean,
    withholding_agent_resolution varchar(50),
    is_qualified_artisan boolean,
    artisan_qualification varchar(10),
    status char(1) NOT NULL DEFAULT 'A',
    representative_id uuid,
    parent_company_id uuid,
    environment varchar(30) NOT NULL DEFAULT 'TEST',
    currency varchar(3) NOT NULL DEFAULT 'USD',
    timezone varchar(60) NOT NULL DEFAULT 'America/Guayaquil',
    language_code varchar(3) NOT NULL DEFAULT 'es',
    setup_draft jsonb,
    setup_completed_by uuid,
    setup_completed_at timestamptz(3) CHECK (isfinite(setup_completed_at)),
    created_by varchar(80) NOT NULL,
    created_at timestamptz(0) NOT NULL DEFAULT statement_timestamp(),
    updated_by varchar(80),
    updated_at timestamptz(0),

    CONSTRAINT pk_company
        PRIMARY KEY (company_id),
    CONSTRAINT ck_company_ruc
        CHECK (identification ~ '^[0-9]{13}$'),
    CONSTRAINT ck_company_business_name_not_blank
        CHECK (business_name ~ '[^[:space:]]'),
    CONSTRAINT ck_company_trade_name CHECK (trade_name ~ '[^[:space:]]'),
    CONSTRAINT ck_company_main_address CHECK (main_address ~ '[^[:space:]]'),
    CONSTRAINT ck_company_email
        CHECK (email ~ '^[^[:space:]@]+@[^[:space:]@]+[.][^[:space:]@]+$'),
    CONSTRAINT uq_company_identification
        UNIQUE (identification),
    CONSTRAINT fk_company_parent
        FOREIGN KEY (parent_company_id)
        REFERENCES public.company (company_id),
    CONSTRAINT fk_company_representative
        FOREIGN KEY (company_id, representative_id)
        REFERENCES public.person (company_id, person_id),
    -- Solo la identidad propuesta y la provincia aún sin cantón necesitan datos transitorios.
    CONSTRAINT ck_company_setup_draft CHECK (jsonb_typeof(setup_draft) = 'object'),
    CONSTRAINT ck_company_setup CHECK (
        (setup_completed_at IS NULL AND setup_completed_by IS NULL) OR
        (setup_completed_at IS NOT NULL AND setup_completed_by IS NOT NULL AND setup_draft IS NULL
         AND representative_id IS NOT NULL AND main_address IS NOT NULL AND email IS NOT NULL)
    ),
    CONSTRAINT fk_company_status
        FOREIGN KEY (status)
        REFERENCES public.entity_status (status_code),
    -- La FK compuesta no evalúa pares incompletos. Validar también cada dato del borrador.
    CONSTRAINT fk_company_taxpayer_type
        FOREIGN KEY (taxpayer_type_id) REFERENCES public.taxpayer_type (taxpayer_type_id),
    CONSTRAINT fk_company_tax_regime
        FOREIGN KEY (tax_regime_id) REFERENCES public.tax_regime (tax_regime_id),
    CONSTRAINT fk_company_taxpayer_type_regime
        FOREIGN KEY (taxpayer_type_id, tax_regime_id)
        REFERENCES public.taxpayer_type_regime (taxpayer_type_id, tax_regime_id),
    CONSTRAINT ck_company_special_taxpayer_resolution
        CHECK (special_taxpayer_resolution IS NULL OR
               (is_special_taxpayer IS TRUE AND special_taxpayer_resolution ~ '[^[:space:]]')),
    CONSTRAINT ck_company_withholding_agent_resolution
        CHECK (withholding_agent_resolution IS NULL OR
               (is_withholding_agent IS TRUE AND withholding_agent_resolution ~ '[^[:space:]]')),
    CONSTRAINT ck_company_artisan_qualification
        CHECK (artisan_qualification IS NULL OR
               (is_qualified_artisan IS TRUE AND artisan_qualification ~ '[^[:space:]]')),
    CONSTRAINT ck_company_tax_setup CHECK (setup_completed_at IS NULL OR (
        taxpayer_type_id IS NOT NULL AND tax_regime_id IS NOT NULL
        AND is_accounting_required IS NOT NULL
        AND is_special_taxpayer IS NOT DISTINCT FROM (special_taxpayer_resolution IS NOT NULL)
        AND is_withholding_agent IS NOT DISTINCT FROM (withholding_agent_resolution IS NOT NULL)
        AND is_qualified_artisan IS NOT DISTINCT FROM (artisan_qualification IS NOT NULL)
    )),
    CONSTRAINT ck_company_environment
        CHECK (environment IN ('TEST', 'PROD')),
    CONSTRAINT ck_company_currency
        CHECK (currency = 'USD'),
    CONSTRAINT ck_company_timezone
        CHECK (timezone IN ('America/Guayaquil', 'Pacific/Galapagos')),
    CONSTRAINT ck_company_language_code
        CHECK (language_code = 'es'),
    CONSTRAINT ck_company_parent_company
        CHECK (parent_company_id IS NULL OR parent_company_id <> company_id)
);

-- Parte del bootstrap nuevo. Cierra la referencia circular empresa/persona.
ALTER TABLE public.person ADD CONSTRAINT fk_person_company
    FOREIGN KEY (company_id) REFERENCES public.company (company_id);
