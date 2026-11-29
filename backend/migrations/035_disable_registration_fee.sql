-- Disable the vehicle-add registration fee by default so customers can add vehicles without paying.
INSERT INTO settings(key, value) VALUES ('registration_fee_enabled', 'false'::jsonb)
ON CONFLICT (key) DO UPDATE SET value = 'false'::jsonb, updated_at = NOW();
