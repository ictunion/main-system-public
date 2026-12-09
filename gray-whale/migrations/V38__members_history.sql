-- Previous versions of a member's personal data. The trigger below writes a row
-- on every change, so no code path (API, self-service, manual SQL) can overwrite
-- personal data without keeping the old values.
CREATE TABLE members_history
     ( id UUID PRIMARY KEY DEFAULT UUID_GENERATE_V4()
     , member_id UUID NOT NULL REFERENCES members(id)
     , first_name TEXT
     , last_name TEXT
     , date_of_birth DATE
     , email TEXT
     , phone_number TEXT
     , address TEXT
     , city TEXT
     , postal_code TEXT
     , language TEXT
     , changed_at TIMESTAMPTZ NOT NULL DEFAULT NOW()
     , changed_by UUID
     , change_source TEXT CHECK (change_source IN ('admin', 'self'))
     );

CREATE INDEX members_history_member_id_changed_at ON members_history (member_id, changed_at);
CREATE INDEX members_history_lower_email ON members_history (lower(email));

-- Case-insensitive lookup for the "email of a current member must not repeat" check.
-- member_email stays: pairing by email matches on the plain column.
CREATE INDEX member_lower_email ON members (lower(email));

-- SECURITY DEFINER: orca may only read members_history, the insert runs as the owner.
-- Orca sets orca.changed_by / orca.change_source with set_config(..., true) in the
-- updating transaction. NULLIF because a pooled connection that set them in an earlier
-- transaction reads '' instead of NULL.
CREATE FUNCTION members_record_history()
RETURNS TRIGGER
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public, pg_temp
AS $$
BEGIN
    INSERT INTO members_history
        ( member_id, first_name, last_name, date_of_birth, email, phone_number
        , address, city, postal_code, language, changed_by, change_source )
    VALUES
        ( OLD.id, OLD.first_name, OLD.last_name, OLD.date_of_birth, OLD.email, OLD.phone_number
        , OLD.address, OLD.city, OLD.postal_code, OLD.language
        , NULLIF(current_setting('orca.changed_by', true), '')::UUID
        , NULLIF(current_setting('orca.change_source', true), '') );
    RETURN NULL;
END;
$$;

REVOKE ALL ON FUNCTION members_record_history() FROM PUBLIC;

CREATE TRIGGER members_record_history
    AFTER UPDATE ON members
    FOR EACH ROW
    WHEN ( OLD.first_name IS DISTINCT FROM NEW.first_name
        OR OLD.last_name IS DISTINCT FROM NEW.last_name
        OR OLD.date_of_birth IS DISTINCT FROM NEW.date_of_birth
        OR OLD.email IS DISTINCT FROM NEW.email
        OR OLD.phone_number IS DISTINCT FROM NEW.phone_number
        OR OLD.address IS DISTINCT FROM NEW.address
        OR OLD.city IS DISTINCT FROM NEW.city
        OR OLD.postal_code IS DISTINCT FROM NEW.postal_code
        OR OLD.language IS DISTINCT FROM NEW.language )
    EXECUTE FUNCTION members_record_history();

COMMENT ON TABLE members_history IS 'Previous versions of members personal data, one row per change, written by the members_record_history trigger. Each row holds the values valid until changed_at; the members row is the current version. GDPR erasure must clear these rows too.';
COMMENT ON COLUMN members_history.changed_at IS 'When the values in this row stopped being current.';
COMMENT ON COLUMN members_history.changed_by IS 'Keycloak sub of whoever made the change; null for changes made outside Orca (manual SQL).';
COMMENT ON COLUMN members_history.change_source IS 'admin: changed by an admin in Melon Head; self: changed by the member in the members panel; null: outside Orca.';

GRANT SELECT ON TABLE members_history TO orca;
