exports.up = (pgm) => {
  pgm.sql(`
    ALTER TABLE accounts
      ADD COLUMN deletion_cycle_id uuid,
      ADD COLUMN deletion_requested_at timestamptz,
      ADD COLUMN recovery_until timestamptz,
      ADD CONSTRAINT accounts_recovery_cycle_complete CHECK (
        (deletion_cycle_id IS NULL AND deletion_requested_at IS NULL AND recovery_until IS NULL)
        OR (deletion_cycle_id IS NOT NULL AND deletion_requested_at IS NOT NULL AND recovery_until IS NOT NULL
          AND recovery_until = deletion_requested_at + interval '720 hours')
      );
    CREATE UNIQUE INDEX accounts_deletion_cycle_id_uq ON accounts(deletion_cycle_id)
      WHERE deletion_cycle_id IS NOT NULL;
  `);
};

exports.down = (pgm) => {
  pgm.sql(`
    LOCK TABLE accounts IN ACCESS EXCLUSIVE MODE;
    DO $$ BEGIN
      IF EXISTS (SELECT 1 FROM accounts WHERE deletion_cycle_id IS NOT NULL) THEN
        RAISE EXCEPTION 'Account recovery cycle rollback requires no active cycles';
      END IF;
    END $$;
    DROP INDEX accounts_deletion_cycle_id_uq;
    ALTER TABLE accounts
      DROP CONSTRAINT accounts_recovery_cycle_complete,
      DROP COLUMN deletion_cycle_id,
      DROP COLUMN deletion_requested_at,
      DROP COLUMN recovery_until;
  `);
};
