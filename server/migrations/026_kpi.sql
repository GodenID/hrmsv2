CREATE TABLE IF NOT EXISTS kpi_assignments (
  id UUID PRIMARY KEY DEFAULT gen_random_uuid(),
  username TEXT NOT NULL REFERENCES users(username) ON DELETE CASCADE,
  title TEXT NOT NULL,
  kind TEXT NOT NULL CHECK (kind IN ('project','client','percent_admin','note')),
  created_by TEXT NOT NULL REFERENCES users(username),
  created_at TIMESTAMPTZ NOT NULL DEFAULT now()
);
CREATE INDEX IF NOT EXISTS kpi_assignments_username_idx ON kpi_assignments(username);

CREATE TABLE IF NOT EXISTS kpi_entries (
  id UUID PRIMARY KEY DEFAULT gen_random_uuid(),
  assignment_id UUID NOT NULL REFERENCES kpi_assignments(id) ON DELETE CASCADE,
  period_month DATE NOT NULL,
  project_name TEXT NOT NULL DEFAULT '',
  amount BIGINT NOT NULL DEFAULT 0,
  client_name TEXT NOT NULL DEFAULT '',
  note TEXT NOT NULL DEFAULT '',
  percent_value NUMERIC(6,2),
  created_by TEXT NOT NULL REFERENCES users(username),
  created_at TIMESTAMPTZ NOT NULL DEFAULT now()
);
CREATE INDEX IF NOT EXISTS kpi_entries_assignment_period_idx ON kpi_entries(assignment_id, period_month);
