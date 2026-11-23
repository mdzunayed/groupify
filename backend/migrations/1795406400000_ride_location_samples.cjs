exports.up = (pgm) => {
  pgm.sql(`
    CREATE TABLE ride_location_samples (
      ride_id uuid NOT NULL,
      account_id uuid NOT NULL,
      sample_id uuid NOT NULL,
      captured_at timestamptz NOT NULL,
      received_at timestamptz NOT NULL DEFAULT clock_timestamp(),
      latitude numeric(9,6) NOT NULL CHECK (latitude BETWEEN -90 AND 90),
      longitude numeric(9,6) NOT NULL CHECK (longitude BETWEEN -180 AND 180),
      accuracy_m numeric(8,2) NOT NULL CHECK (accuracy_m BETWEEN 0 AND 10000),
      PRIMARY KEY (ride_id, account_id, sample_id),
      FOREIGN KEY (ride_id, account_id) REFERENCES ride_location_consents(ride_id, account_id) ON DELETE CASCADE
    );
    CREATE INDEX ride_location_samples_retention_idx ON ride_location_samples(captured_at);
    CREATE INDEX ride_location_samples_received_idx ON ride_location_samples(received_at);
    CREATE INDEX ride_location_samples_latest_idx ON ride_location_samples(ride_id, account_id, captured_at DESC);
  `);
};

exports.down = (pgm) => {
  pgm.sql(`
    LOCK TABLE ride_location_samples IN ACCESS EXCLUSIVE MODE;
    DO $$ BEGIN
      IF EXISTS (SELECT 1 FROM ride_location_samples) THEN
        RAISE EXCEPTION 'Location sample rollback requires an empty sample table';
      END IF;
    END $$;
    DROP TABLE ride_location_samples;
  `);
};
