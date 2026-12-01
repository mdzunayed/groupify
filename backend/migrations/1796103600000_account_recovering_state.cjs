exports.up = (pgm) => {
  pgm.sql(`
    ALTER TABLE accounts DROP CONSTRAINT accounts_state_check;
    ALTER TABLE accounts
      ADD CONSTRAINT accounts_state_check CHECK (state IN ('active', 'deactivated', 'recovering')),
      ADD CONSTRAINT accounts_recovering_has_cycle CHECK (state <> 'recovering' OR deletion_cycle_id IS NOT NULL);
  `);
};

exports.down = (pgm) => {
  pgm.sql(`
    LOCK TABLE accounts IN ACCESS EXCLUSIVE MODE;
    DO $$ BEGIN
      IF EXISTS (SELECT 1 FROM accounts WHERE state = 'recovering') THEN
        RAISE EXCEPTION 'Recovery-state rollback requires no pending recoveries';
      END IF;
    END $$;
    ALTER TABLE accounts
      DROP CONSTRAINT accounts_recovering_has_cycle,
      DROP CONSTRAINT accounts_state_check;
    ALTER TABLE accounts ADD CONSTRAINT accounts_state_check CHECK (state IN ('active', 'deactivated'));
  `);
};
