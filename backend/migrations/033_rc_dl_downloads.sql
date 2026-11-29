-- Track generated RC lookups (from Get RC quick action) and separate ₹25 RC / DL download payments.
CREATE TABLE IF NOT EXISTS generated_rcs (
  id BIGSERIAL PRIMARY KEY,
  customer_id BIGINT NOT NULL REFERENCES accounts(id) ON DELETE CASCADE,
  vehicle_number TEXT NOT NULL,
  vehicle_id BIGINT REFERENCES vehicles(id) ON DELETE SET NULL,
  rc_data JSONB NOT NULL DEFAULT '{}'::jsonb,
  paid BOOLEAN NOT NULL DEFAULT FALSE,
  transaction_id BIGINT REFERENCES transactions(id) ON DELETE SET NULL,
  created_at TIMESTAMPTZ NOT NULL DEFAULT NOW(),
  updated_at TIMESTAMPTZ NOT NULL DEFAULT NOW(),
  UNIQUE (customer_id, vehicle_number)
);

CREATE INDEX IF NOT EXISTS idx_generated_rcs_customer ON generated_rcs(customer_id, created_at DESC);

CREATE TABLE IF NOT EXISTS document_download_payments (
  id BIGSERIAL PRIMARY KEY,
  customer_id BIGINT NOT NULL REFERENCES accounts(id) ON DELETE CASCADE,
  vehicle_id BIGINT NOT NULL REFERENCES vehicles(id) ON DELETE CASCADE,
  doc_kind TEXT NOT NULL CHECK (doc_kind IN ('rc', 'dl')),
  transaction_id BIGINT REFERENCES transactions(id) ON DELETE SET NULL,
  paid_at TIMESTAMPTZ NOT NULL DEFAULT NOW(),
  UNIQUE (customer_id, vehicle_id, doc_kind)
);

INSERT INTO settings(key, value) VALUES
  ('rc_download_fee', '25'::jsonb),
  ('dl_download_fee', '25'::jsonb)
ON CONFLICT (key) DO NOTHING;
