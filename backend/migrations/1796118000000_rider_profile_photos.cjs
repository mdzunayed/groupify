exports.up = (pgm) => {
  pgm.sql(`
    CREATE TABLE rider_profile_photos (
      account_id uuid PRIMARY KEY REFERENCES rider_profiles(account_id) ON DELETE CASCADE,
      png_bytes bytea NOT NULL CHECK (octet_length(png_bytes) BETWEEN 1 AND 1500000),
      digest text COLLATE "C" NOT NULL CHECK (digest ~ '^[0-9a-f]{64}$'),
      version bigint NOT NULL DEFAULT 1 CHECK (version > 0),
      updated_at timestamptz NOT NULL DEFAULT clock_timestamp()
    );
  `);
};

exports.down = (pgm) => {
  pgm.sql(`
    LOCK TABLE rider_profile_photos IN ACCESS EXCLUSIVE MODE;
    DO $$ BEGIN
      IF EXISTS (SELECT 1 FROM rider_profile_photos) THEN
        RAISE EXCEPTION 'Profile-photo rollback requires an empty photo table';
      END IF;
    END $$;
    DROP TABLE rider_profile_photos;
  `);
};
