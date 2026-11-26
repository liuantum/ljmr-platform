BEGIN;

CREATE TABLE IF NOT EXISTS integration_configs (
  service_key TEXT PRIMARY KEY,
  display_name TEXT NOT NULL,
  enabled BOOLEAN NOT NULL DEFAULT FALSE,
  base_url TEXT NOT NULL DEFAULT '',
  endpoint_path TEXT NOT NULL DEFAULT '',
  http_method TEXT NOT NULL DEFAULT 'GET' CHECK (http_method IN ('GET','POST')),
  param_name TEXT NOT NULL DEFAULT '',
  param_location TEXT NOT NULL DEFAULT 'query' CHECK (param_location IN ('query','body')),
  request_params JSONB NOT NULL DEFAULT '{}'::jsonb,
  response_root TEXT NOT NULL DEFAULT '',
  field_map JSONB NOT NULL DEFAULT '{}'::jsonb,
  headers_ciphertext TEXT NOT NULL DEFAULT '',
  updated_by BIGINT REFERENCES accounts(id) ON DELETE SET NULL,
  updated_at TIMESTAMPTZ NOT NULL DEFAULT NOW()
);

ALTER TABLE integration_configs ADD COLUMN IF NOT EXISTS request_params JSONB NOT NULL DEFAULT '{}'::jsonb;

INSERT INTO integration_configs(service_key,display_name,param_name) VALUES
  ('vehicle_by_number','PeriOne Vahan','vehicle_number'),
  ('payment_gateway','Payment Gateway','')
ON CONFLICT(service_key) DO NOTHING;

COMMIT;
