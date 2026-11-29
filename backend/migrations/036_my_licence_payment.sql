-- Track whether the customer has paid the ₹25 DL download fee for their own saved driving licence.
ALTER TABLE customer_licences
  ADD COLUMN IF NOT EXISTS dl_paid BOOLEAN NOT NULL DEFAULT FALSE;
