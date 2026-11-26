-- Platform enhancements: audit trail, soft deletes, OTP codes, 2FA,
-- PeriOne multi-API configuration, emission norms and verification diffs.

ALTER TABLE vehicles ADD COLUMN IF NOT EXISTS emission_norm TEXT NOT NULL DEFAULT '';
ALTER TABLE vehicles ADD COLUMN IF NOT EXISTS deleted_at TIMESTAMPTZ;
ALTER TABLE vehicles ADD COLUMN IF NOT EXISTS perione_status TEXT NOT NULL DEFAULT 'unverified';
ALTER TABLE vehicles ADD COLUMN IF NOT EXISTS perione_verified_at TIMESTAMPTZ;
ALTER TABLE vehicles ADD COLUMN IF NOT EXISTS perione_diff JSONB NOT NULL DEFAULT '{}'::jsonb;
ALTER TABLE vehicles ADD COLUMN IF NOT EXISTS last_alert_at TIMESTAMPTZ;

CREATE INDEX IF NOT EXISTS vehicles_deleted_at_idx ON vehicles(deleted_at);
CREATE INDEX IF NOT EXISTS vehicles_last_alert_idx ON vehicles(last_alert_at);

ALTER TABLE accounts ADD COLUMN IF NOT EXISTS two_factor_enabled BOOLEAN NOT NULL DEFAULT FALSE;

CREATE TABLE IF NOT EXISTS otp_codes (
  id BIGINT GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
  phone TEXT NOT NULL,
  code_hash TEXT NOT NULL,
  purpose TEXT NOT NULL CHECK (purpose IN ('login', 'register', '2fa', 'reset')),
  attempts INT NOT NULL DEFAULT 0,
  expires_at TIMESTAMPTZ NOT NULL,
  created_at TIMESTAMPTZ NOT NULL DEFAULT NOW(),
  verified_at TIMESTAMPTZ,
  channel TEXT NOT NULL DEFAULT 'whatsapp'
);
CREATE INDEX IF NOT EXISTS otp_codes_phone_idx ON otp_codes(phone, purpose, created_at DESC);

CREATE TABLE IF NOT EXISTS perione_api_configs (
  api_key TEXT PRIMARY KEY,
  display_name TEXT NOT NULL,
  enabled BOOLEAN NOT NULL DEFAULT FALSE,
  endpoint_path TEXT NOT NULL DEFAULT '',
  http_method TEXT NOT NULL DEFAULT 'POST' CHECK (http_method IN ('GET', 'POST')),
  param_name TEXT NOT NULL DEFAULT '',
  param_location TEXT NOT NULL DEFAULT 'body' CHECK (param_location IN ('query', 'body')),
  request_params JSONB NOT NULL DEFAULT '{}'::jsonb,
  response_root TEXT NOT NULL DEFAULT '',
  field_map JSONB NOT NULL DEFAULT '{}'::jsonb,
  daily_limit INT NOT NULL DEFAULT 1000,
  calls_today INT NOT NULL DEFAULT 0,
  cost_per_call NUMERIC(10,2) NOT NULL DEFAULT 0.00,
  timeout_ms INT NOT NULL DEFAULT 15000,
  last_call_at TIMESTAMPTZ,
  last_counter_reset DATE NOT NULL DEFAULT CURRENT_DATE,
  updated_at TIMESTAMPTZ NOT NULL DEFAULT NOW()
);

-- Seed all 9 PeriOne APIs from the Postman collection
INSERT INTO perione_api_configs (api_key, display_name, endpoint_path, http_method, param_name, param_location, field_map) VALUES
  ('vehicledetailsbynumber', 'RC by Vehicle Number', 'vehicledetailsbynumber', 'POST', 'vehicle_number', 'body', '{"owner_name": "rcOwnerName", "vehicle_class": "rcVhClassDesc", "fuel_type": "rcFuelDesc", "emission_norm": "rcNormsDesc", "registration_date": "rcRegnDt", "fitness_valid_until": "rcFitUpto", "insurance_valid_until": "rcInsuranceUpto", "tax_valid_until": "rcTaxUpto", "pucc_valid_until": "rcPuccUpto"}'::jsonb),
  ('vehicledetailsbychasisnumber', 'RC by Chassis Number', 'vehicledetailsbychasisnumber', 'POST', 'chassis_number', 'body', '{"owner_name": "rcOwnerName", "vehicle_number": "rcRegnNo", "vehicle_class": "rcVhClassDesc", "fuel_type": "rcFuelDesc", "registration_date": "rcRegnDt", "fitness_valid_until": "rcFitUpto", "insurance_valid_until": "rcInsuranceUpto", "tax_valid_until": "rcTaxUpto", "pucc_valid_until": "rcPuccUpto"}'::jsonb),
  ('vahan_dl', 'Driving Licence Verify', 'vahan/dl', 'POST', 'dl_no', 'body', '{"dl_number": "dl_number", "holder_name": "name", "lmv_mcmg_valid_until": "nt_validity_to", "transport_valid_until": "tr_validity_to"}'::jsonb),
  ('echallan', 'e-Challan / Fines', 'vahan/echallan', 'POST', 'vehicle_number', 'body', '{"challan_number": "challan_number", "amount": "amount", "status": "status", "offence": "offence", "issued_on": "issued_on", "due_on": "due_on", "issuing_authority": "issuing_authority"}'::jsonb),
  ('getgst', 'GST Details', 'vahan/getgst', 'POST', 'gstin', 'body', '{"trade_name": "tradeNam", "legal_name": "lgnm", "status": "sts"}'::jsonb),
  ('fastagByVehicle', 'FASTag by Vehicle', 'Fastag/vehno', 'POST', 'vehicleno', 'body', '{"tag_id": "tagId", "bank": "bankName", "status": "status"}'::jsonb),
  ('fastagByVehicleOrTag', 'FASTag by Vehicle or Tag', 'Fastag/VehORtagid', 'POST', 'search_val', 'body', '{"tag_id": "tagId", "balance": "balance", "status": "status"}'::jsonb),
  ('tollDetails', 'Toll Transaction Details', 'toll-details', 'POST', 'vehicle_number', 'body', '{"toll_name": "tollName", "amount": "amount", "timestamp": "readerTime"}'::jsonb),
  ('newRequest', 'General / Other Vahan Lookup', 'new-request', 'POST', 'query', 'body', '{}'::jsonb)
ON CONFLICT (api_key) DO NOTHING;

-- Seed default settings
INSERT INTO settings (key, value) VALUES
  ('alert_thresholds', '[15, 7, 5, 4, 3, 2, 1, 0]'::jsonb),
  ('alert_send_time', '"09:00"'::jsonb),
  ('alert_channels', '["whatsapp", "sms"]'::jsonb),
  ('alert_templates', '{"expired": "veh_docs2109", "critical": "veh_docexp219", "urgent": "veh_doc7re219", "warning": "veh_doc15re219", "test": "veh_notif2109"}'::jsonb),
  ('auto_approve_matching_vahan', 'false'::jsonb),
  ('logs_retention_days', '90'::jsonb),
  ('two_factor_admin_staff', 'false'::jsonb)
ON CONFLICT (key) DO NOTHING;

