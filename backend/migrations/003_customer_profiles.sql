BEGIN;
ALTER TABLE accounts ADD COLUMN IF NOT EXISTS address TEXT;
ALTER TABLE accounts ADD COLUMN IF NOT EXISTS city TEXT;
ALTER TABLE accounts ADD COLUMN IF NOT EXISTS state TEXT;
ALTER TABLE accounts ADD COLUMN IF NOT EXISTS postal_code VARCHAR(10);
ALTER TABLE accounts ADD COLUMN IF NOT EXISTS terms_accepted_at TIMESTAMPTZ;
CREATE INDEX IF NOT EXISTS transactions_customer_created_idx ON transactions(customer_id, created_at DESC);
COMMIT;
