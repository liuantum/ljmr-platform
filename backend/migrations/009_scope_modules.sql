BEGIN;

ALTER TABLE accounts ADD COLUMN IF NOT EXISTS territory TEXT NOT NULL DEFAULT '';
CREATE INDEX IF NOT EXISTS vehicles_assigned_staff_idx ON vehicles(assigned_staff_id,created_at DESC);
ALTER TABLE integration_configs ADD COLUMN IF NOT EXISTS challan_endpoint_path TEXT NOT NULL DEFAULT 'vahan/echallan';
ALTER TABLE integration_configs ADD COLUMN IF NOT EXISTS challan_http_method TEXT NOT NULL DEFAULT 'POST';
ALTER TABLE integration_configs ADD COLUMN IF NOT EXISTS challan_param_name TEXT NOT NULL DEFAULT 'vehicle_number';
ALTER TABLE integration_configs ADD COLUMN IF NOT EXISTS challan_param_location TEXT NOT NULL DEFAULT 'body';
ALTER TABLE integration_configs ADD COLUMN IF NOT EXISTS challan_request_params JSONB NOT NULL DEFAULT '{}'::jsonb;
ALTER TABLE integration_configs ADD COLUMN IF NOT EXISTS challan_response_root TEXT NOT NULL DEFAULT '';
ALTER TABLE integration_configs ADD COLUMN IF NOT EXISTS challan_field_map JSONB NOT NULL DEFAULT '{"challan_number":"challan_number","amount":"amount","status":"status","offence":"offence","issued_on":"issued_on","due_on":"due_on","issuing_authority":"issuing_authority"}'::jsonb;
ALTER TABLE integration_configs ADD COLUMN IF NOT EXISTS challan_enabled BOOLEAN NOT NULL DEFAULT FALSE;

CREATE TABLE IF NOT EXISTS vehicle_documents (
  id BIGINT GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
  vehicle_id BIGINT NOT NULL REFERENCES vehicles(id) ON DELETE CASCADE,
  document_type TEXT NOT NULL,
  file_name TEXT NOT NULL,
  mime_type TEXT NOT NULL CHECK (mime_type IN ('application/pdf','image/jpeg','image/png','image/webp')),
  file_data BYTEA NOT NULL,
  uploaded_by BIGINT REFERENCES accounts(id) ON DELETE SET NULL,
  created_at TIMESTAMPTZ NOT NULL DEFAULT NOW()
);

CREATE TABLE IF NOT EXISTS promotions (
  id BIGINT GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
  title TEXT NOT NULL,
  image_data BYTEA NOT NULL,
  image_mime TEXT NOT NULL CHECK (image_mime IN ('image/jpeg','image/png','image/webp')),
  target_url TEXT NOT NULL DEFAULT '',
  starts_at TIMESTAMPTZ,
  ends_at TIMESTAMPTZ,
  status TEXT NOT NULL DEFAULT 'draft' CHECK (status IN ('draft','scheduled','active','paused','ended')),
  created_by BIGINT REFERENCES accounts(id) ON DELETE SET NULL,
  created_at TIMESTAMPTZ NOT NULL DEFAULT NOW(),
  updated_at TIMESTAMPTZ NOT NULL DEFAULT NOW()
);
CREATE TABLE IF NOT EXISTS promotion_events (
  id BIGINT GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
  promotion_id BIGINT NOT NULL REFERENCES promotions(id) ON DELETE CASCADE,
  event_type TEXT NOT NULL CHECK (event_type IN ('impression','click')),
  visitor_token TEXT NOT NULL,
  created_at TIMESTAMPTZ NOT NULL DEFAULT NOW(),
  UNIQUE(promotion_id,event_type,visitor_token)
);

CREATE TABLE IF NOT EXISTS challans (
  id BIGINT GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
  vehicle_id BIGINT NOT NULL REFERENCES vehicles(id) ON DELETE CASCADE,
  challan_number TEXT NOT NULL UNIQUE,
  issuing_authority TEXT NOT NULL DEFAULT '',
  offence TEXT NOT NULL DEFAULT '',
  issued_on DATE,
  due_on DATE,
  amount NUMERIC(12,2) NOT NULL CHECK (amount >= 0),
  status TEXT NOT NULL DEFAULT 'open' CHECK (status IN ('open','paid','disputed','cancelled')),
  notes TEXT NOT NULL DEFAULT '',
  created_by BIGINT REFERENCES accounts(id) ON DELETE SET NULL,
  settled_by BIGINT REFERENCES accounts(id) ON DELETE SET NULL,
  settled_at TIMESTAMPTZ,
  created_at TIMESTAMPTZ NOT NULL DEFAULT NOW(),
  updated_at TIMESTAMPTZ NOT NULL DEFAULT NOW()
);
CREATE INDEX IF NOT EXISTS challans_status_due_idx ON challans(status,due_on);
ALTER TABLE challans ADD COLUMN IF NOT EXISTS data_source TEXT NOT NULL DEFAULT 'manual' CHECK(data_source IN ('manual','perione'));
ALTER TABLE challans ADD COLUMN IF NOT EXISTS provider_data JSONB NOT NULL DEFAULT '{}'::jsonb;
ALTER TABLE challans ADD COLUMN IF NOT EXISTS last_synced_at TIMESTAMPTZ;
ALTER TABLE challans DROP CONSTRAINT IF EXISTS challans_challan_number_key;
CREATE UNIQUE INDEX IF NOT EXISTS challans_vehicle_number_unique_idx ON challans(vehicle_id,challan_number);

CREATE TABLE IF NOT EXISTS renewal_requests (
  id BIGINT GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
  vehicle_id BIGINT NOT NULL REFERENCES vehicles(id) ON DELETE CASCADE,
  customer_id BIGINT NOT NULL REFERENCES accounts(id) ON DELETE CASCADE,
  document_key TEXT NOT NULL,
  assigned_staff_id BIGINT REFERENCES accounts(id) ON DELETE SET NULL,
  status TEXT NOT NULL DEFAULT 'new' CHECK (status IN ('new','assigned','in_progress','completed','declined')),
  customer_note TEXT NOT NULL DEFAULT '',
  staff_note TEXT NOT NULL DEFAULT '',
  created_at TIMESTAMPTZ NOT NULL DEFAULT NOW(),
  updated_at TIMESTAMPTZ NOT NULL DEFAULT NOW()
);
CREATE INDEX IF NOT EXISTS renewal_requests_queue_idx ON renewal_requests(status,assigned_staff_id,created_at);
CREATE UNIQUE INDEX IF NOT EXISTS renewal_requests_open_vehicle_document_idx ON renewal_requests(vehicle_id,document_key) WHERE status IN ('new','assigned','in_progress');

CREATE TABLE IF NOT EXISTS notification_channels (
  channel TEXT PRIMARY KEY CHECK (channel IN ('sms','whatsapp','email')),
  enabled BOOLEAN NOT NULL DEFAULT FALSE,
  provider TEXT NOT NULL DEFAULT '',
  public_config JSONB NOT NULL DEFAULT '{}'::jsonb,
  secrets_ciphertext TEXT NOT NULL DEFAULT '',
  updated_by BIGINT REFERENCES accounts(id) ON DELETE SET NULL,
  updated_at TIMESTAMPTZ NOT NULL DEFAULT NOW()
);
INSERT INTO notification_channels(channel,provider)
VALUES ('sms','bhashsms'),('whatsapp','bhashsms'),('email','smtp')
ON CONFLICT(channel) DO NOTHING;

CREATE TABLE IF NOT EXISTS message_templates (
  id BIGINT GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
  template_key TEXT NOT NULL UNIQUE,
  channel TEXT NOT NULL CHECK (channel IN ('sms','whatsapp','email')),
  title TEXT NOT NULL,
  body TEXT NOT NULL,
  enabled BOOLEAN NOT NULL DEFAULT TRUE,
  updated_by BIGINT REFERENCES accounts(id) ON DELETE SET NULL,
  updated_at TIMESTAMPTZ NOT NULL DEFAULT NOW()
);
INSERT INTO message_templates(template_key,channel,title,body) VALUES
 ('document_expiry_sms','sms','Document expiry alert','Hello {{owner_name}}, {{document}} for vehicle {{vehicle_number}} expires on {{expires_on}}. Please contact JMR Transport Services to renew.'),
 ('document_expiry_whatsapp','whatsapp','Document expiry alert','Hello {{owner_name}}, {{document}} for vehicle {{vehicle_number}} expires on {{expires_on}}. Please contact JMR Transport Services to renew.'),
 ('document_expiry_email','email','Vehicle document expiry reminder','Hello {{owner_name}}, {{document}} for vehicle {{vehicle_number}} expires on {{expires_on}}. Please contact JMR Transport Services to renew.')
ON CONFLICT(template_key) DO NOTHING;

ALTER TABLE reminders ADD COLUMN IF NOT EXISTS recipient TEXT NOT NULL DEFAULT '';
ALTER TABLE reminders ADD COLUMN IF NOT EXISTS message_log_id BIGINT REFERENCES message_logs(id) ON DELETE SET NULL;
ALTER TABLE message_logs ADD COLUMN IF NOT EXISTS sent_by BIGINT REFERENCES accounts(id) ON DELETE SET NULL;
ALTER TABLE staff_monthly_performance ADD COLUMN IF NOT EXISTS whatsapp_sent INTEGER NOT NULL DEFAULT 0;
ALTER TABLE staff_monthly_performance ADD COLUMN IF NOT EXISTS sms_sent INTEGER NOT NULL DEFAULT 0;

COMMIT;
