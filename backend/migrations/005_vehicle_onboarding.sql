BEGIN;

ALTER TABLE vehicles
  ADD COLUMN IF NOT EXISTS data_source TEXT NOT NULL DEFAULT 'manual'
    CHECK (data_source IN ('manual', 'perione')),
  ADD COLUMN IF NOT EXISTS vahan_checked_at TIMESTAMPTZ,
  ADD COLUMN IF NOT EXISTS vahan_reference TEXT,
  ADD COLUMN IF NOT EXISTS assigned_staff_id BIGINT REFERENCES accounts(id) ON DELETE SET NULL;

CREATE INDEX IF NOT EXISTS vehicles_assigned_staff_idx ON vehicles(assigned_staff_id, created_at DESC);

COMMIT;
