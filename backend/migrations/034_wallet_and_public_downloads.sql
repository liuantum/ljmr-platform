-- Wallet balance & ledger for customers, plus public RC/DL download orders (no login required).
ALTER TABLE accounts
  ADD COLUMN IF NOT EXISTS wallet_balance NUMERIC(12, 2) NOT NULL DEFAULT 0;

CREATE TABLE IF NOT EXISTS wallet_transactions (
  id BIGSERIAL PRIMARY KEY,
  customer_id BIGINT NOT NULL REFERENCES accounts(id) ON DELETE CASCADE,
  type TEXT NOT NULL CHECK (type IN ('credit', 'debit')),
  amount NUMERIC(12, 2) NOT NULL CHECK (amount > 0),
  balance_after NUMERIC(12, 2) NOT NULL,
  description TEXT NOT NULL,
  reference TEXT,
  transaction_id BIGINT REFERENCES transactions(id) ON DELETE SET NULL,
  created_at TIMESTAMPTZ NOT NULL DEFAULT NOW()
);

CREATE INDEX IF NOT EXISTS idx_wallet_tx_customer ON wallet_transactions(customer_id, created_at DESC);

CREATE TABLE IF NOT EXISTS public_document_orders (
  id BIGSERIAL PRIMARY KEY,
  order_ref TEXT NOT NULL UNIQUE,
  doc_kind TEXT NOT NULL CHECK (doc_kind IN ('rc', 'dl')),
  identifier TEXT NOT NULL,
  dob TEXT,
  doc_data JSONB NOT NULL DEFAULT '{}'::jsonb,
  amount NUMERIC(12, 2) NOT NULL,
  paid BOOLEAN NOT NULL DEFAULT FALSE,
  provider_order_id TEXT,
  checkout_url TEXT,
  created_at TIMESTAMPTZ NOT NULL DEFAULT NOW(),
  updated_at TIMESTAMPTZ NOT NULL DEFAULT NOW()
);

CREATE INDEX IF NOT EXISTS idx_public_doc_orders_ref ON public_document_orders(order_ref);
