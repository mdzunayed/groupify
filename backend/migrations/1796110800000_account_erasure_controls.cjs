exports.up = (pgm) => {
  pgm.sql(`
    CREATE TABLE account_erasure_jobs (
      account_id uuid PRIMARY KEY REFERENCES accounts(id) ON DELETE RESTRICT,
      cycle_id uuid NOT NULL UNIQUE,
      requested_at timestamptz NOT NULL,
      due_at timestamptz NOT NULL,
      status text NOT NULL DEFAULT 'pending' CHECK (status IN ('pending', 'blocked', 'complete')),
      attempts integer NOT NULL DEFAULT 0 CHECK (attempts >= 0),
      last_attempt_at timestamptz,
      completed_at timestamptz,
      CHECK (due_at = requested_at + interval '720 hours'),
      CHECK ((status = 'complete') = (completed_at IS NOT NULL))
    );
    CREATE INDEX account_erasure_jobs_due_idx ON account_erasure_jobs(due_at, account_id)
      WHERE status <> 'complete';

    CREATE TABLE account_legal_holds (
      id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
      account_id uuid NOT NULL REFERENCES accounts(id) ON DELETE RESTRICT,
      category text NOT NULL CHECK (category IN (
        'account', 'profile', 'location', 'community', 'ride', 'chat', 'sos', 'logs', 'backup', 'media', 'device_queue'
      )),
      case_reference text NOT NULL CHECK (char_length(case_reference) BETWEEN 1 AND 100),
      reason_code text NOT NULL CHECK (reason_code IN ('legal_duty', 'active_dispute', 'unresolved_incident')),
      operator_reference text NOT NULL CHECK (char_length(operator_reference) BETWEEN 1 AND 100),
      created_at timestamptz NOT NULL DEFAULT clock_timestamp(),
      review_at timestamptz NOT NULL,
      expires_at timestamptz NOT NULL,
      released_at timestamptz,
      CHECK (review_at > created_at AND review_at <= expires_at),
      CHECK (expires_at <= created_at + interval '365 days'),
      CHECK (released_at IS NULL OR released_at >= created_at)
    );
    CREATE INDEX account_legal_holds_active_idx ON account_legal_holds(account_id, category, expires_at)
      WHERE released_at IS NULL;
  `);
};

exports.down = (pgm) => {
  pgm.sql(`
    LOCK TABLE account_erasure_jobs, account_legal_holds IN ACCESS EXCLUSIVE MODE;
    DO $$ BEGIN
      IF EXISTS (SELECT 1 FROM account_erasure_jobs) OR EXISTS (SELECT 1 FROM account_legal_holds) THEN
        RAISE EXCEPTION 'Erasure-control rollback requires empty job and hold tables';
      END IF;
    END $$;
    DROP TABLE account_legal_holds;
    DROP TABLE account_erasure_jobs;
  `);
};
