BEGIN;
ALTER TABLE transactions ADD COLUMN IF NOT EXISTS manual_proof_data BYTEA;
ALTER TABLE transactions ADD COLUMN IF NOT EXISTS manual_proof_type TEXT;
CREATE UNIQUE INDEX IF NOT EXISTS transactions_manual_utr_unique_idx ON transactions(manual_utr) WHERE manual_utr IS NOT NULL AND manual_utr <> '';
COMMIT;
