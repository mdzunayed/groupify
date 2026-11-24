exports.up = (pgm) => {
  pgm.sql(`
    ALTER TABLE ride_speaker_slots ADD COLUMN speaker_role text;
    UPDATE ride_speaker_slots s SET speaker_role = m.role
      FROM rides r JOIN community_memberships m ON m.community_id = r.community_id
      WHERE s.ride_id = r.id AND s.speaker_account_id = m.account_id AND s.speaker_account_id IS NOT NULL;
    UPDATE ride_speaker_slots SET speaker_account_id = NULL, session_id = NULL, claimed_at = NULL,
      fence = fence + 1, changed_at = clock_timestamp()
      WHERE speaker_account_id IS NOT NULL AND speaker_role IS NULL;
    ALTER TABLE ride_speaker_slots ADD CONSTRAINT ride_speaker_role_consistent CHECK (
      (speaker_account_id IS NULL AND speaker_role IS NULL) OR
      (speaker_account_id IS NOT NULL AND speaker_role IN ('Leader', 'Co-leader', 'Member'))
    );

    CREATE FUNCTION normalize_released_speaker_role() RETURNS trigger LANGUAGE plpgsql AS $$
    BEGIN
      IF NEW.speaker_account_id IS NULL THEN NEW.speaker_role = NULL; END IF;
      RETURN NEW;
    END $$;
    CREATE TRIGGER ride_speaker_normalize_role BEFORE UPDATE ON ride_speaker_slots
      FOR EACH ROW EXECUTE FUNCTION normalize_released_speaker_role();

    CREATE FUNCTION refresh_active_speaker_role() RETURNS trigger LANGUAGE plpgsql AS $$
    BEGIN
      UPDATE ride_speaker_slots s SET speaker_role = NEW.role, changed_at = clock_timestamp()
        FROM rides r WHERE s.ride_id = r.id AND r.community_id = NEW.community_id
          AND s.speaker_account_id = NEW.account_id;
      RETURN NEW;
    END $$;
    CREATE TRIGGER ride_speaker_on_role_change AFTER UPDATE OF role ON community_memberships
      FOR EACH ROW WHEN (OLD.role IS DISTINCT FROM NEW.role)
      EXECUTE FUNCTION refresh_active_speaker_role();
  `);
};

exports.down = (pgm) => {
  pgm.sql(`
    LOCK TABLE ride_speaker_slots, community_memberships IN ACCESS EXCLUSIVE MODE;
    DO $$ BEGIN
      IF EXISTS (SELECT 1 FROM ride_speaker_slots WHERE speaker_account_id IS NOT NULL) THEN
        RAISE EXCEPTION 'Speaker priority rollback requires no active claim';
      END IF;
    END $$;
    DROP TRIGGER ride_speaker_on_role_change ON community_memberships;
    DROP FUNCTION refresh_active_speaker_role();
    DROP TRIGGER ride_speaker_normalize_role ON ride_speaker_slots;
    DROP FUNCTION normalize_released_speaker_role();
    ALTER TABLE ride_speaker_slots DROP CONSTRAINT ride_speaker_role_consistent;
    ALTER TABLE ride_speaker_slots DROP COLUMN speaker_role;
  `);
};
