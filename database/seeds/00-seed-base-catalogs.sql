-- Catálogos iniciales de PostgreSQL. Conservar los registros que ya tengan la misma clave.
BEGIN;

INSERT INTO public.entity_status (
    status_code, status_name, status_description, is_active, sort_order
) VALUES
    ('A', 'Activo',   'Registro habilitado',    true,  1),
    ('I', 'Inactivo', 'Registro deshabilitado', false, 2)
ON CONFLICT (status_code) DO NOTHING;

INSERT INTO public.identification_type (
    identification_type_id, code, name, description, min_length, max_length,
    is_numeric_only, allows_natural_person, allows_legal_entity, is_billing_allowed, status
) VALUES
    ('04', 'RUC', 'RUC', 'Registro Único de Contribuyentes',
     13, 13, true, true, true, true, 'A'),
    ('05', 'CEDULA', 'CÉDULA', 'Cédula ecuatoriana',
     10, 10, true, true, false, true, 'A'),
    ('06', 'PASAPORTE', 'PASAPORTE', 'Pasaporte',
     3, 20, false, true, false, true, 'A'),
    ('07', 'CONSUMIDOR_FINAL', 'CONSUMIDOR FINAL', 'Identificación de consumidor final',
     13, 13, true, true, false, true, 'A'),
    ('08', 'IDENTIFICACION_EXTERIOR', 'IDENTIFICACIÓN DEL EXTERIOR', 'Identificación extranjera',
     3, 20, false, true, true, true, 'A')
ON CONFLICT (identification_type_id) DO NOTHING;

INSERT INTO public.person_type (
    person_type_id, name, description, status
) VALUES
    ('N', 'Persona natural', 'Persona individual con identidad civil', 'A'),
    ('J', 'Persona jurídica', 'Entidad legal', 'A'),
    ('P', 'Persona pública', 'Entidad pública', 'A')
ON CONFLICT (person_type_id) DO NOTHING;

INSERT INTO public.taxpayer_type (taxpayer_type_id, name, description) VALUES
    ('N', 'Persona natural', 'Contribuyente persona natural'),
    ('S', 'Sociedad', 'Contribuyente sociedad')
ON CONFLICT (taxpayer_type_id) DO NOTHING;

INSERT INTO public.tax_regime (code, name) VALUES
    ('GENERAL', 'Régimen general'),
    ('RIMPE_NP', 'RIMPE Negocio Popular'),
    ('RIMPE_EM', 'RIMPE Emprendedor'),
    ('SIMPLIFIED', 'Régimen simplificado de sociedades')
ON CONFLICT (code) DO NOTHING;

INSERT INTO public.taxpayer_type_regime (taxpayer_type_id, tax_regime_id)
SELECT pair.type_id, r.tax_regime_id
FROM (VALUES
    ('N', 'GENERAL'), ('N', 'RIMPE_EM'), ('N', 'RIMPE_NP'),
    ('S', 'GENERAL'), ('S', 'RIMPE_EM'), ('S', 'SIMPLIFIED')
) AS pair(type_id, code)
JOIN public.tax_regime r USING (code)
ON CONFLICT (taxpayer_type_id, tax_regime_id) DO NOTHING;

COMMIT;
