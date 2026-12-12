CREATE TABLE member_email_changes
    ( member_id UUID PRIMARY KEY REFERENCES members(id) ON DELETE CASCADE
    , new_email TEXT NOT NULL
    , code TEXT NOT NULL UNIQUE
    , created_at TIMESTAMPTZ NOT NULL DEFAULT NOW()
    );

COMMENT ON TABLE member_email_changes IS 'Email change a member asked for in the members panel, waiting for confirmation from the new address. One per member: a new request replaces it. Deleted when confirmed or found expired. GDPR erasure is covered by the cascade.';
COMMENT ON COLUMN member_email_changes.code IS 'Secret from the confirmation link sent to new_email.';
COMMENT ON COLUMN member_email_changes.created_at IS 'Orca accepts the code for 24 hours after this.';

GRANT SELECT, INSERT, UPDATE, DELETE ON TABLE member_email_changes TO orca;
