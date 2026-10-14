"""Bounded one-time auth challenges and append-only security events."""

from alembic import op

revision = "0009_auth_recovery"
down_revision = "0008_mobile_sync"
branch_labels = None
depends_on = None


def upgrade():
    op.execute(
        "ALTER TABLE users ADD COLUMN email_verified_at TIMESTAMPTZ, ADD COLUMN phone_verified_at TIMESTAMPTZ"
    )
    op.execute(
        "\nCREATE TABLE auth_challenges (\n\tid UUID NOT NULL, \n\tuser_id UUID NOT NULL, \n\tpurpose VARCHAR(16) NOT NULL, \n\tidentifier_hash VARCHAR(64) NOT NULL, \n\tcode_hash VARCHAR(64) NOT NULL, \n\tattempts INTEGER NOT NULL, \n\texpires_at TIMESTAMP WITH TIME ZONE NOT NULL, \n\tused_at TIMESTAMP WITH TIME ZONE, \n\tcreated_at TIMESTAMP WITH TIME ZONE DEFAULT now() NOT NULL, \n\tCONSTRAINT pk_auth_challenges PRIMARY KEY (id), \n\tCONSTRAINT ck_auth_challenges_purpose CHECK (purpose IN ('VERIFY','RESET')), \n\tCONSTRAINT ck_auth_challenges_attempts CHECK (attempts BETWEEN 0 AND 5), \n\tCONSTRAINT fk_auth_challenges_user_id_users FOREIGN KEY(user_id) REFERENCES users (id)\n)\n\n"
    )
    op.execute("CREATE INDEX ix_auth_challenges_user_id ON auth_challenges (user_id)")
    op.execute(
        "\nCREATE TABLE auth_events (\n\tid UUID NOT NULL, \n\tuser_id UUID NOT NULL, \n\taction VARCHAR(48) NOT NULL, \n\trequest_id VARCHAR(36) NOT NULL, \n\tcreated_at TIMESTAMP WITH TIME ZONE DEFAULT now() NOT NULL, \n\tCONSTRAINT pk_auth_events PRIMARY KEY (id), \n\tCONSTRAINT fk_auth_events_user_id_users FOREIGN KEY(user_id) REFERENCES users (id)\n)\n\n"
    )
    op.execute("CREATE INDEX ix_auth_events_user_id ON auth_events (user_id)")
    op.execute(
        "GRANT UPDATE (verified_at,email_verified_at,phone_verified_at) ON users TO ai_buxgalter_app"
    )
    op.execute("GRANT SELECT,INSERT,UPDATE ON auth_challenges TO ai_buxgalter_app")
    op.execute("GRANT SELECT,INSERT ON auth_events TO ai_buxgalter_app")
    op.execute("ALTER TABLE auth_events ENABLE ROW LEVEL SECURITY")
    op.execute("ALTER TABLE auth_events FORCE ROW LEVEL SECURITY")
    op.execute(
        "CREATE POLICY own_auth_events ON auth_events FOR SELECT USING (user_id=NULLIF(current_setting('app.user_id',true),'')::uuid)"
    )
    op.execute(
        "CREATE POLICY append_auth_events ON auth_events FOR INSERT WITH CHECK (user_id=NULLIF(current_setting('app.user_id',true),'')::uuid)"
    )


def downgrade():
    op.execute("ALTER TABLE auth_events NO FORCE ROW LEVEL SECURITY")
    op.execute("""DO $$ BEGIN IF EXISTS (SELECT 1 FROM auth_events) THEN
        RAISE EXCEPTION 'Security history exists; restore a consistent backup';
        END IF; END $$;""")
    op.drop_table("auth_events")
    op.drop_table("auth_challenges")
    op.execute(
        "REVOKE UPDATE (verified_at,email_verified_at,phone_verified_at) ON users FROM ai_buxgalter_app"
    )
    op.execute("ALTER TABLE users DROP COLUMN email_verified_at, DROP COLUMN phone_verified_at")
