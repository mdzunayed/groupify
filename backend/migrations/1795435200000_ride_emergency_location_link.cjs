exports.up = (pgm) => {
  pgm.sql(`
    ALTER TABLE ride_emergencies ADD COLUMN location_sample_id uuid;
    ALTER TABLE ride_emergencies ADD CONSTRAINT ride_emergencies_location_sample_fk
      FOREIGN KEY (ride_id, triggered_by, location_sample_id)
      REFERENCES ride_location_samples(ride_id, account_id, sample_id)
      ON DELETE SET NULL (location_sample_id);
    CREATE INDEX ride_emergencies_location_sample_idx
      ON ride_emergencies(ride_id, triggered_by, location_sample_id)
      WHERE location_sample_id IS NOT NULL;
  `);
};

exports.down = (pgm) => {
  pgm.sql(`
    LOCK TABLE ride_emergencies IN ACCESS EXCLUSIVE MODE;
    DO $$ BEGIN
      IF EXISTS (SELECT 1 FROM ride_emergencies WHERE location_sample_id IS NOT NULL) THEN
        RAISE EXCEPTION 'Emergency location rollback requires no linked samples';
      END IF;
    END $$;
    DROP INDEX ride_emergencies_location_sample_idx;
    ALTER TABLE ride_emergencies DROP CONSTRAINT ride_emergencies_location_sample_fk;
    ALTER TABLE ride_emergencies DROP COLUMN location_sample_id;
  `);
};
