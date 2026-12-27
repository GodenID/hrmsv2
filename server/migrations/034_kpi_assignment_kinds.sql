-- Samakan batasan jenis indikator KPI di kpi_assignments dengan
-- kpi_template_items dan aplikasi (termasuk daily_task & monthly_target).
ALTER TABLE kpi_assignments DROP CONSTRAINT IF EXISTS kpi_assignments_kind_check;
ALTER TABLE kpi_assignments ADD CONSTRAINT kpi_assignments_kind_check
  CHECK (kind IN ('project','client','percent_admin','note','daily_task','monthly_target'));
