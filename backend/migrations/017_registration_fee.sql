-- Vehicle registration fee (₹50 by default, the 'vehicle_registration_fee' setting) for vehicles customers add.
-- Vehicles added by staff/admin and all existing vehicles are 'not_required'.
ALTER TABLE vehicles ADD COLUMN IF NOT EXISTS registration_fee_status TEXT NOT NULL DEFAULT 'not_required';
ALTER TABLE vehicles DROP CONSTRAINT IF EXISTS vehicles_registration_fee_status_check;
ALTER TABLE vehicles ADD CONSTRAINT vehicles_registration_fee_status_check CHECK (registration_fee_status IN ('not_required', 'unpaid', 'paid'));
ALTER TABLE vehicles ADD COLUMN IF NOT EXISTS registration_transaction_id BIGINT REFERENCES transactions(id) ON DELETE SET NULL;
CREATE INDEX IF NOT EXISTS vehicles_registration_fee_idx ON vehicles(registration_fee_status) WHERE registration_fee_status = 'unpaid';

INSERT INTO settings (key, value) VALUES ('registration_fee_enabled', 'true'::jsonb) ON CONFLICT (key) DO NOTHING;
