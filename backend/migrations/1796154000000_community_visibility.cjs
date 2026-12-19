// Community visibility (ADR-083): a community is private, as every community has been, or public. A public community
// is listed on Discover and any active rider may join it as a Member. Existing communities stay private, so none
// becomes discoverable until its Leader chooses to. The partial index serves the Discover list.
exports.up = (pgm) => {
  pgm.sql(`
    ALTER TABLE communities
      ADD COLUMN visibility text NOT NULL DEFAULT 'private',
      ADD CONSTRAINT communities_visibility_check CHECK (visibility IN ('private', 'public'));
    CREATE INDEX communities_public_idx ON communities(id DESC) WHERE visibility = 'public' AND archived_at IS NULL;
  `);
};

// Rolling back would quietly make public communities private and hide how their members joined, so it waits until
// every community is private again.
exports.down = (pgm) => {
  pgm.sql(`
    LOCK TABLE communities IN ACCESS EXCLUSIVE MODE;
    DO $$ BEGIN
      IF EXISTS (SELECT 1 FROM communities WHERE visibility <> 'private') THEN
        RAISE EXCEPTION 'Community visibility rollback requires every community to be private';
      END IF;
    END $$;
    DROP INDEX communities_public_idx;
    ALTER TABLE communities DROP CONSTRAINT communities_visibility_check, DROP COLUMN visibility;
  `);
};
