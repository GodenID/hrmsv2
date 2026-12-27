-- Cakupan perusahaan per item template KPI (NULL = umum / semua perusahaan).
ALTER TABLE kpi_template_items
  ADD COLUMN IF NOT EXISTS entity_id UUID REFERENCES kpi_companies(id) ON DELETE SET NULL;
CREATE INDEX IF NOT EXISTS kpi_template_items_entity_idx
  ON kpi_template_items(entity_id);
