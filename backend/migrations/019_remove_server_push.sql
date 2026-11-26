-- Server push (Firebase Cloud Messaging) is removed. Expiry reminders are scheduled on the phone by the app.
-- Past 'push' rows in reminders stay as history, so the channel check is left as it is.
DROP TABLE IF EXISTS push_devices;
