// Community description (ADR-075): an optional short text a Leader or Co-leader writes, shown to members under the
// community's name. The API normalizes it; this check keeps the stored size in step.
exports.up = (pgm) => {
  pgm.sql(`
    ALTER TABLE communities
      ADD COLUMN description text,
      ADD CONSTRAINT communities_description_check CHECK (description IS NULL OR char_length(description) BETWEEN 1 AND 300);
  `);
};

exports.down = (pgm) => {
  pgm.sql(`
    LOCK TABLE communities IN ACCESS EXCLUSIVE MODE;
    DO $$ BEGIN
      IF EXISTS (SELECT 1 FROM communities WHERE description IS NOT NULL) THEN
        RAISE EXCEPTION 'Community description rollback requires communities without descriptions';
      END IF;
    END $$;
    ALTER TABLE communities DROP CONSTRAINT communities_description_check, DROP COLUMN description;
  `);
};
