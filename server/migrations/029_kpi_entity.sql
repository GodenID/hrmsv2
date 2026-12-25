ALTER TABLE kpi_assignments ADD COLUMN IF NOT EXISTS entity_id UUID REFERENCES event_entities(id) ON DELETE SET NULL;
CREATE INDEX IF NOT EXISTS kpi_assignments_entity_idx ON kpi_assignments(entity_id);
