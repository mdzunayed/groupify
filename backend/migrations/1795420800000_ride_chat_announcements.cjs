exports.up = (pgm) => {
  pgm.sql(`
    ALTER TABLE ride_chat_messages ADD COLUMN kind text NOT NULL DEFAULT 'text'
      CHECK (kind IN ('text', 'announcement'));
  `);
};

exports.down = (pgm) => {
  pgm.sql(`
    LOCK TABLE ride_chat_messages IN ACCESS EXCLUSIVE MODE;
    DO $$ BEGIN
      IF EXISTS (SELECT 1 FROM ride_chat_messages WHERE kind = 'announcement') THEN
        RAISE EXCEPTION 'Announcement rollback requires no announcement messages';
      END IF;
    END $$;
    ALTER TABLE ride_chat_messages DROP COLUMN kind;
  `);
};
