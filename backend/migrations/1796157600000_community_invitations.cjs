// Community invitations (ADR-085, OD-14 approved 2026-12-19): a Leader or Co-leader makes an invite code that lets any
// active rider join that community, public or private, as a Member for 7 days. Only a SHA-256 digest of the code is
// kept, so the table cannot be read back into working codes. A code stops working when it expires, when the community
// is archived, or when the rider who made it is no longer its Leader or a Co-leader; nothing else revokes one.
exports.up = (pgm) => {
  pgm.sql(`
    CREATE TABLE community_invitations (
      code_digest bytea PRIMARY KEY CHECK (octet_length(code_digest) = 32),
      community_id uuid NOT NULL REFERENCES communities(id) ON DELETE RESTRICT,
      created_by uuid NOT NULL REFERENCES accounts(id) ON DELETE RESTRICT,
      created_at timestamptz NOT NULL DEFAULT clock_timestamp(),
      expires_at timestamptz NOT NULL,
      CHECK (expires_at > created_at AND expires_at <= created_at + interval '7 days')
    );
    CREATE INDEX community_invitations_community_idx ON community_invitations(community_id, expires_at);
    CREATE INDEX community_invitations_creator_idx ON community_invitations(created_by);
  `);
};

// Rolling back would throw away codes riders may already have been sent, so it waits until none is still working.
exports.down = (pgm) => {
  pgm.sql(`
    LOCK TABLE community_invitations IN ACCESS EXCLUSIVE MODE;
    DO $$ BEGIN
      IF EXISTS (SELECT 1 FROM community_invitations WHERE expires_at > clock_timestamp()) THEN
        RAISE EXCEPTION 'Community invitation rollback requires every invitation to have expired';
      END IF;
    END $$;
    DROP TABLE community_invitations;
  `);
};
