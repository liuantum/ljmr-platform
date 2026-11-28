-- 1) Password recovery without WhatsApp: customers prove who they are with their date of birth
--    (plus their licence or a vehicle number when they have one on file).
ALTER TABLE accounts ADD COLUMN IF NOT EXISTS date_of_birth DATE;

-- 2) The driving licence is now the customer's own record, not part of a vehicle.
--    One licence per customer, with a passport-size photo and a signature for the JMR Licence Card.
CREATE TABLE IF NOT EXISTS customer_licences (
  account_id BIGINT PRIMARY KEY REFERENCES accounts(id) ON DELETE CASCADE,
  driving_license TEXT NOT NULL DEFAULT '',
  date_of_birth DATE,
  holder_name TEXT NOT NULL DEFAULT '',
  licence_status TEXT NOT NULL DEFAULT '',
  licence_type TEXT NOT NULL DEFAULT '',
  licence_classes TEXT NOT NULL DEFAULT '',
  issue_date DATE,
  lmv_mcmg_valid_until DATE,
  transport_valid_until DATE,
  verified_at TIMESTAMPTZ,
  photo_data BYTEA,
  photo_mime TEXT NOT NULL DEFAULT '',
  photo_updated_at TIMESTAMPTZ,
  signature_data BYTEA,
  signature_mime TEXT NOT NULL DEFAULT '',
  signature_updated_at TIMESTAMPTZ,
  created_at TIMESTAMPTZ NOT NULL DEFAULT NOW(),
  updated_at TIMESTAMPTZ NOT NULL DEFAULT NOW()
);

-- Carry over the licence customers already entered on a vehicle (latest one wins).
INSERT INTO customer_licences (account_id, driving_license, lmv_mcmg_valid_until, transport_valid_until)
SELECT DISTINCT ON (v.customer_id) v.customer_id, upper(regexp_replace(v.driving_license, '\s+', '', 'g')), v.lmv_mcmg_valid_until, v.transport_valid_until
FROM vehicles v
WHERE v.customer_id IS NOT NULL AND v.deleted_at IS NULL AND COALESCE(trim(v.driving_license), '') <> ''
ORDER BY v.customer_id, v.updated_at DESC
ON CONFLICT (account_id) DO NOTHING;

-- 3) Photos customers upload for a vehicle: the C-book (RC book) and a front photo of the vehicle.
--    JMR staff verify them. PUC renewal needs both; road tax renewal needs the C-book.
CREATE TABLE IF NOT EXISTS vehicle_uploads (
  id BIGINT GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
  vehicle_id BIGINT NOT NULL REFERENCES vehicles(id) ON DELETE CASCADE,
  kind TEXT NOT NULL CHECK (kind IN ('rc_book', 'vehicle_front')),
  file_data BYTEA NOT NULL,
  mime TEXT NOT NULL,
  size_bytes INTEGER NOT NULL DEFAULT 0,
  uploaded_by BIGINT REFERENCES accounts(id) ON DELETE SET NULL,
  status TEXT NOT NULL DEFAULT 'pending' CHECK (status IN ('pending', 'verified', 'rejected')),
  review_note TEXT NOT NULL DEFAULT '',
  reviewed_by BIGINT REFERENCES accounts(id) ON DELETE SET NULL,
  reviewed_at TIMESTAMPTZ,
  created_at TIMESTAMPTZ NOT NULL DEFAULT NOW()
);
-- The latest upload of each kind is the one that counts; uploading again replaces it.
CREATE UNIQUE INDEX IF NOT EXISTS vehicle_uploads_vehicle_kind_idx ON vehicle_uploads(vehicle_id, kind);
CREATE INDEX IF NOT EXISTS vehicle_uploads_review_idx ON vehicle_uploads(status, created_at DESC);
