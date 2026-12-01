exports.up = (pgm) => {
  pgm.sql(`
    ALTER TABLE accounts DROP CONSTRAINT accounts_state_check;
    ALTER TABLE accounts
      ADD CONSTRAINT accounts_state_check CHECK (state IN ('active', 'deactivating', 'deactivated', 'recovering')),
      ADD CONSTRAINT accounts_deactivating_has_cycle CHECK (state <> 'deactivating' OR deletion_cycle_id IS NOT NULL);
    DROP TRIGGER ride_consent_on_account_deactivation ON accounts;
    CREATE TRIGGER ride_consent_on_account_deactivation AFTER UPDATE OF state ON accounts
      FOR EACH ROW WHEN (OLD.state = 'active' AND NEW.state IN ('deactivating', 'deactivated'))
      EXECUTE FUNCTION revoke_ride_location_consent();
    DROP TRIGGER ride_speaker_on_account_deactivation ON accounts;
    CREATE TRIGGER ride_speaker_on_account_deactivation AFTER UPDATE OF state ON accounts
      FOR EACH ROW WHEN (OLD.state = 'active' AND NEW.state IN ('deactivating', 'deactivated'))
      EXECUTE FUNCTION release_ride_speaker_slot();
  `);
};

exports.down = (pgm) => {
  pgm.sql(`
    LOCK TABLE accounts IN ACCESS EXCLUSIVE MODE;
    DO $$ BEGIN
      IF EXISTS (SELECT 1 FROM accounts WHERE state = 'deactivating') THEN
        RAISE EXCEPTION 'Deactivation-state rollback requires no pending deactivations';
      END IF;
    END $$;
    ALTER TABLE accounts
      DROP CONSTRAINT accounts_deactivating_has_cycle,
      DROP CONSTRAINT accounts_state_check;
    ALTER TABLE accounts ADD CONSTRAINT accounts_state_check CHECK (state IN ('active', 'deactivated', 'recovering'));
    DROP TRIGGER ride_consent_on_account_deactivation ON accounts;
    CREATE TRIGGER ride_consent_on_account_deactivation AFTER UPDATE OF state ON accounts
      FOR EACH ROW WHEN (OLD.state = 'active' AND NEW.state = 'deactivated')
      EXECUTE FUNCTION revoke_ride_location_consent();
    DROP TRIGGER ride_speaker_on_account_deactivation ON accounts;
    CREATE TRIGGER ride_speaker_on_account_deactivation AFTER UPDATE OF state ON accounts
      FOR EACH ROW WHEN (OLD.state = 'active' AND NEW.state = 'deactivated')
      EXECUTE FUNCTION release_ride_speaker_slot();
  `);
};
