exports.up = (pgm) => {
  pgm.sql(`
    ALTER TABLE ride_emergency_recipients
      ADD COLUMN foreground_acknowledged_at timestamptz;
  `);
};

exports.down = (pgm) => {
  pgm.sql(`
    LOCK TABLE ride_emergency_recipients IN ACCESS EXCLUSIVE MODE;
    DO $$ BEGIN
      IF EXISTS (SELECT 1 FROM ride_emergency_recipients WHERE foreground_acknowledged_at IS NOT NULL) THEN
        RAISE EXCEPTION 'Emergency foreground acknowledgement rollback requires no acknowledgements';
      END IF;
    END $$;
    ALTER TABLE ride_emergency_recipients DROP COLUMN foreground_acknowledged_at;
  `);
};
