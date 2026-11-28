-- Vehicles that match Vahan (PeriOne verified) and have their registration fee settled are approved automatically.
-- Turn the setting on (it shipped as off); admins can still switch it off in Settings > Automation.
INSERT INTO settings(key, value) VALUES ('auto_approve_matching_vahan', 'true'::jsonb)
ON CONFLICT (key) DO UPDATE SET value = 'true'::jsonb, updated_at = NOW();

-- Approve vehicles already waiting in that state, and tell their owners.
WITH approved AS (
  UPDATE vehicles SET approval_status = 'approved', updated_at = NOW()
  WHERE deleted_at IS NULL AND approval_status = 'pending' AND perione_status = 'verified'
    AND registration_fee_status IN ('paid', 'not_required')
  RETURNING id, vehicle_number, customer_id
), logged AS (
  INSERT INTO activity_logs(account_id, action, description)
  SELECT NULL, 'vehicle_auto_approved', 'Auto-approved ' || vehicle_number || ': matched Vahan and registration fee settled' FROM approved
)
INSERT INTO customer_notifications(account_id, kind, title, body, data)
SELECT customer_id, 'vehicle', 'Vehicle approved', vehicle_number || ' matched Vahan and is approved. Your JMR downloads are ready.',
       jsonb_build_object('type', 'vehicle', 'vehicle_id', id::text)
FROM approved WHERE customer_id IS NOT NULL;
