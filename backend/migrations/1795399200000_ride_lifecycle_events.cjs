exports.up = (pgm) => {
  pgm.sql(`
    CREATE TABLE ride_event_cursors (
      community_id uuid PRIMARY KEY REFERENCES communities(id) ON DELETE CASCADE,
      last_sequence bigint NOT NULL CHECK (last_sequence > 0)
    );
    CREATE TABLE ride_lifecycle_events (
      community_id uuid NOT NULL REFERENCES communities(id) ON DELETE CASCADE,
      sequence bigint NOT NULL CHECK (sequence > 0),
      ride_id uuid NOT NULL REFERENCES rides(id) ON DELETE CASCADE,
      kind text NOT NULL CHECK (kind IN ('created', 'started', 'ended')),
      occurred_at timestamptz NOT NULL,
      PRIMARY KEY (community_id, sequence),
      UNIQUE (ride_id, kind)
    );
    CREATE INDEX ride_lifecycle_events_ride_idx ON ride_lifecycle_events(ride_id);
    CREATE FUNCTION record_ride_lifecycle_event() RETURNS trigger LANGUAGE plpgsql AS $$
    DECLARE event_kind text; event_at timestamptz; next_sequence bigint;
    BEGIN
      IF TG_OP = 'INSERT' THEN
        event_kind := 'created'; event_at := NEW.created_at;
      ELSIF OLD.state = 'draft' AND NEW.state = 'active' THEN
        event_kind := 'started'; event_at := NEW.started_at;
      ELSIF OLD.state = 'active' AND NEW.state = 'completed' THEN
        event_kind := 'ended'; event_at := NEW.ended_at;
      ELSE
        RETURN NEW;
      END IF;
      INSERT INTO ride_event_cursors (community_id, last_sequence) VALUES (NEW.community_id, 1)
        ON CONFLICT (community_id) DO UPDATE SET last_sequence = ride_event_cursors.last_sequence + 1
        RETURNING last_sequence INTO next_sequence;
      INSERT INTO ride_lifecycle_events (community_id, sequence, ride_id, kind, occurred_at)
        VALUES (NEW.community_id, next_sequence, NEW.id, event_kind, event_at);
      RETURN NEW;
    END $$;
    CREATE TRIGGER rides_lifecycle_event AFTER INSERT OR UPDATE OF state ON rides
      FOR EACH ROW EXECUTE FUNCTION record_ride_lifecycle_event();
  `);
};

exports.down = (pgm) => {
  pgm.sql(`
    LOCK TABLE rides, ride_lifecycle_events, ride_event_cursors IN ACCESS EXCLUSIVE MODE;
    DO $$ BEGIN
      IF EXISTS (SELECT 1 FROM ride_lifecycle_events) OR EXISTS (SELECT 1 FROM ride_event_cursors) THEN
        RAISE EXCEPTION 'Lifecycle event rollback requires empty events and cursors';
      END IF;
    END $$;
    DROP TRIGGER rides_lifecycle_event ON rides;
    DROP FUNCTION record_ride_lifecycle_event();
    DROP TABLE ride_lifecycle_events;
    DROP TABLE ride_event_cursors;
  `);
};
