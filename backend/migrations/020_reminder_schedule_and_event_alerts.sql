-- One reminder schedule for everything: the server's SMS/WhatsApp/email alerts and the reminders the app schedules on
-- the phone both read 'alert_thresholds' (Admin → Settings → Alerts & security).
-- Move the untouched old default to 15, 10, then 5..1 days before expiry. A schedule the admin changed is kept.
UPDATE settings SET value = '[15, 10, 5, 4, 3, 2, 1]'::jsonb, updated_at = NOW()
WHERE key = 'alert_thresholds' AND value = '[15, 7, 5, 4, 3, 2, 1, 0]'::jsonb;

-- Instant SMS/email to the customer when a vehicle is approved, a payment is confirmed or a document is renewed.
-- Off until the admin picks channels (SMS costs money and may need a DLT-registered template).
INSERT INTO settings (key, value) VALUES ('event_alert_channels', '[]'::jsonb) ON CONFLICT (key) DO NOTHING;
