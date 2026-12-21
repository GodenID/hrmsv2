CREATE TABLE IF NOT EXISTS loan_settings (
  id INT PRIMARY KEY DEFAULT 1,
  enabled BOOLEAN NOT NULL DEFAULT FALSE,
  updated_at TIMESTAMPTZ NOT NULL DEFAULT now(),
  CONSTRAINT loan_settings_singleton CHECK (id = 1)
);

INSERT INTO loan_settings(id, enabled) VALUES (1, FALSE)
ON CONFLICT (id) DO NOTHING;

CREATE TABLE IF NOT EXISTS loans (
  id UUID PRIMARY KEY DEFAULT gen_random_uuid(),
  username TEXT NOT NULL REFERENCES users(username) ON DELETE CASCADE,
  amount BIGINT NOT NULL CHECK (amount > 0 AND amount <= 1000000),
  reason TEXT NOT NULL DEFAULT '',
  installment_count INT NOT NULL CHECK (installment_count > 0 AND installment_count <= 24),
  installment_amount BIGINT NOT NULL CHECK (installment_amount > 0),
  deduction_day INT NOT NULL DEFAULT 28,
  status TEXT NOT NULL DEFAULT 'pending', -- pending | approved | rejected
  approved_by TEXT REFERENCES users(username),
  approved_at TIMESTAMPTZ,
  note TEXT NOT NULL DEFAULT '',
  created_at TIMESTAMPTZ NOT NULL DEFAULT now(),
  updated_at TIMESTAMPTZ NOT NULL DEFAULT now()
);

CREATE INDEX IF NOT EXISTS loans_username_idx ON loans(username);
CREATE INDEX IF NOT EXISTS loans_status_idx ON loans(status);
CREATE INDEX IF NOT EXISTS loans_created_at_idx ON loans(created_at DESC);

CREATE TABLE IF NOT EXISTS loan_installments (
  id UUID PRIMARY KEY DEFAULT gen_random_uuid(),
  loan_id UUID NOT NULL REFERENCES loans(id) ON DELETE CASCADE,
  installment_no INT NOT NULL,
  due_date DATE NOT NULL,
  amount BIGINT NOT NULL,
  created_at TIMESTAMPTZ NOT NULL DEFAULT now(),
  UNIQUE(loan_id, installment_no)
);

CREATE INDEX IF NOT EXISTS loan_installments_loan_idx ON loan_installments(loan_id);
