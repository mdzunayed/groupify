exports.up = (pgm) => {
  pgm.sql(`
    ALTER TABLE rides ADD COLUMN retention_checked_at timestamptz;
    CREATE INDEX rides_retention_scan_idx ON rides(retention_checked_at, ended_at, id)
      WHERE state = 'completed';
  `);
};

exports.down = (pgm) => {
  pgm.sql(`
    LOCK TABLE rides IN ACCESS EXCLUSIVE MODE;
    DO $$ BEGIN
      IF EXISTS (SELECT 1 FROM rides WHERE retention_checked_at IS NOT NULL) THEN
        RAISE EXCEPTION 'Ride retention rollback requires no recorded scans';
      END IF;
    END $$;
    DROP INDEX rides_retention_scan_idx;
    ALTER TABLE rides DROP COLUMN retention_checked_at;
  `);
};
