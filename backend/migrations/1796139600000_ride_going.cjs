// "Going" on planned rides (ADR-076): a member says they plan to come to a ride that has not started. It grants nothing
// and is not joining; the rows of a ride are removed when it starts, and with the ride itself.
exports.up = (pgm) => {
  pgm.sql(`
    CREATE TABLE ride_going (
      ride_id uuid NOT NULL REFERENCES rides(id) ON DELETE CASCADE,
      account_id uuid NOT NULL REFERENCES accounts(id) ON DELETE RESTRICT,
      created_at timestamptz NOT NULL DEFAULT clock_timestamp(),
      PRIMARY KEY (ride_id, account_id)
    );
    CREATE INDEX ride_going_account_idx ON ride_going(account_id);
  `);
};

// Riders' answers are not discarded as a rollback shortcut.
exports.down = (pgm) => {
  pgm.sql(`
    LOCK TABLE ride_going IN ACCESS EXCLUSIVE MODE;
    DO $$ BEGIN
      IF EXISTS (SELECT 1 FROM ride_going) THEN
        RAISE EXCEPTION 'Ride going rollback requires no riders marked as going';
      END IF;
    END $$;
    DROP TABLE ride_going;
  `);
};
