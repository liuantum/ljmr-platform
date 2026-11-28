-- 032_device_push_tokens.sql
-- Store FCM device push tokens for accounts (Android & iOS)
CREATE TABLE IF NOT EXISTS device_push_tokens (
  id BIGINT GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
  account_id BIGINT NOT NULL REFERENCES accounts(id) ON DELETE CASCADE,
  device_token TEXT NOT NULL,
  platform TEXT NOT NULL CHECK (platform IN ('android', 'ios', 'web')),
  created_at TIMESTAMPTZ NOT NULL DEFAULT NOW(),
  updated_at TIMESTAMPTZ NOT NULL DEFAULT NOW()
);

CREATE UNIQUE INDEX IF NOT EXISTS device_push_tokens_token_idx ON device_push_tokens(device_token);
CREATE INDEX IF NOT EXISTS device_push_tokens_account_idx ON device_push_tokens(account_id);
