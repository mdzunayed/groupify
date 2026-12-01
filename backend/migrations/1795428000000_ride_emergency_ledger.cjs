exports.up = (pgm) => {
  pgm.sql(`
    CREATE TABLE ride_emergencies (
      id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
      ride_id uuid NOT NULL REFERENCES rides(id) ON DELETE RESTRICT,
      triggered_by uuid NOT NULL,
      request_key uuid NOT NULL,
      triggered_at timestamptz NOT NULL DEFAULT clock_timestamp(),
      resolved_by uuid REFERENCES accounts(id) ON DELETE RESTRICT,
      resolved_at timestamptz,
      UNIQUE (ride_id, triggered_by, request_key),
      FOREIGN KEY (ride_id, triggered_by) REFERENCES ride_participants(ride_id, account_id) ON DELETE RESTRICT,
      CHECK ((resolved_by IS NULL) = (resolved_at IS NULL)),
      CHECK (resolved_at IS NULL OR resolved_at >= triggered_at)
    );
    CREATE INDEX ride_emergencies_ride_history_idx ON ride_emergencies(ride_id, triggered_at DESC, id);
    CREATE INDEX ride_emergencies_open_idx ON ride_emergencies(ride_id, triggered_at DESC)
      WHERE resolved_at IS NULL;
    CREATE INDEX ride_emergencies_triggered_by_idx ON ride_emergencies(triggered_by, ride_id);
    CREATE INDEX ride_emergencies_resolved_by_idx ON ride_emergencies(resolved_by, ride_id)
      WHERE resolved_by IS NOT NULL;
  `);
};

exports.down = (pgm) => {
  pgm.sql(`
    LOCK TABLE ride_emergencies IN ACCESS EXCLUSIVE MODE;
    DO $$ BEGIN
      IF EXISTS (SELECT 1 FROM ride_emergencies) THEN
        RAISE EXCEPTION 'Emergency ledger rollback requires no emergency history';
      END IF;
    END $$;
    DROP TABLE ride_emergencies;
  `);
};
