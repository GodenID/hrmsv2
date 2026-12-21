ALTER TABLE loan_installments ADD COLUMN IF NOT EXISTS paid_at TIMESTAMPTZ;
ALTER TABLE loan_installments ADD COLUMN IF NOT EXISTS paid_by TEXT REFERENCES users(username);
