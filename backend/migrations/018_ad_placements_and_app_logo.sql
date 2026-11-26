-- Ads: every promotion now has a placement and can be an image or a short video.
--   banner     - the existing slider on the public home page and customer Home
--   floating   - small card that floats over the app; the visitor can close it
--   fullscreen - full-screen ad shown over the app (image or video) with a close/skip button
-- The app logo lives in settings under 'app_logo' (falls back to the document logo, then the built-in one).
ALTER TABLE promotions ADD COLUMN IF NOT EXISTS placement TEXT NOT NULL DEFAULT 'banner';
ALTER TABLE promotions DROP CONSTRAINT IF EXISTS promotions_placement_check;
ALTER TABLE promotions ADD CONSTRAINT promotions_placement_check CHECK (placement IN ('banner', 'floating', 'fullscreen'));

ALTER TABLE promotions ADD COLUMN IF NOT EXISTS media_type TEXT NOT NULL DEFAULT 'image';
ALTER TABLE promotions DROP CONSTRAINT IF EXISTS promotions_media_type_check;
ALTER TABLE promotions ADD CONSTRAINT promotions_media_type_check CHECK (media_type IN ('image', 'video'));

ALTER TABLE promotions DROP CONSTRAINT IF EXISTS promotions_image_mime_check;
ALTER TABLE promotions ADD CONSTRAINT promotions_image_mime_check CHECK (image_mime IN ('image/jpeg', 'image/png', 'image/webp', 'video/mp4', 'video/webm'));

-- Full-screen ads: how often a visitor sees it, and how many seconds before the close button appears.
ALTER TABLE promotions ADD COLUMN IF NOT EXISTS frequency TEXT NOT NULL DEFAULT 'session';
ALTER TABLE promotions DROP CONSTRAINT IF EXISTS promotions_frequency_check;
ALTER TABLE promotions ADD CONSTRAINT promotions_frequency_check CHECK (frequency IN ('session', 'daily', 'always'));
ALTER TABLE promotions ADD COLUMN IF NOT EXISTS close_delay_seconds INT NOT NULL DEFAULT 3;
ALTER TABLE promotions DROP CONSTRAINT IF EXISTS promotions_close_delay_check;
ALTER TABLE promotions ADD CONSTRAINT promotions_close_delay_check CHECK (close_delay_seconds BETWEEN 0 AND 15);

-- Count closes as well as views and clicks.
ALTER TABLE promotion_events DROP CONSTRAINT IF EXISTS promotion_events_event_type_check;
ALTER TABLE promotion_events ADD CONSTRAINT promotion_events_event_type_check CHECK (event_type IN ('impression', 'click', 'close'));

CREATE INDEX IF NOT EXISTS promotions_live_idx ON promotions(placement, status);
