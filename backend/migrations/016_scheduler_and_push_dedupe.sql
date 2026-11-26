-- Push expiry alerts are de-duplicated in the reminders table like WhatsApp/SMS/email.
ALTER TABLE reminders DROP CONSTRAINT IF EXISTS reminders_channel_check;
ALTER TABLE reminders ADD CONSTRAINT reminders_channel_check CHECK (channel IN ('sms', 'whatsapp', 'email', 'push'));

-- WhatsApp OTPs must use an approved AUTHENTICATION template. Empty means codes are sent by SMS.
INSERT INTO settings (key, value) VALUES ('otp_whatsapp_template', '""'::jsonb) ON CONFLICT (key) DO NOTHING;
