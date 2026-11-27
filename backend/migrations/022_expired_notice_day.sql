-- Expiry alerts also send a one-time "has EXPIRED" WhatsApp message the day after a document expires.
-- Those reminders are recorded with threshold_days = -1, so allow that value.
DO $$
DECLARE c text;
BEGIN
  FOR c IN SELECT conname FROM pg_constraint
           WHERE conrelid = 'reminders'::regclass AND contype = 'c' AND pg_get_constraintdef(oid) ILIKE '%threshold_days%'
  LOOP
    EXECUTE format('ALTER TABLE reminders DROP CONSTRAINT %I', c);
  END LOOP;
END $$;
ALTER TABLE reminders ADD CONSTRAINT reminders_threshold_days_check CHECK (threshold_days >= -1);

-- The 8-15 day WhatsApp template is veh_doc15ren09 (an earlier default had a typo).
UPDATE notification_channels
   SET public_config = jsonb_set(public_config, '{template_warning}', '"veh_doc15ren09"')
 WHERE channel = 'whatsapp' AND public_config->>'template_warning' = 'veh_doc15re219';
UPDATE settings SET value = jsonb_set(value, '{warning}', '"veh_doc15ren09"')
 WHERE key = 'alert_templates' AND jsonb_typeof(value) = 'object' AND value->>'warning' = 'veh_doc15re219';
