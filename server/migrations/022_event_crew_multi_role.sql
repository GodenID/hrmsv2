-- Satu partisipan event bisa memegang beberapa bagian (mis. SLA + Crew).
CREATE TABLE IF NOT EXISTS event_crew_role_links (
  event_id UUID NOT NULL,
  username TEXT NOT NULL,
  code TEXT NOT NULL,
  PRIMARY KEY (event_id, username, code),
  FOREIGN KEY (event_id, username)
    REFERENCES event_crew(event_id, username) ON DELETE CASCADE
);

INSERT INTO event_crew_role_links(event_id, username, code)
  SELECT event_id, username, role FROM event_crew
  ON CONFLICT (event_id, username, code) DO NOTHING;
