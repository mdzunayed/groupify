exports.up = (pgm) => {
  pgm.sql(`
    ALTER TABLE ride_emergencies ADD CONSTRAINT ride_emergencies_id_ride_unique UNIQUE (id, ride_id);
    CREATE TABLE ride_emergency_recipients (
      emergency_id uuid NOT NULL,
      ride_id uuid NOT NULL,
      account_id uuid NOT NULL,
      intended_at timestamptz NOT NULL DEFAULT clock_timestamp(),
      PRIMARY KEY (emergency_id, account_id),
      FOREIGN KEY (emergency_id, ride_id) REFERENCES ride_emergencies(id, ride_id) ON DELETE RESTRICT,
      FOREIGN KEY (ride_id, account_id) REFERENCES ride_participants(ride_id, account_id) ON DELETE RESTRICT
    );
    CREATE INDEX ride_emergency_recipients_account_idx ON ride_emergency_recipients(account_id, emergency_id);
  `);
};

exports.down = (pgm) => {
  pgm.sql(`
    LOCK TABLE ride_emergency_recipients IN ACCESS EXCLUSIVE MODE;
    DO $$ BEGIN
      IF EXISTS (SELECT 1 FROM ride_emergency_recipients) THEN
        RAISE EXCEPTION 'Emergency recipient rollback requires no intended recipients';
      END IF;
    END $$;
    DROP TABLE ride_emergency_recipients;
    ALTER TABLE ride_emergencies DROP CONSTRAINT ride_emergencies_id_ride_unique;
  `);
};
