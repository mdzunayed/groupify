exports.up = (pgm) => {
  pgm.sql(`
    ALTER TABLE accounts DROP CONSTRAINT accounts_state_check;
    ALTER TABLE accounts ADD CONSTRAINT accounts_state_check
      CHECK (state IN ('active', 'deactivating', 'deactivated', 'recovering', 'erased'));
    ALTER TABLE communities ADD COLUMN archived_at timestamptz;
    CREATE INDEX communities_archived_idx ON communities(archived_at) WHERE archived_at IS NOT NULL;
    ALTER TABLE account_erasure_jobs ADD COLUMN tombstone_account_id uuid UNIQUE REFERENCES accounts(id) ON DELETE RESTRICT;
    ALTER TABLE account_erasure_jobs ADD COLUMN last_error_code text
      CHECK (last_error_code IS NULL OR last_error_code IN ('legal_hold', 'unresolved_sos', 'mongo_unavailable', 'sql_unavailable', 'recovery_pending'));
    CREATE FUNCTION guard_erasure_hold() RETURNS trigger LANGUAGE plpgsql AS $$
    DECLARE current_state text;
    BEGIN
      SELECT state INTO current_state FROM accounts WHERE id = NEW.account_id FOR UPDATE;
      IF current_state = 'erased' THEN
        RAISE EXCEPTION 'An erased account cannot gain a legal hold';
      END IF;
      RETURN NEW;
    END $$;
    CREATE TRIGGER account_legal_hold_guard BEFORE INSERT OR UPDATE ON account_legal_holds
      FOR EACH ROW EXECUTE FUNCTION guard_erasure_hold();
  `);
};

exports.down = (pgm) => {
  pgm.sql(`
    LOCK TABLE accounts, communities, account_erasure_jobs IN ACCESS EXCLUSIVE MODE;
    DO $$ BEGIN
      IF EXISTS (SELECT 1 FROM accounts WHERE state = 'erased') OR
         EXISTS (SELECT 1 FROM communities WHERE archived_at IS NOT NULL) OR
         EXISTS (SELECT 1 FROM account_erasure_jobs WHERE tombstone_account_id IS NOT NULL) THEN
        RAISE EXCEPTION 'Erasure-state rollback requires no erased accounts or archived communities';
      END IF;
    END $$;
    ALTER TABLE account_erasure_jobs DROP COLUMN last_error_code, DROP COLUMN tombstone_account_id;
    DROP TRIGGER account_legal_hold_guard ON account_legal_holds;
    DROP FUNCTION guard_erasure_hold();
    DROP INDEX communities_archived_idx;
    ALTER TABLE communities DROP COLUMN archived_at;
    ALTER TABLE accounts DROP CONSTRAINT accounts_state_check;
    ALTER TABLE accounts ADD CONSTRAINT accounts_state_check
      CHECK (state IN ('active', 'deactivating', 'deactivated', 'recovering'));
  `);
};
