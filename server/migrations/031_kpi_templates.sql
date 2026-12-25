-- Template KPI per divisi (mis. Business Development: 3 KPI utama + lainnya).
CREATE TABLE IF NOT EXISTS kpi_templates (
  id UUID PRIMARY KEY DEFAULT gen_random_uuid(),
  division TEXT NOT NULL,
  name TEXT NOT NULL,
  active BOOLEAN NOT NULL DEFAULT TRUE,
  created_by TEXT REFERENCES users(username) ON DELETE SET NULL,
  created_at TIMESTAMPTZ NOT NULL DEFAULT now()
);

CREATE INDEX IF NOT EXISTS kpi_templates_division_idx ON kpi_templates(division);

CREATE TABLE IF NOT EXISTS kpi_template_items (
  id UUID PRIMARY KEY DEFAULT gen_random_uuid(),
  template_id UUID NOT NULL REFERENCES kpi_templates(id) ON DELETE CASCADE,
  title TEXT NOT NULL,
  kind TEXT NOT NULL CHECK (kind IN ('project','client','percent_admin','note','daily_task','monthly_target')),
  daily_target NUMERIC(14,2),
  sort_order INT NOT NULL DEFAULT 0,
  created_at TIMESTAMPTZ NOT NULL DEFAULT now()
);

CREATE INDEX IF NOT EXISTS kpi_template_items_template_idx ON kpi_template_items(template_id);

ALTER TABLE kpi_assignments
  ADD COLUMN IF NOT EXISTS template_id UUID REFERENCES kpi_templates(id) ON DELETE SET NULL;

CREATE INDEX IF NOT EXISTS kpi_assignments_template_idx ON kpi_assignments(template_id);

-- Template bawaan Business Development: 3 KPI utama + aktivitas lainnya.
WITH new_t AS (
  INSERT INTO kpi_templates(division, name)
  SELECT 'businessDevelopment', 'KPI Business Development'
  WHERE NOT EXISTS (SELECT 1 FROM kpi_templates WHERE division = 'businessDevelopment')
  RETURNING id
)
INSERT INTO kpi_template_items(template_id, title, kind, sort_order)
SELECT new_t.id, v.title, v.kind, v.sort_order
FROM new_t,
     (VALUES
        ('Closing penjualan', 'project', 0),
        ('Customer & area baru', 'client', 1),
        ('Tingkat keuntungan', 'percent_admin', 2),
        ('Aktivitas lainnya', 'note', 3)
     ) AS v(title, kind, sort_order);
