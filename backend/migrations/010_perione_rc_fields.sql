BEGIN;

ALTER TABLE integration_configs
  ADD COLUMN IF NOT EXISTS vahan_environment TEXT NOT NULL DEFAULT 'production'
    CHECK (vahan_environment IN ('production','staging')),
  ADD COLUMN IF NOT EXISTS vahan_service TEXT NOT NULL DEFAULT 'vahan';

UPDATE integration_configs
SET base_url = COALESCE(NULLIF(base_url,''),'https://api.perione.in'),
    endpoint_path = COALESCE(NULLIF(endpoint_path,''),'vahan/vehicleno'),
    http_method = CASE WHEN COALESCE(endpoint_path,'')='' THEN 'POST' ELSE http_method END,
    param_name = COALESCE(NULLIF(param_name,''),'vehicle_number'),
    param_location = CASE WHEN COALESCE(endpoint_path,'')='' THEN 'body' ELSE param_location END,
    vahan_service = 'vahan',
    vahan_environment = COALESCE(NULLIF(vahan_environment,''),'production')
WHERE service_key='vehicle_by_number';

ALTER TABLE vehicles
  ADD COLUMN IF NOT EXISTS insurance_policy_no TEXT NOT NULL DEFAULT '',
  ADD COLUMN IF NOT EXISTS financer TEXT NOT NULL DEFAULT '',
  ADD COLUMN IF NOT EXISTS unladen_weight NUMERIC(12,2),
  ADD COLUMN IF NOT EXISTS manufacturer_month_year TEXT NOT NULL DEFAULT '',
  ADD COLUMN IF NOT EXISTS seat_capacity INTEGER,
  ADD COLUMN IF NOT EXISTS insurance_company TEXT NOT NULL DEFAULT '',
  ADD COLUMN IF NOT EXISTS sale_amount NUMERIC(14,2),
  ADD COLUMN IF NOT EXISTS present_address TEXT NOT NULL DEFAULT '',
  ADD COLUMN IF NOT EXISTS permanent_address TEXT NOT NULL DEFAULT '',
  ADD COLUMN IF NOT EXISTS body_type_desc TEXT NOT NULL DEFAULT '',
  ADD COLUMN IF NOT EXISTS purchase_date DATE,
  ADD COLUMN IF NOT EXISTS tax_valid_until_text TEXT NOT NULL DEFAULT '',
  ADD COLUMN IF NOT EXISTS maker_desc TEXT NOT NULL DEFAULT '',
  ADD COLUMN IF NOT EXISTS maker_model TEXT NOT NULL DEFAULT '',
  ADD COLUMN IF NOT EXISTS vehicle_type TEXT NOT NULL DEFAULT '',
  ADD COLUMN IF NOT EXISTS cylinder_count INTEGER,
  ADD COLUMN IF NOT EXISTS wheelbase NUMERIC(12,2),
  ADD COLUMN IF NOT EXISTS vahan_data JSONB NOT NULL DEFAULT '{}'::jsonb;

COMMIT;
