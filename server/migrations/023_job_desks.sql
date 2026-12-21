CREATE TABLE IF NOT EXISTS job_desks (
  id UUID PRIMARY KEY DEFAULT gen_random_uuid(),
  username TEXT NOT NULL REFERENCES users(username) ON DELETE CASCADE,
  title TEXT NOT NULL,
  description TEXT NOT NULL DEFAULT '',
  assigned_by TEXT NOT NULL REFERENCES users(username),
  report TEXT NOT NULL DEFAULT '',
  submitted_at TIMESTAMPTZ,
  created_at TIMESTAMPTZ NOT NULL DEFAULT now(),
  updated_at TIMESTAMPTZ NOT NULL DEFAULT now()
);

CREATE INDEX IF NOT EXISTS job_desks_username_idx ON job_desks(username);
CREATE INDEX IF NOT EXISTS job_desks_created_at_idx ON job_desks(created_at DESC);
