exports.up = (pgm) => {
  pgm.sql(`
    CREATE TABLE ride_participants (
      ride_id uuid NOT NULL REFERENCES rides(id) ON DELETE RESTRICT,
      account_id uuid NOT NULL REFERENCES accounts(id) ON DELETE RESTRICT,
      first_joined_at timestamptz NOT NULL,
      joined_at timestamptz NOT NULL,
      left_at timestamptz,
      PRIMARY KEY (ride_id, account_id),
      CHECK (joined_at >= first_joined_at AND (left_at IS NULL OR left_at >= joined_at))
    );
    CREATE INDEX ride_participants_account_idx ON ride_participants(account_id, ride_id);
    CREATE TABLE ride_creation_requests (
      community_id uuid NOT NULL REFERENCES communities(id) ON DELETE RESTRICT,
      account_id uuid NOT NULL REFERENCES accounts(id) ON DELETE RESTRICT,
      request_key uuid NOT NULL,
      intent jsonb NOT NULL,
      ride_id uuid NOT NULL REFERENCES rides(id) ON DELETE RESTRICT,
      PRIMARY KEY (community_id, account_id, request_key),
      UNIQUE (ride_id)
    );
    CREATE INDEX ride_creation_requests_account_idx ON ride_creation_requests(account_id);
    CREATE TABLE community_creation_requests (
      account_id uuid NOT NULL REFERENCES accounts(id) ON DELETE RESTRICT,
      request_key uuid NOT NULL,
      name text NOT NULL,
      community_id uuid NOT NULL UNIQUE REFERENCES communities(id) ON DELETE RESTRICT,
      PRIMARY KEY (account_id, request_key)
    );
  `);
};

exports.down = (pgm) => {
  pgm.sql(`
    LOCK TABLE ride_participants, ride_creation_requests, community_creation_requests IN ACCESS EXCLUSIVE MODE;
    DO $$ BEGIN
      IF EXISTS (SELECT 1 FROM ride_participants) OR EXISTS (SELECT 1 FROM ride_creation_requests) OR EXISTS (SELECT 1 FROM community_creation_requests) THEN
        RAISE EXCEPTION 'Workflow rollback requires empty participation and creation request tables';
      END IF;
    END $$;
    DROP TABLE ride_creation_requests;
    DROP TABLE ride_participants;
    DROP TABLE community_creation_requests;
  `);
};
