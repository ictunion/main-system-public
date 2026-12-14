-- Log of every reminder sent to a member, e.g. a missing dues email.
-- Orca writes a row only after the reminder went out.
CREATE TABLE member_reminders
     ( id UUID PRIMARY KEY DEFAULT UUID_GENERATE_V4()
     , member_id UUID NOT NULL REFERENCES members(id)
     , kind TEXT NOT NULL CHECK (kind IN ('missing_dues'))
     , channel TEXT NOT NULL CHECK (channel IN ('email'))
     , recipient TEXT
     , reminded_by_sub UUID
     , reminded_by_name TEXT NOT NULL
     , reminded_at TIMESTAMPTZ NOT NULL DEFAULT NOW()
     );

CREATE INDEX member_reminders_member_id_reminded_at ON member_reminders (member_id, reminded_at DESC);

COMMENT ON TABLE member_reminders IS 'When and how a member was reminded, one row per reminder. Written by Orca after the reminder went out. GDPR erasure must clear these rows too.';
COMMENT ON COLUMN member_reminders.kind IS 'What the reminder was about. missing_dues: missing membership dues.';
COMMENT ON COLUMN member_reminders.channel IS 'How the member was reminded. email: an email sent by Orca.';
COMMENT ON COLUMN member_reminders.recipient IS 'Where the reminder went, e.g. the email address at the time of sending. Null when there is no address to keep, e.g. a call.';
COMMENT ON COLUMN member_reminders.reminded_by_sub IS 'Keycloak sub of the admin who sent it.';
COMMENT ON COLUMN member_reminders.reminded_by_name IS 'Display name of that admin, copied from the access token at send time.';

GRANT SELECT, INSERT ON TABLE member_reminders TO orca;
