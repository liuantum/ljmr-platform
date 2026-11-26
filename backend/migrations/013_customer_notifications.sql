-- In-app notification inbox for customers (Notifications screen).
-- Rows come from every push-worthy event (payments, approvals, renewals) plus expiry reminders and promotions,
-- which are added when the customer opens the inbox. dedupe_key stops the same reminder being added twice.
CREATE TABLE IF NOT EXISTS customer_notifications (
  id BIGINT GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
  account_id BIGINT NOT NULL REFERENCES accounts(id) ON DELETE CASCADE,
  kind TEXT NOT NULL CHECK (kind IN ('reminder', 'payment', 'renewal', 'vehicle', 'promotion', 'update')),
  title TEXT NOT NULL,
  body TEXT NOT NULL DEFAULT '',
  data JSONB NOT NULL DEFAULT '{}'::jsonb,
  dedupe_key TEXT,
  read_at TIMESTAMPTZ,
  created_at TIMESTAMPTZ NOT NULL DEFAULT NOW()
);
CREATE INDEX IF NOT EXISTS customer_notifications_account_idx ON customer_notifications(account_id, created_at DESC);
CREATE UNIQUE INDEX IF NOT EXISTS customer_notifications_dedupe_idx ON customer_notifications(account_id, dedupe_key) WHERE dedupe_key IS NOT NULL;
