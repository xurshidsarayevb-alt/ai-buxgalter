"""Private AI histories and immutable, explicitly confirmed proposals."""

from alembic import op

revision = "0006_ai_assistant"
down_revision = "0005_expenses_debts"
branch_labels = None
depends_on = None


def upgrade():
    op.execute("""
CREATE TABLE ai_conversations (
	id UUID NOT NULL, 
	company_id UUID NOT NULL, 
	user_id UUID NOT NULL, 
	title VARCHAR(80) NOT NULL, 
	created_at TIMESTAMP WITH TIME ZONE DEFAULT now() NOT NULL, 
	CONSTRAINT pk_ai_conversations PRIMARY KEY (id), 
	CONSTRAINT uq_ai_conversations_company_id_id_user_id UNIQUE (company_id, id, user_id), 
	CONSTRAINT fk_ai_conversations_company_id_companies FOREIGN KEY(company_id) REFERENCES companies (id), 
	CONSTRAINT fk_ai_conversations_user_id_users FOREIGN KEY(user_id) REFERENCES users (id)
)

""")
    op.execute("""
CREATE TABLE ai_messages (
	id UUID NOT NULL, 
	company_id UUID NOT NULL, 
	user_id UUID NOT NULL, 
	conversation_id UUID NOT NULL, 
	client_message_id UUID NOT NULL, 
	request_hash VARCHAR(64) NOT NULL, 
	scope_hash VARCHAR(64) NOT NULL, 
	question VARCHAR(3000) NOT NULL, 
	answer JSONB NOT NULL, 
	provider VARCHAR(32) NOT NULL, 
	created_at TIMESTAMP WITH TIME ZONE DEFAULT now() NOT NULL, 
	CONSTRAINT pk_ai_messages PRIMARY KEY (id), 
	CONSTRAINT uq_ai_messages_company_id_user_id_client_message_id UNIQUE (company_id, user_id, client_message_id), 
	CONSTRAINT fk_ai_messages_company_id_ai_conversations FOREIGN KEY(company_id, conversation_id, user_id) REFERENCES ai_conversations (company_id, id, user_id), 
	CONSTRAINT fk_ai_messages_company_id_companies FOREIGN KEY(company_id) REFERENCES companies (id), 
	CONSTRAINT fk_ai_messages_user_id_users FOREIGN KEY(user_id) REFERENCES users (id)
)

""")
    op.execute(
        "CREATE INDEX ix_ai_messages_conversation ON ai_messages (company_id, conversation_id, created_at)"
    )
    op.execute("""
CREATE TABLE ai_action_proposals (
	id UUID NOT NULL, 
	company_id UUID NOT NULL, 
	user_id UUID NOT NULL, 
	conversation_id UUID, 
	client_action_id UUID NOT NULL, 
	kind VARCHAR(32) NOT NULL, 
	payload JSONB NOT NULL, 
	payload_hash VARCHAR(64) NOT NULL, 
	request_hash VARCHAR(64) NOT NULL, 
	scope_hash VARCHAR(64) NOT NULL, 
	resource_versions JSONB NOT NULL, 
	preview JSONB NOT NULL, 
	status VARCHAR(16) DEFAULT 'PENDING' NOT NULL, 
	operation_id UUID, 
	result JSONB, 
	expires_at TIMESTAMP WITH TIME ZONE NOT NULL, 
	created_at TIMESTAMP WITH TIME ZONE DEFAULT now() NOT NULL, 
	CONSTRAINT pk_ai_action_proposals PRIMARY KEY (id), 
	CONSTRAINT uq_ai_action_proposals_company_id_user_id_client_action_id UNIQUE (company_id, user_id, client_action_id), 
	CONSTRAINT fk_ai_action_proposals_company_id_ai_conversations FOREIGN KEY(company_id, conversation_id, user_id) REFERENCES ai_conversations (company_id, id, user_id), 
	CONSTRAINT fk_ai_action_proposals_company_id_business_operations FOREIGN KEY(company_id, operation_id) REFERENCES business_operations (company_id, id), 
	CONSTRAINT ck_ai_action_proposals_kind CHECK (kind IN ('DEBT_OPENING','EXPENSE')), 
	CONSTRAINT ck_ai_action_proposals_status CHECK (status IN ('PENDING','EXECUTED','CANCELLED')), 
	CONSTRAINT ck_ai_action_proposals_execution CHECK ((status='EXECUTED' AND operation_id IS NOT NULL AND result IS NOT NULL) OR (status<>'EXECUTED' AND operation_id IS NULL AND result IS NULL)), 
	CONSTRAINT fk_ai_action_proposals_company_id_companies FOREIGN KEY(company_id) REFERENCES companies (id), 
	CONSTRAINT fk_ai_action_proposals_user_id_users FOREIGN KEY(user_id) REFERENCES users (id)
)

""")
    cid = "NULLIF(current_setting('app.company_id', true), '')::uuid"
    uid = "NULLIF(current_setting('app.user_id', true), '')::uuid"
    for table in ("ai_conversations", "ai_messages", "ai_action_proposals"):
        op.execute(f"ALTER TABLE {table} ENABLE ROW LEVEL SECURITY")
        op.execute(f"ALTER TABLE {table} FORCE ROW LEVEL SECURITY")
        scope = f"company_id={cid} AND user_id={uid}"
        op.execute(
            f"CREATE POLICY private_scope ON {table} FOR ALL USING ({scope}) WITH CHECK ({scope})"
        )
        op.execute(f"GRANT SELECT, INSERT ON {table} TO ai_buxgalter_app")
    op.execute(
        "GRANT UPDATE (status, operation_id, result) ON ai_action_proposals TO ai_buxgalter_app"
    )


def downgrade():
    op.execute("""
ALTER TABLE ai_action_proposals NO FORCE ROW LEVEL SECURITY;
DO $$ BEGIN
 IF EXISTS (SELECT 1 FROM ai_action_proposals WHERE status='EXECUTED') THEN
 RAISE EXCEPTION 'Executed AI actions exist; restore a consistent backup instead of downgrading';
 END IF;
END $$;
DROP TABLE ai_action_proposals;
DROP TABLE ai_messages;
DROP TABLE ai_conversations;
""")
