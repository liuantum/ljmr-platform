-- Link each renewal request to the payment that paid for it, so admin/staff see the full picture
-- (customer, vehicle, document, amount, reference, payment status) and customers see "Processing".
ALTER TABLE renewal_requests ADD COLUMN IF NOT EXISTS transaction_id BIGINT REFERENCES transactions(id) ON DELETE SET NULL;
CREATE INDEX IF NOT EXISTS renewal_requests_transaction_idx ON renewal_requests(transaction_id);
CREATE INDEX IF NOT EXISTS renewal_requests_vehicle_idx ON renewal_requests(vehicle_id, document_key, created_at DESC);

-- Backfill: payments made before this fix never created their renewal requests
-- (the confirmation step failed silently). Create them now.
-- Paid ones go straight to "in progress"; manual payments still waiting for review stay "new".
INSERT INTO renewal_requests(vehicle_id, customer_id, document_key, assigned_staff_id, status, staff_note, transaction_id, created_at, updated_at)
SELECT DISTINCT ON (t.vehicle_id, d.doc)
       t.vehicle_id,
       COALESCE(t.customer_id, v.customer_id),
       d.doc,
       v.assigned_staff_id,
       CASE WHEN t.status = 'success' THEN 'in_progress' ELSE 'new' END,
       CASE WHEN t.status = 'success' THEN 'Payment confirmed (' || t.reference || ')' ELSE 'Awaiting payment verification (' || t.reference || ')' END,
       t.id,
       t.created_at,
       NOW()
FROM transactions t
JOIN vehicles v ON v.id = t.vehicle_id
CROSS JOIN LATERAL jsonb_array_elements_text(
  CASE WHEN jsonb_typeof(t.metadata->'documents') = 'array' THEN t.metadata->'documents' ELSE '[]'::jsonb END
) AS d(doc)
WHERE COALESCE(t.customer_id, v.customer_id) IS NOT NULL
  AND (t.status = 'success' OR (t.status = 'pending' AND t.payment_type = 'manual'))
  AND NOT EXISTS (
    SELECT 1 FROM renewal_requests r
    WHERE r.vehicle_id = t.vehicle_id AND r.document_key = d.doc
      AND (r.status IN ('new','assigned','in_progress') OR r.created_at >= t.created_at)
  )
ORDER BY t.vehicle_id, d.doc, t.created_at DESC
ON CONFLICT DO NOTHING;

-- Link requests that already exist (single-document flow) to their payment.
UPDATE renewal_requests r SET transaction_id = t.id
FROM transactions t
WHERE r.transaction_id IS NULL AND (t.metadata->>'renewal_request_id') = r.id::text;
