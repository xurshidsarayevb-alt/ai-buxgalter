"""Private document images, OCR extraction and reviewed expense proposals."""

from alembic import op

revision = "0007_documents_ocr"
down_revision = "0006_ai_assistant"
branch_labels = None
depends_on = None


def upgrade():
    op.execute(
        "ALTER TABLE ai_action_proposals ADD CONSTRAINT uq_ai_action_proposals_company_id_id_user_id UNIQUE(company_id,id,user_id)"
    )
    op.execute("""
CREATE TABLE documents (
	id UUID NOT NULL, 
	company_id UUID NOT NULL, 
	user_id UUID NOT NULL, 
	branch_id UUID NOT NULL, 
	client_upload_id UUID NOT NULL, 
	source_hash VARCHAR(64) NOT NULL, 
	stored_hash VARCHAR(64) NOT NULL, 
	file_size INTEGER NOT NULL, 
	provider VARCHAR(32) NOT NULL, 
	extraction JSONB NOT NULL, 
	action_id UUID, 
	version INTEGER DEFAULT '1' NOT NULL, 
	created_at TIMESTAMP WITH TIME ZONE DEFAULT now() NOT NULL, 
	CONSTRAINT pk_documents PRIMARY KEY (id), 
	CONSTRAINT uq_documents_company_id_user_id_client_upload_id UNIQUE (company_id, user_id, client_upload_id), 
	CONSTRAINT uq_documents_company_id_source_hash UNIQUE (company_id, source_hash),
    CONSTRAINT uq_documents_company_id_stored_hash UNIQUE (company_id, stored_hash), 
	CONSTRAINT fk_documents_company_id_branches FOREIGN KEY(company_id, branch_id) REFERENCES branches (company_id, id), 
	CONSTRAINT fk_documents_company_id_ai_action_proposals FOREIGN KEY(company_id, action_id, user_id) REFERENCES ai_action_proposals (company_id, id, user_id), 
	CONSTRAINT ck_documents_size_version CHECK (file_size>0 AND file_size<=16777216 AND version>=1), 
	CONSTRAINT fk_documents_company_id_companies FOREIGN KEY(company_id) REFERENCES companies (id), 
	CONSTRAINT fk_documents_user_id_users FOREIGN KEY(user_id) REFERENCES users (id)
)

""")
    cid = "NULLIF(current_setting('app.company_id', true), '')::uuid"
    uid = "NULLIF(current_setting('app.user_id', true), '')::uuid"
    scope = f"company_id={cid} AND user_id={uid}"
    op.execute("ALTER TABLE documents ENABLE ROW LEVEL SECURITY")
    op.execute("ALTER TABLE documents FORCE ROW LEVEL SECURITY")
    op.execute(
        f"CREATE POLICY private_scope ON documents FOR ALL USING ({scope}) WITH CHECK ({scope})"
    )
    op.execute("GRANT SELECT, INSERT ON documents TO ai_buxgalter_app")
    op.execute("GRANT UPDATE (action_id,version) ON documents TO ai_buxgalter_app")


def downgrade():
    op.execute("""
ALTER TABLE documents NO FORCE ROW LEVEL SECURITY;
DO $$ BEGIN
 IF EXISTS (SELECT 1 FROM documents) THEN
 RAISE EXCEPTION 'Stored documents exist; restore a consistent database/object backup';
 END IF;
END $$;
DROP TABLE documents;
ALTER TABLE ai_action_proposals DROP CONSTRAINT uq_ai_action_proposals_company_id_id_user_id;
""")
