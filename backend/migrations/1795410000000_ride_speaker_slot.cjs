exports.up = (pgm) => {
  pgm.sql(`
    CREATE TABLE ride_speaker_slots (
      ride_id uuid PRIMARY KEY REFERENCES rides(id) ON DELETE RESTRICT,
      speaker_account_id uuid,
      session_id uuid,
      fence bigint NOT NULL DEFAULT 0 CHECK (fence >= 0),
      claimed_at timestamptz,
      changed_at timestamptz NOT NULL DEFAULT clock_timestamp(),
      FOREIGN KEY (ride_id, speaker_account_id) REFERENCES ride_participants(ride_id, account_id) ON DELETE RESTRICT,
      CHECK ((speaker_account_id IS NULL AND session_id IS NULL AND claimed_at IS NULL) OR
             (speaker_account_id IS NOT NULL AND session_id IS NOT NULL AND claimed_at IS NOT NULL))
    );
    CREATE INDEX ride_speaker_slots_account_idx ON ride_speaker_slots(speaker_account_id) WHERE speaker_account_id IS NOT NULL;

    CREATE FUNCTION release_ride_speaker_slot() RETURNS trigger LANGUAGE plpgsql AS $$
    BEGIN
      IF TG_TABLE_NAME = 'ride_participants' THEN
        UPDATE ride_speaker_slots SET speaker_account_id = NULL, session_id = NULL, claimed_at = NULL,
          fence = fence + 1, changed_at = clock_timestamp()
          WHERE ride_id = NEW.ride_id AND speaker_account_id = NEW.account_id;
      ELSIF TG_TABLE_NAME = 'rides' THEN
        UPDATE ride_speaker_slots SET speaker_account_id = NULL, session_id = NULL, claimed_at = NULL,
          fence = fence + 1, changed_at = clock_timestamp()
          WHERE ride_id = NEW.id AND speaker_account_id IS NOT NULL;
      ELSIF TG_TABLE_NAME = 'community_memberships' THEN
        UPDATE ride_speaker_slots s SET speaker_account_id = NULL, session_id = NULL, claimed_at = NULL,
          fence = s.fence + 1, changed_at = clock_timestamp()
          FROM rides r WHERE s.ride_id = r.id AND r.community_id = OLD.community_id AND s.speaker_account_id = OLD.account_id;
      ELSIF TG_TABLE_NAME = 'accounts' THEN
        UPDATE ride_speaker_slots SET speaker_account_id = NULL, session_id = NULL, claimed_at = NULL,
          fence = fence + 1, changed_at = clock_timestamp()
          WHERE speaker_account_id = NEW.id;
      END IF;
      IF TG_OP = 'DELETE' THEN RETURN OLD; END IF;
      RETURN NEW;
    END $$;
    CREATE TRIGGER ride_speaker_on_leave AFTER UPDATE OF left_at ON ride_participants
      FOR EACH ROW WHEN (OLD.left_at IS NULL AND NEW.left_at IS NOT NULL)
      EXECUTE FUNCTION release_ride_speaker_slot();
    CREATE TRIGGER ride_speaker_on_end AFTER UPDATE OF state ON rides
      FOR EACH ROW WHEN (OLD.state = 'active' AND NEW.state = 'completed')
      EXECUTE FUNCTION release_ride_speaker_slot();
    CREATE TRIGGER ride_speaker_on_member_removal AFTER DELETE ON community_memberships
      FOR EACH ROW EXECUTE FUNCTION release_ride_speaker_slot();
    CREATE TRIGGER ride_speaker_on_account_deactivation AFTER UPDATE OF state ON accounts
      FOR EACH ROW WHEN (OLD.state = 'active' AND NEW.state = 'deactivated')
      EXECUTE FUNCTION release_ride_speaker_slot();
  `);
};

exports.down = (pgm) => {
  pgm.sql(`
    LOCK TABLE rides, ride_participants, community_memberships, accounts, ride_speaker_slots IN ACCESS EXCLUSIVE MODE;
    DO $$ BEGIN
      IF EXISTS (SELECT 1 FROM ride_speaker_slots) THEN
        RAISE EXCEPTION 'Speaker-slot rollback requires an empty slot table';
      END IF;
    END $$;
    DROP TRIGGER ride_speaker_on_leave ON ride_participants;
    DROP TRIGGER ride_speaker_on_end ON rides;
    DROP TRIGGER ride_speaker_on_member_removal ON community_memberships;
    DROP TRIGGER ride_speaker_on_account_deactivation ON accounts;
    DROP FUNCTION release_ride_speaker_slot();
    DROP TABLE ride_speaker_slots;
  `);
};
