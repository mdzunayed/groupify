exports.up = (pgm) => {
  pgm.sql(`
    ALTER TABLE rides
      ADD COLUMN title text CHECK (title IS NULL OR char_length(title) BETWEEN 1 AND 80),
      ADD COLUMN vehicle_type text CHECK (vehicle_type IS NULL OR vehicle_type IN ('motorcycle', 'bicycle'));
  `);
};

exports.down = (pgm) => {
  pgm.sql(`
    LOCK TABLE rides IN ACCESS EXCLUSIVE MODE;
    DO $$ BEGIN
      IF EXISTS (SELECT 1 FROM rides WHERE title IS NOT NULL OR vehicle_type IS NOT NULL) THEN
        RAISE EXCEPTION 'Ride metadata rollback requires no titled or typed rides';
      END IF;
    END $$;
    ALTER TABLE rides DROP COLUMN vehicle_type, DROP COLUMN title;
  `);
};
