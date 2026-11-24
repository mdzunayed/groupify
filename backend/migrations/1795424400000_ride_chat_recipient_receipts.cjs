exports.up = (pgm) => {
  pgm.sql(`
    CREATE TABLE ride_chat_recipients (
      ride_id uuid NOT NULL,
      sequence bigint NOT NULL,
      account_id uuid NOT NULL,
      delivered_at timestamptz,
      read_at timestamptz,
      PRIMARY KEY (ride_id, sequence, account_id),
      FOREIGN KEY (ride_id, sequence) REFERENCES ride_chat_messages(ride_id, sequence) ON DELETE RESTRICT,
      FOREIGN KEY (ride_id, account_id) REFERENCES ride_participants(ride_id, account_id) ON DELETE RESTRICT,
      CHECK (read_at IS NULL OR delivered_at IS NOT NULL)
    );
    CREATE INDEX ride_chat_recipients_account_idx ON ride_chat_recipients(account_id, ride_id);
  `);
};

exports.down = (pgm) => {
  pgm.sql(`
    LOCK TABLE ride_chat_recipients IN ACCESS EXCLUSIVE MODE;
    DO $$ BEGIN
      IF EXISTS (SELECT 1 FROM ride_chat_recipients) THEN
        RAISE EXCEPTION 'Chat receipt rollback requires no intended recipients';
      END IF;
    END $$;
    DROP TABLE ride_chat_recipients;
  `);
};
