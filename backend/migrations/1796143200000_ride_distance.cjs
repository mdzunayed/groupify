// Ride distance (ADR-077): how far each rider went on a finished ride, measured once when it ends from the location points
// they shared. Null when the rider shared none. The points themselves are still deleted after 30 days.
exports.up = (pgm) => {
  pgm.sql(`
    ALTER TABLE ride_participants
      ADD COLUMN distance_m integer,
      ADD CONSTRAINT ride_participants_distance_check CHECK (distance_m IS NULL OR distance_m BETWEEN 0 AND 100000000);
  `);
};

// Recorded distances cannot be measured again once their points are purged, so they are not discarded as a rollback shortcut.
exports.down = (pgm) => {
  pgm.sql(`
    LOCK TABLE ride_participants IN ACCESS EXCLUSIVE MODE;
    DO $$ BEGIN
      IF EXISTS (SELECT 1 FROM ride_participants WHERE distance_m IS NOT NULL) THEN
        RAISE EXCEPTION 'Ride distance rollback requires no recorded distances';
      END IF;
    END $$;
    ALTER TABLE ride_participants DROP CONSTRAINT ride_participants_distance_check, DROP COLUMN distance_m;
  `);
};
