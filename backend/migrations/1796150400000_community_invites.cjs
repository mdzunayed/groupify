// Community invite codes (ADR-079): a Leader or Co-leader shares a short code, and a rider who enters it joins the
// community as a Member. A community has at most one live code; a new one revokes the old. Codes use 32 characters
// without 0, O, 1 or I, so they are easy to read aloud and type.
exports.up = (pgm) => {
  pgm.sql(`
    CREATE TABLE community_invites (
      code text PRIMARY KEY CHECK (code ~ '^[23456789ABCDEFGHJKLMNPQRSTUVWXYZ]{8}$'),
      community_id uuid NOT NULL REFERENCES communities(id) ON DELETE RESTRICT,
      created_by uuid NOT NULL REFERENCES accounts(id) ON DELETE RESTRICT,
      created_at timestamptz NOT NULL DEFAULT clock_timestamp(),
      expires_at timestamptz NOT NULL,
      revoked_at timestamptz,
      CONSTRAINT community_invites_expiry_check CHECK (expires_at > created_at),
      CONSTRAINT community_invites_revoked_check CHECK (revoked_at IS NULL OR revoked_at >= created_at)
    );
    CREATE UNIQUE INDEX community_invites_live_idx ON community_invites(community_id) WHERE revoked_at IS NULL;
    CREATE INDEX community_invites_creator_idx ON community_invites(created_by);
  `);
};

// Codes riders may still hold are not discarded as a rollback shortcut.
exports.down = (pgm) => {
  pgm.sql(`
    LOCK TABLE community_invites IN ACCESS EXCLUSIVE MODE;
    DO $$ BEGIN
      IF EXISTS (SELECT 1 FROM community_invites) THEN
        RAISE EXCEPTION 'Community invite rollback requires no invite codes';
      END IF;
    END $$;
    DROP TABLE community_invites;
  `);
};
