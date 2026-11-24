exports.up = (pgm) => {
  pgm.sql(`
    CREATE TABLE ride_chat_counters (
      ride_id uuid PRIMARY KEY REFERENCES rides(id) ON DELETE RESTRICT,
      sequence bigint NOT NULL CHECK (sequence >= 1)
    );
    CREATE TABLE ride_chat_messages (
      ride_id uuid NOT NULL REFERENCES rides(id) ON DELETE RESTRICT,
      sequence bigint NOT NULL CHECK (sequence >= 1),
      id uuid NOT NULL DEFAULT gen_random_uuid() UNIQUE,
      sender_account_id uuid NOT NULL,
      request_key uuid NOT NULL,
      body text NOT NULL CHECK (char_length(body) BETWEEN 1 AND 2000 AND btrim(body) <> ''),
      created_at timestamptz NOT NULL DEFAULT clock_timestamp(),
      PRIMARY KEY (ride_id, sequence),
      UNIQUE (ride_id, sender_account_id, request_key),
      FOREIGN KEY (ride_id, sender_account_id) REFERENCES ride_participants(ride_id, account_id) ON DELETE RESTRICT
    );
    CREATE INDEX ride_chat_messages_sender_idx ON ride_chat_messages(sender_account_id, ride_id);
  `);
};

exports.down = (pgm) => {
  pgm.sql(`
    LOCK TABLE ride_chat_messages, ride_chat_counters IN ACCESS EXCLUSIVE MODE;
    DO $$ BEGIN
      IF EXISTS (SELECT 1 FROM ride_chat_messages) OR EXISTS (SELECT 1 FROM ride_chat_counters) THEN
        RAISE EXCEPTION 'Chat rollback requires empty messages and counters';
      END IF;
    END $$;
    DROP TABLE ride_chat_messages;
    DROP TABLE ride_chat_counters;
  `);
};
