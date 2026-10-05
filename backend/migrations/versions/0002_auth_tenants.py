"""Users, sessions, companies, memberships, branches and audit; explicit schema snapshot."""

from alembic import op

revision = "0002_auth_tenants"
down_revision = "0001_foundation"
branch_labels = None
depends_on = None


def upgrade() -> None:
    op.execute("""
CREATE TABLE users (
	id UUID NOT NULL, 
	email VARCHAR(254), 
	phone VARCHAR(13), 
	name VARCHAR(120) NOT NULL, 
	password_hash VARCHAR(512) NOT NULL, 
	is_active BOOLEAN DEFAULT 'true' NOT NULL, 
	verified_at TIMESTAMP WITH TIME ZONE, 
	created_at TIMESTAMP WITH TIME ZONE DEFAULT now() NOT NULL, 
	CONSTRAINT pk_users PRIMARY KEY (id), 
	CONSTRAINT ck_users_identity CHECK (email IS NOT NULL OR phone IS NOT NULL), 
	CONSTRAINT uq_users_email UNIQUE (email), 
	CONSTRAINT uq_users_phone UNIQUE (phone)
)

""")
    op.execute("""
CREATE TABLE auth_sessions (
	id UUID NOT NULL, 
	user_id UUID NOT NULL, 
	created_at TIMESTAMP WITH TIME ZONE DEFAULT now() NOT NULL, 
	expires_at TIMESTAMP WITH TIME ZONE NOT NULL, 
	revoked_at TIMESTAMP WITH TIME ZONE, 
	user_agent VARCHAR(256) NOT NULL, 
	CONSTRAINT pk_auth_sessions PRIMARY KEY (id), 
	CONSTRAINT fk_auth_sessions_user_id_users FOREIGN KEY(user_id) REFERENCES users (id)
)

""")
    op.execute("""CREATE INDEX ix_auth_sessions_user_id ON auth_sessions (user_id)""")
    op.execute("""
CREATE TABLE companies (
	id UUID NOT NULL, 
	name VARCHAR(160) NOT NULL, 
	legal_name VARCHAR(254), 
	tin VARCHAR(14), 
	address VARCHAR(500), 
	phone VARCHAR(13), 
	email VARCHAR(254), 
	currency VARCHAR(3) DEFAULT 'UZS' NOT NULL, 
	timezone VARCHAR(64) DEFAULT 'Asia/Tashkent' NOT NULL, 
	created_by UUID NOT NULL, 
	version INTEGER DEFAULT '1' NOT NULL, 
	created_at TIMESTAMP WITH TIME ZONE DEFAULT now() NOT NULL, 
	updated_at TIMESTAMP WITH TIME ZONE DEFAULT now() NOT NULL, 
	CONSTRAINT pk_companies PRIMARY KEY (id), 
	CONSTRAINT fk_companies_created_by_users FOREIGN KEY(created_by) REFERENCES users (id)
)

""")
    op.execute("""
CREATE TABLE branches (
	id UUID NOT NULL, 
	company_id UUID NOT NULL, 
	name VARCHAR(160) NOT NULL, 
	address VARCHAR(500), 
	created_at TIMESTAMP WITH TIME ZONE DEFAULT now() NOT NULL, 
	CONSTRAINT pk_branches PRIMARY KEY (id), 
	CONSTRAINT uq_branches_company_id_id UNIQUE (company_id, id), 
	CONSTRAINT fk_branches_company_id_companies FOREIGN KEY(company_id) REFERENCES companies (id)
)

""")
    op.execute("""
CREATE TABLE company_memberships (
	id UUID NOT NULL, 
	company_id UUID NOT NULL, 
	user_id UUID NOT NULL, 
	role VARCHAR(32) NOT NULL, 
	status VARCHAR(16) DEFAULT 'ACTIVE' NOT NULL, 
	created_at TIMESTAMP WITH TIME ZONE DEFAULT now() NOT NULL, 
	CONSTRAINT pk_company_memberships PRIMARY KEY (id), 
	CONSTRAINT uq_company_memberships_company_id_user_id UNIQUE (company_id, user_id), 
	CONSTRAINT uq_company_memberships_company_id_id UNIQUE (company_id, id), 
	CONSTRAINT ck_company_memberships_role CHECK (role IN ('OWNER','DIRECTOR','ACCOUNTANT','MANAGER','CASHIER','WAREHOUSE_MANAGER','VIEWER')), 
	CONSTRAINT ck_company_memberships_status CHECK (status IN ('ACTIVE','INACTIVE')), 
	CONSTRAINT fk_company_memberships_company_id_companies FOREIGN KEY(company_id) REFERENCES companies (id), 
	CONSTRAINT fk_company_memberships_user_id_users FOREIGN KEY(user_id) REFERENCES users (id)
)

""")
    op.execute("""CREATE INDEX ix_company_memberships_user_id ON company_memberships (user_id)""")
    op.execute("""
CREATE TABLE refresh_tokens (
	id UUID NOT NULL, 
	session_id UUID NOT NULL, 
	token_hash VARCHAR(64) NOT NULL, 
	expires_at TIMESTAMP WITH TIME ZONE NOT NULL, 
	used_at TIMESTAMP WITH TIME ZONE, 
	created_at TIMESTAMP WITH TIME ZONE DEFAULT now() NOT NULL, 
	CONSTRAINT pk_refresh_tokens PRIMARY KEY (id), 
	CONSTRAINT fk_refresh_tokens_session_id_auth_sessions FOREIGN KEY(session_id) REFERENCES auth_sessions (id), 
	CONSTRAINT uq_refresh_tokens_token_hash UNIQUE (token_hash)
)

""")
    op.execute("""CREATE INDEX ix_refresh_tokens_session_id ON refresh_tokens (session_id)""")
    op.execute("""
CREATE TABLE audit_events (
	id UUID NOT NULL, 
	company_id UUID NOT NULL, 
	actor_id UUID NOT NULL, 
	membership_id UUID, 
	action VARCHAR(80) NOT NULL, 
	entity_id UUID NOT NULL, 
	before JSONB, 
	after JSONB, 
	request_id VARCHAR(36) NOT NULL, 
	ip VARCHAR(64) NOT NULL, 
	created_at TIMESTAMP WITH TIME ZONE DEFAULT now() NOT NULL, 
	CONSTRAINT pk_audit_events PRIMARY KEY (id), 
	CONSTRAINT fk_audit_events_company_id_company_memberships FOREIGN KEY(company_id, membership_id) REFERENCES company_memberships (company_id, id), 
	CONSTRAINT fk_audit_events_company_id_companies FOREIGN KEY(company_id) REFERENCES companies (id), 
	CONSTRAINT fk_audit_events_actor_id_users FOREIGN KEY(actor_id) REFERENCES users (id)
)

""")
    op.execute(
        """CREATE INDEX ix_audit_events_company_id_created_at ON audit_events (company_id, created_at)"""
    )
    apply_rls()


def downgrade() -> None:
    # This SELECT policy references memberships and must be removed before that table.
    op.execute("DROP POLICY company_read ON companies")
    op.drop_table("audit_events")
    op.drop_table("refresh_tokens")
    op.drop_table("company_memberships")
    op.drop_table("branches")
    op.drop_table("companies")
    op.drop_table("auth_sessions")
    op.drop_table("users")


def apply_rls() -> None:
    uid = "NULLIF(current_setting('app.user_id', true), '')::uuid"
    cid = "NULLIF(current_setting('app.company_id', true), '')::uuid"
    for table in ["companies", "company_memberships", "branches", "audit_events"]:
        op.execute(f"ALTER TABLE {table} ENABLE ROW LEVEL SECURITY")
        op.execute(f"ALTER TABLE {table} FORCE ROW LEVEL SECURITY")
    op.execute(f"""CREATE POLICY company_read ON companies FOR SELECT USING (
        id = {cid} OR id IN (SELECT company_id FROM company_memberships
                            WHERE user_id = {uid} AND status='ACTIVE'))""")
    op.execute(
        f"CREATE POLICY company_insert ON companies FOR INSERT WITH CHECK (id={cid} AND created_by={uid})"
    )
    op.execute(
        f"CREATE POLICY company_update ON companies FOR UPDATE USING (id={cid}) WITH CHECK (id={cid})"
    )
    op.execute(
        f"CREATE POLICY membership_read ON company_memberships FOR SELECT USING (user_id={uid} OR company_id={cid})"
    )
    op.execute(
        f"CREATE POLICY membership_insert ON company_memberships FOR INSERT WITH CHECK (company_id={cid})"
    )
    op.execute(
        f"CREATE POLICY membership_update ON company_memberships FOR UPDATE USING (company_id={cid}) WITH CHECK (company_id={cid})"
    )
    op.execute(
        f"CREATE POLICY branch_tenant ON branches FOR ALL USING (company_id={cid}) WITH CHECK (company_id={cid})"
    )
    op.execute(f"CREATE POLICY audit_read ON audit_events FOR SELECT USING (company_id={cid})")
    op.execute(
        f"CREATE POLICY audit_append ON audit_events FOR INSERT WITH CHECK (company_id={cid} AND actor_id={uid})"
    )
    op.execute("GRANT SELECT ON alembic_version TO ai_buxgalter_app")
    op.execute("GRANT SELECT, INSERT ON users TO ai_buxgalter_app")
    op.execute("GRANT UPDATE (password_hash) ON users TO ai_buxgalter_app")
    op.execute(
        "GRANT SELECT, INSERT, UPDATE ON auth_sessions, refresh_tokens, companies, company_memberships, branches TO ai_buxgalter_app"
    )
    op.execute("GRANT SELECT, INSERT ON audit_events TO ai_buxgalter_app")
