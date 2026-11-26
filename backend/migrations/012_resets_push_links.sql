-- Password reset codes, mobile push devices, and hosted payment links.
CREATE TABLE IF NOT EXISTS password_resets (
  id BIGINT GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
  account_id BIGINT NOT NULL REFERENCES accounts(id) ON DELETE CASCADE,
  code_hash TEXT NOT NULL,
  attempts INTEGER NOT NULL DEFAULT 0,
  expires_at TIMESTAMPTZ NOT NULL,
  used_at TIMESTAMPTZ,
  created_at TIMESTAMPTZ NOT NULL DEFAULT NOW()
);
CREATE INDEX IF NOT EXISTS password_resets_account_idx ON password_resets(account_id, created_at DESC);

CREATE TABLE IF NOT EXISTS push_devices (
  id BIGINT GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
  account_id BIGINT NOT NULL REFERENCES accounts(id) ON DELETE CASCADE,
  token TEXT NOT NULL UNIQUE,
  platform TEXT NOT NULL DEFAULT '' CHECK (platform IN ('', 'android', 'ios', 'web')),
  created_at TIMESTAMPTZ NOT NULL DEFAULT NOW(),
  last_seen_at TIMESTAMPTZ NOT NULL DEFAULT NOW()
);
CREATE INDEX IF NOT EXISTS push_devices_account_idx ON push_devices(account_id);

ALTER TABLE transactions ADD COLUMN IF NOT EXISTS checkout_url TEXT;
CREATE INDEX IF NOT EXISTS transactions_pending_online_idx ON transactions(created_at) WHERE payment_type='online' AND status='pending';
