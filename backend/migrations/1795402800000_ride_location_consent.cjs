exports.up = (pgm) => {
  pgm.sql(`
    CREATE TABLE ride_location_consents (
      ride_id uuid NOT NULL,
      account_id uuid NOT NULL,
      granted_at timestamptz NOT NULL,
      revoked_at timestamptz,
      PRIMARY KEY (ride_id, account_id),
      FOREIGN KEY (ride_id, account_id) REFERENCES ride_participants(ride_id, account_id) ON DELETE RESTRICT,
      CHECK (revoked_at IS NULL OR revoked_at >= granted_at)
    );
    CREATE INDEX ride_location_consents_account_idx ON ride_location_consents(account_id, ride_id);

    CREATE FUNCTION revoke_ride_location_consent() RETURNS trigger LANGUAGE plpgsql AS $$
    BEGIN
      IF TG_TABLE_NAME = 'ride_participants' THEN
        UPDATE ride_location_consents SET revoked_at = GREATEST(clock_timestamp(), granted_at)
          WHERE ride_id = NEW.ride_id AND account_id = NEW.account_id AND revoked_at IS NULL;
      ELSIF TG_TABLE_NAME = 'rides' THEN
        UPDATE ride_location_consents SET revoked_at = GREATEST(clock_timestamp(), granted_at)
          WHERE ride_id = NEW.id AND revoked_at IS NULL;
      ELSIF TG_TABLE_NAME = 'community_memberships' THEN
        UPDATE ride_location_consents c SET revoked_at = GREATEST(clock_timestamp(), c.granted_at)
          FROM rides r WHERE c.ride_id = r.id AND r.community_id = OLD.community_id
            AND c.account_id = OLD.account_id AND c.revoked_at IS NULL;
      ELSIF TG_TABLE_NAME = 'accounts' THEN
        UPDATE ride_location_consents SET revoked_at = GREATEST(clock_timestamp(), granted_at)
          WHERE account_id = NEW.id AND revoked_at IS NULL;
      END IF;
      IF TG_OP = 'DELETE' THEN RETURN OLD; END IF;
      RETURN NEW;
    END $$;
    CREATE TRIGGER ride_consent_on_leave AFTER UPDATE OF left_at ON ride_participants
      FOR EACH ROW WHEN (OLD.left_at IS NULL AND NEW.left_at IS NOT NULL)
      EXECUTE FUNCTION revoke_ride_location_consent();
    CREATE TRIGGER ride_consent_on_end AFTER UPDATE OF state ON rides
      FOR EACH ROW WHEN (OLD.state = 'active' AND NEW.state = 'completed')
      EXECUTE FUNCTION revoke_ride_location_consent();
    CREATE TRIGGER ride_consent_on_member_removal AFTER DELETE ON community_memberships
      FOR EACH ROW EXECUTE FUNCTION revoke_ride_location_consent();
    CREATE TRIGGER ride_consent_on_account_deactivation AFTER UPDATE OF state ON accounts
      FOR EACH ROW WHEN (OLD.state = 'active' AND NEW.state = 'deactivated')
      EXECUTE FUNCTION revoke_ride_location_consent();
  `);
};

exports.down = (pgm) => {
  pgm.sql(`
    LOCK TABLE rides, ride_participants, community_memberships, accounts, ride_location_consents IN ACCESS EXCLUSIVE MODE;
    DO $$ BEGIN
      IF EXISTS (SELECT 1 FROM ride_location_consents) THEN
        RAISE EXCEPTION 'Location consent rollback requires an empty consent table';
      END IF;
    END $$;
    DROP TRIGGER ride_consent_on_leave ON ride_participants;
    DROP TRIGGER ride_consent_on_end ON rides;
    DROP TRIGGER ride_consent_on_member_removal ON community_memberships;
    DROP TRIGGER ride_consent_on_account_deactivation ON accounts;
    DROP FUNCTION revoke_ride_location_consent();
    DROP TABLE ride_location_consents;
  `);
};
