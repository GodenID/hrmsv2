-- Master data perusahaan untuk KPI (terpisah dari entity event).
CREATE TABLE IF NOT EXISTS kpi_companies (
  id UUID PRIMARY KEY DEFAULT gen_random_uuid(),
  name TEXT NOT NULL,
  active BOOLEAN NOT NULL DEFAULT TRUE,
  created_at TIMESTAMPTZ NOT NULL DEFAULT now()
);

CREATE UNIQUE INDEX IF NOT EXISTS kpi_companies_name_idx
  ON kpi_companies (lower(btrim(name)));

INSERT INTO kpi_companies(name) VALUES
  ('Prasasti Selaras'),
  ('Mutiari Garden'),
  ('Wood and Steel')
ON CONFLICT DO NOTHING;

-- Pindahkan FK kpi_assignments.entity_id dari event_entities ke kpi_companies.
ALTER TABLE kpi_assignments DROP CONSTRAINT IF EXISTS kpi_assignments_entity_id_fkey;
UPDATE kpi_assignments
  SET entity_id = NULL
  WHERE entity_id IS NOT NULL
    AND NOT EXISTS (SELECT 1 FROM kpi_companies c WHERE c.id = kpi_assignments.entity_id);
ALTER TABLE kpi_assignments
  ADD CONSTRAINT kpi_assignments_entity_id_fkey
  FOREIGN KEY (entity_id) REFERENCES kpi_companies(id) ON DELETE SET NULL;
