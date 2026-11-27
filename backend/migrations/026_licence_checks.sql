-- Customers must add a driving licence verified on Vahan when they add a vehicle.
-- Each successful licence lookup is recorded so the server (not the app) decides what was verified.
CREATE TABLE IF NOT EXISTS licence_checks (
  id BIGINT GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
  account_id BIGINT NOT NULL REFERENCES accounts(id) ON DELETE CASCADE,
  driving_license TEXT NOT NULL,
  lmv_mcmg_valid_until DATE,
  transport_valid_until DATE,
  details JSONB NOT NULL DEFAULT '{}'::jsonb,
  checked_at TIMESTAMPTZ NOT NULL DEFAULT NOW()
);
CREATE INDEX IF NOT EXISTS licence_checks_account_idx ON licence_checks(account_id, driving_license, checked_at DESC);
