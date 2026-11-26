BEGIN;
ALTER TABLE integration_configs
  ADD COLUMN IF NOT EXISTS gateway_provider TEXT NOT NULL DEFAULT 'razorpay',
  ADD COLUMN IF NOT EXISTS gateway_environment TEXT NOT NULL DEFAULT 'sandbox',
  ADD COLUMN IF NOT EXISTS gateway_public_key TEXT NOT NULL DEFAULT '',
  ADD COLUMN IF NOT EXISTS gateway_api_version TEXT NOT NULL DEFAULT '2026-01-01',
  ADD COLUMN IF NOT EXISTS gateway_secrets_ciphertext TEXT NOT NULL DEFAULT '';

ALTER TABLE integration_configs DROP CONSTRAINT IF EXISTS integration_configs_gateway_provider_check;
ALTER TABLE integration_configs ADD CONSTRAINT integration_configs_gateway_provider_check
  CHECK (gateway_provider IN ('razorpay','cashfree'));
ALTER TABLE integration_configs DROP CONSTRAINT IF EXISTS integration_configs_gateway_environment_check;
ALTER TABLE integration_configs ADD CONSTRAINT integration_configs_gateway_environment_check
  CHECK (gateway_environment IN ('sandbox','live'));

UPDATE integration_configs SET
  base_url='https://api.perione.in', endpoint_path='/vahan/vehicleno', http_method='POST',
  param_name='', param_location='body', enabled=FALSE
WHERE service_key='vehicle_by_number';
UPDATE integration_configs SET gateway_provider='razorpay',gateway_environment='sandbox',gateway_api_version='2026-01-01'
WHERE service_key='payment_gateway';
COMMIT;
