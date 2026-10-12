"""Durable mobile receipts, registered devices and commit-ordered snapshot fence."""

from alembic import op

revision = "0008_mobile_sync"
down_revision = "0007_documents_ocr"
branch_labels = None
depends_on = None


def upgrade():
    op.execute(
        "\nCREATE TABLE sync_devices (\n\tid UUID NOT NULL, \n\tcompany_id UUID NOT NULL, \n\tuser_id UUID NOT NULL, \n\tauth_session_id UUID NOT NULL, \n\tname VARCHAR(120) NOT NULL, \n\tplatform VARCHAR(16) NOT NULL, \n\trevoked_at TIMESTAMP WITH TIME ZONE, \n\tcreated_at TIMESTAMP WITH TIME ZONE DEFAULT now() NOT NULL, \n\tCONSTRAINT pk_sync_devices PRIMARY KEY (id), \n\tCONSTRAINT uq_sync_devices_company_id_id_user_id UNIQUE (company_id, id, user_id), \n\tCONSTRAINT fk_sync_devices_company_id_companies FOREIGN KEY(company_id) REFERENCES companies (id), \n\tCONSTRAINT fk_sync_devices_user_id_users FOREIGN KEY(user_id) REFERENCES users (id), \n\tCONSTRAINT fk_sync_devices_auth_session_id_auth_sessions FOREIGN KEY(auth_session_id) REFERENCES auth_sessions (id)\n)\n\n"
    )
    op.execute(
        "\nCREATE TABLE sync_counters (\n\tcompany_id UUID NOT NULL, \n\tlast_sequence BIGINT NOT NULL, \n\tCONSTRAINT pk_sync_counters PRIMARY KEY (company_id), \n\tCONSTRAINT ck_sync_counters_positive_sequence CHECK (last_sequence>=1), \n\tCONSTRAINT fk_sync_counters_company_id_companies FOREIGN KEY(company_id) REFERENCES companies (id)\n)\n\n"
    )
    op.execute(
        "\nCREATE TABLE sync_results (\n\tid UUID NOT NULL, \n\tcompany_id UUID NOT NULL, \n\tuser_id UUID NOT NULL, \n\tdevice_id UUID NOT NULL, \n\tclient_operation_id UUID NOT NULL, \n\trequest_hash VARCHAR(64) NOT NULL, \n\tkind VARCHAR(32) NOT NULL, \n\tstatus VARCHAR(16) NOT NULL, \n\treceipt JSONB, \n\terror_code VARCHAR(64), \n\tclient_created_at TIMESTAMP WITH TIME ZONE NOT NULL, \n\tcreated_at TIMESTAMP WITH TIME ZONE DEFAULT now() NOT NULL, \n\tCONSTRAINT pk_sync_results PRIMARY KEY (id), \n\tCONSTRAINT uq_sync_results_company_id_client_operation_id UNIQUE (company_id, client_operation_id), \n\tCONSTRAINT fk_sync_results_company_id_sync_devices FOREIGN KEY(company_id, device_id, user_id) REFERENCES sync_devices (company_id, id, user_id), \n\tCONSTRAINT ck_sync_results_status CHECK (status IN ('APPLIED','CONFLICT','REJECTED')), \n\tCONSTRAINT ck_sync_results_outcome CHECK ((status='APPLIED' AND receipt IS NOT NULL AND error_code IS NULL) OR (status<>'APPLIED' AND receipt IS NULL AND error_code IS NOT NULL)), \n\tCONSTRAINT fk_sync_results_company_id_companies FOREIGN KEY(company_id) REFERENCES companies (id), \n\tCONSTRAINT fk_sync_results_user_id_users FOREIGN KEY(user_id) REFERENCES users (id)\n)\n\n"
    )
    cid = "NULLIF(current_setting('app.company_id', true), '')::uuid"
    uid = "NULLIF(current_setting('app.user_id', true), '')::uuid"
    for table in ("sync_devices", "sync_results", "sync_counters"):
        scope = f"company_id={cid}"
        if table != "sync_counters":
            scope += f" AND user_id={uid}"
        op.execute(f"ALTER TABLE {table} ENABLE ROW LEVEL SECURITY")
        op.execute(f"ALTER TABLE {table} FORCE ROW LEVEL SECURITY")
        op.execute(
            f"CREATE POLICY tenant_scope ON {table} FOR ALL USING ({scope}) WITH CHECK ({scope})"
        )
        op.execute(f"GRANT SELECT ON {table} TO ai_buxgalter_app")
    op.execute("GRANT INSERT ON sync_devices, sync_results TO ai_buxgalter_app")
    op.execute("GRANT UPDATE (name,auth_session_id,revoked_at) ON sync_devices TO ai_buxgalter_app")
    op.execute("""
CREATE FUNCTION public.advance_sync_counter() RETURNS trigger
LANGUAGE plpgsql SECURITY DEFINER SET search_path=pg_catalog AS $$
BEGIN
 INSERT INTO public.sync_counters(company_id,last_sequence) VALUES(NEW.company_id,1)
 ON CONFLICT(company_id) DO UPDATE SET last_sequence=public.sync_counters.last_sequence+1;
 RETURN NEW;
END $$;
REVOKE ALL ON FUNCTION public.advance_sync_counter() FROM PUBLIC;
CREATE TRIGGER sync_audit_fence AFTER INSERT ON public.audit_events
FOR EACH ROW EXECUTE FUNCTION public.advance_sync_counter();
""")


def downgrade():
    op.execute("""
ALTER TABLE sync_results NO FORCE ROW LEVEL SECURITY;
ALTER TABLE sync_devices NO FORCE ROW LEVEL SECURITY;
DO $$ BEGIN
 IF EXISTS (SELECT 1 FROM sync_results) OR EXISTS (SELECT 1 FROM sync_devices) THEN
 RAISE EXCEPTION 'Mobile commands exist; restore a consistent backup instead of deleting receipts';
 END IF;
END $$;
DROP TRIGGER sync_audit_fence ON public.audit_events;
DROP FUNCTION public.advance_sync_counter();
DROP TABLE sync_results;
DROP TABLE sync_devices;
DROP TABLE sync_counters;
""")
