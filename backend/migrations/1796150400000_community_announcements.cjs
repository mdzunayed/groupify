// Community announcements (ADR-081): a Leader or Co-leader posts a short notice, a title and a body, that every member
// of the community reads. The API normalizes the text; these checks keep the stored sizes in step. The request key
// makes a retried post return the first one instead of posting it twice.
exports.up = (pgm) => {
  pgm.sql(`
    CREATE TABLE community_announcements (
      id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
      community_id uuid NOT NULL REFERENCES communities(id) ON DELETE RESTRICT,
      author_account_id uuid NOT NULL REFERENCES accounts(id) ON DELETE RESTRICT,
      request_key uuid NOT NULL,
      title text NOT NULL CHECK (char_length(title) BETWEEN 1 AND 80),
      body text NOT NULL CHECK (char_length(body) BETWEEN 1 AND 1000),
      created_at timestamptz NOT NULL DEFAULT clock_timestamp(),
      CONSTRAINT community_announcements_request_key UNIQUE (community_id, author_account_id, request_key)
    );
    CREATE INDEX community_announcements_community_idx ON community_announcements(community_id, created_at DESC, id DESC);
    CREATE INDEX community_announcements_author_idx ON community_announcements(author_account_id);
  `);
};

// Communities' announcements are not discarded as a rollback shortcut.
exports.down = (pgm) => {
  pgm.sql(`
    LOCK TABLE community_announcements IN ACCESS EXCLUSIVE MODE;
    DO $$ BEGIN
      IF EXISTS (SELECT 1 FROM community_announcements) THEN
        RAISE EXCEPTION 'Community announcement rollback requires no announcements';
      END IF;
    END $$;
    DROP TABLE community_announcements;
  `);
};
