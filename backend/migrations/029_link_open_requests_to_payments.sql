-- Open renewal requests created before a payment (no transaction linked) were skipped by 028.
-- Link each to the latest successful or pending-manual payment on the same vehicle that covers its document.
WITH match AS (
  SELECT DISTINCT ON (r.id) r.id AS request_id, t.id AS tx_id, t.status AS tx_status, t.reference
  FROM renewal_requests r
  JOIN transactions t ON t.vehicle_id = r.vehicle_id
  WHERE r.transaction_id IS NULL
    AND r.status IN ('new','assigned','in_progress')
    AND (t.status = 'success' OR (t.status = 'pending' AND t.payment_type = 'manual'))
    AND (
      (jsonb_typeof(t.metadata->'documents') = 'array' AND t.metadata->'documents' ? r.document_key)
      OR t.metadata->>'document' = r.document_key
    )
  ORDER BY r.id, t.created_at DESC
)
UPDATE renewal_requests r
SET transaction_id = m.tx_id,
    status = CASE WHEN m.tx_status = 'success' THEN 'in_progress' ELSE r.status END,
    staff_note = COALESCE(NULLIF(r.staff_note, '') || ' · ', '') ||
                 CASE WHEN m.tx_status = 'success' THEN 'Payment confirmed (' ELSE 'Awaiting payment verification (' END || m.reference || ')',
    updated_at = NOW()
FROM match m
WHERE r.id = m.request_id;
