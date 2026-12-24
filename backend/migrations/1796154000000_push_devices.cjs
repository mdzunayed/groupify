// Push devices (ADR-083): the Firebase Cloud Messaging token of each phone where a rider is signed in, so the backend can
// tell them about an SOS, a ride starting or a new chat message while Groupify is closed. A token belongs to one account
// at a time; signing in on the same phone as someone else moves it. Rows go when the rider signs out, the account is
// deactivated or erased, or Firebase says the token is no longer valid.
exports.up = (pgm) => {
  pgm.sql(`
    CREATE TABLE push_devices (
      token text PRIMARY KEY CHECK (char_length(token) BETWEEN 1 AND 4096 AND token ~ '^[A-Za-z0-9:_.-]+$'),
      account_id uuid NOT NULL REFERENCES accounts(id) ON DELETE CASCADE,
      platform text NOT NULL CHECK (platform IN ('android', 'ios')),
      created_at timestamptz NOT NULL DEFAULT clock_timestamp(),
      last_seen_at timestamptz NOT NULL DEFAULT clock_timestamp(),
      CONSTRAINT push_devices_seen_check CHECK (last_seen_at >= created_at)
    );
    CREATE INDEX push_devices_account_idx ON push_devices(account_id);
  `);
};

// Tokens are only a way to reach a phone and the app registers them again, but a rollback still refuses to discard rows
// silently, like every other table.
exports.down = (pgm) => {
  pgm.sql(`
    LOCK TABLE push_devices IN ACCESS EXCLUSIVE MODE;
    DO $$ BEGIN
      IF EXISTS (SELECT 1 FROM push_devices) THEN
        RAISE EXCEPTION 'Push device rollback requires no registered devices';
      END IF;
    END $$;
    DROP TABLE push_devices;
  `);
};
