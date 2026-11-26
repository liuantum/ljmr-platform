-- Reminders are on for every customer without them having to do anything.
-- Accounts that never made a WhatsApp choice (customers moved from the old PHP site, or created before sign-up asked)
-- were stored as "off" and got no WhatsApp expiry alerts. Turn those on, and make "on" the default from now.
-- A customer who switched WhatsApp reminders off themselves (whatsapp_opt_in_updated_at is set) keeps their choice.
UPDATE accounts SET whatsapp_opt_in = TRUE
WHERE role = 'customer' AND whatsapp_opt_in = FALSE AND whatsapp_opt_in_updated_at IS NULL;
ALTER TABLE accounts ALTER COLUMN whatsapp_opt_in SET DEFAULT TRUE;
