-- Mode "lihat sebagai": sesi singkat yang menandai admin asalnya.
ALTER TABLE sessions
  ADD COLUMN IF NOT EXISTS impersonated_by TEXT NULL;
