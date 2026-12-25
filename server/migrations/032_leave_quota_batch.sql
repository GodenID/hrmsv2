ALTER TABLE leave_quota_adjustments ADD COLUMN IF NOT EXISTS batch_id UUID;
CREATE INDEX IF NOT EXISTS leave_quota_adjustments_batch_idx ON leave_quota_adjustments(batch_id);
