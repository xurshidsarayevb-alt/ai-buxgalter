"""Expenses, payable/opening debts and immutable debt settlements."""

from alembic import op

revision = "0005_expenses_debts"
down_revision = "0004_sales_cash"
branch_labels = None
depends_on = None


def upgrade() -> None:
    op.execute("""
CREATE TABLE expense_categories (
	id UUID NOT NULL, 
	company_id UUID NOT NULL, 
	name VARCHAR(160) NOT NULL, 
	is_active BOOLEAN DEFAULT 'true' NOT NULL, 
	version INTEGER DEFAULT '1' NOT NULL, 
	created_at TIMESTAMP WITH TIME ZONE DEFAULT now() NOT NULL, 
	CONSTRAINT pk_expense_categories PRIMARY KEY (id), 
	CONSTRAINT uq_expense_categories_company_id_id UNIQUE (company_id, id), 
	CONSTRAINT uq_expense_categories_company_id_name UNIQUE (company_id, name), 
	CONSTRAINT fk_expense_categories_company_id_companies FOREIGN KEY(company_id) REFERENCES companies (id)
)

""")
    op.execute("""
CREATE TABLE expenses (
	id UUID NOT NULL, 
	company_id UUID NOT NULL, 
	operation_id UUID NOT NULL, 
	branch_id UUID NOT NULL, 
	category_id UUID NOT NULL, 
	payment_account_id UUID, 
	supplier_id UUID, 
	amount NUMERIC(18, 2) NOT NULL, 
	paid_amount NUMERIC(18, 2) NOT NULL, 
	debt_amount NUMERIC(18, 2) NOT NULL, 
	description VARCHAR(500) NOT NULL, 
	date DATE NOT NULL, 
	created_at TIMESTAMP WITH TIME ZONE DEFAULT now() NOT NULL, 
	CONSTRAINT pk_expenses PRIMARY KEY (id), 
	CONSTRAINT uq_expenses_company_id_id UNIQUE (company_id, id), 
	CONSTRAINT uq_expenses_company_id_operation_id UNIQUE (company_id, operation_id), 
	CONSTRAINT fk_expenses_company_id_business_operations FOREIGN KEY(company_id, operation_id) REFERENCES business_operations (company_id, id), 
	CONSTRAINT fk_expenses_company_id_branches FOREIGN KEY(company_id, branch_id) REFERENCES branches (company_id, id), 
	CONSTRAINT fk_expenses_company_id_expense_categories FOREIGN KEY(company_id, category_id) REFERENCES expense_categories (company_id, id), 
	CONSTRAINT fk_expenses_company_id_financial_accounts FOREIGN KEY(company_id, payment_account_id) REFERENCES financial_accounts (company_id, id), 
	CONSTRAINT fk_expenses_company_id_parties FOREIGN KEY(company_id, supplier_id) REFERENCES parties (company_id, id), 
	CONSTRAINT ck_expenses_amounts CHECK (amount>0 AND paid_amount>=0 AND debt_amount>=0 AND paid_amount+debt_amount=amount), 
	CONSTRAINT ck_expenses_payment CHECK ((paid_amount=0 AND payment_account_id IS NULL) OR (paid_amount>0 AND payment_account_id IS NOT NULL)), 
	CONSTRAINT ck_expenses_supplier CHECK (debt_amount=0 OR supplier_id IS NOT NULL), 
	CONSTRAINT fk_expenses_company_id_companies FOREIGN KEY(company_id) REFERENCES companies (id)
)

""")
    op.execute(
        """CREATE INDEX ix_expenses_company_branch_date ON expenses (company_id, branch_id, date)"""
    )
    op.execute("""ALTER TABLE debts ADD COLUMN branch_id UUID;
ALTER TABLE debts ADD COLUMN expense_id UUID;
ALTER TABLE debts ADD COLUMN source_kind VARCHAR(16) DEFAULT 'SALE' NOT NULL;
ALTER TABLE debts ADD COLUMN reason VARCHAR(500);
ALTER TABLE debts ALTER COLUMN sale_id DROP NOT NULL;
-- Migration-owned tables stay exclusively locked until this transaction commits.
-- The owner needs to see legacy rows for the backfill; FORCE RLS is restored below.
ALTER TABLE debts NO FORCE ROW LEVEL SECURITY;
ALTER TABLE sales NO FORCE ROW LEVEL SECURITY;
UPDATE debts d SET branch_id=s.branch_id FROM sales s
 WHERE d.company_id=s.company_id AND d.sale_id=s.id;
ALTER TABLE sales FORCE ROW LEVEL SECURITY;
ALTER TABLE debts FORCE ROW LEVEL SECURITY;
ALTER TABLE debts ALTER COLUMN branch_id SET NOT NULL;
ALTER TABLE debts DROP CONSTRAINT ck_debts_type;
ALTER TABLE debts ADD CONSTRAINT ck_debts_type CHECK (type IN ('RECEIVABLE','PAYABLE'));
ALTER TABLE debts ADD CONSTRAINT ck_debts_source CHECK (
 (source_kind='SALE' AND sale_id IS NOT NULL AND expense_id IS NULL AND type='RECEIVABLE') OR
 (source_kind='EXPENSE' AND expense_id IS NOT NULL AND sale_id IS NULL AND type='PAYABLE') OR
 (source_kind='OPENING' AND sale_id IS NULL AND expense_id IS NULL));
ALTER TABLE debts ADD CONSTRAINT fk_debts_company_id_branches
 FOREIGN KEY(company_id,branch_id) REFERENCES branches(company_id,id);
ALTER TABLE debts ADD CONSTRAINT fk_debts_company_id_expenses
 FOREIGN KEY(company_id,expense_id) REFERENCES expenses(company_id,id);
ALTER TABLE debts ADD CONSTRAINT uq_debts_company_id_expense_id UNIQUE(company_id,expense_id);
ALTER TABLE debts ADD CONSTRAINT uq_debts_company_id_operation_id UNIQUE(company_id,operation_id);
ALTER TABLE money_transactions DROP CONSTRAINT ck_money_transactions_kind;
ALTER TABLE money_transactions ADD CONSTRAINT ck_money_transactions_kind CHECK
 (kind IN ('OPENING','SALE_PAYMENT','TRANSFER','EXPENSE','DEBT_PAYMENT','DEBT_PAYMENT_REVERSAL'));
""")
    op.execute("""
CREATE TABLE debt_payments (
	id UUID NOT NULL, 
	company_id UUID NOT NULL, 
	operation_id UUID NOT NULL, 
	debt_id UUID NOT NULL, 
	account_id UUID NOT NULL, 
	reversal_of_id UUID, 
	amount NUMERIC(18, 2) NOT NULL, 
	remaining_after NUMERIC(18, 2) NOT NULL, 
	direction VARCHAR(3) NOT NULL, 
	reason VARCHAR(500) NOT NULL, 
	created_at TIMESTAMP WITH TIME ZONE DEFAULT now() NOT NULL, 
	CONSTRAINT pk_debt_payments PRIMARY KEY (id), 
	CONSTRAINT uq_debt_payments_company_id_id UNIQUE (company_id, id), 
	CONSTRAINT uq_debt_payments_company_id_operation_id UNIQUE (company_id, operation_id), 
	CONSTRAINT uq_debt_payments_company_id_reversal_of_id UNIQUE (company_id, reversal_of_id), 
	CONSTRAINT fk_debt_payments_company_id_business_operations FOREIGN KEY(company_id, operation_id) REFERENCES business_operations (company_id, id), 
	CONSTRAINT fk_debt_payments_company_id_debts FOREIGN KEY(company_id, debt_id) REFERENCES debts (company_id, id), 
	CONSTRAINT fk_debt_payments_company_id_financial_accounts FOREIGN KEY(company_id, account_id) REFERENCES financial_accounts (company_id, id), 
	CONSTRAINT fk_debt_payments_company_id_debt_payments FOREIGN KEY(company_id, reversal_of_id) REFERENCES debt_payments (company_id, id), 
	CONSTRAINT ck_debt_payments_amount CHECK (amount>0 AND remaining_after>=0), 
	CONSTRAINT ck_debt_payments_direction CHECK (direction IN ('IN','OUT')), 
	CONSTRAINT ck_debt_payments_reversal CHECK (reversal_of_id IS NULL OR reversal_of_id<>id), 
	CONSTRAINT fk_debt_payments_company_id_companies FOREIGN KEY(company_id) REFERENCES companies (id)
)

""")
    op.execute(
        """CREATE INDEX ix_debt_payments_company_debt_created ON debt_payments (company_id, debt_id, created_at)"""
    )
    cid = "NULLIF(current_setting('app.company_id', true), '')::uuid"
    for table in ("expense_categories", "expenses", "debt_payments"):
        op.execute(f"ALTER TABLE {table} ENABLE ROW LEVEL SECURITY")
        op.execute(f"ALTER TABLE {table} FORCE ROW LEVEL SECURITY")
        op.execute(
            f"CREATE POLICY tenant_scope ON {table} FOR ALL USING (company_id={cid}) WITH CHECK (company_id={cid})"
        )
        op.execute(f"GRANT SELECT, INSERT ON {table} TO ai_buxgalter_app")
    op.execute("GRANT UPDATE ON expense_categories TO ai_buxgalter_app")


def downgrade() -> None:
    # Refuse to discard posted financial data or leave cash projections inconsistent.
    # A full destructive test round-trip clears its validated disposable database first.
    op.execute("""
ALTER TABLE expenses NO FORCE ROW LEVEL SECURITY;
ALTER TABLE debts NO FORCE ROW LEVEL SECURITY;
ALTER TABLE debt_payments NO FORCE ROW LEVEL SECURITY;
ALTER TABLE money_transactions NO FORCE ROW LEVEL SECURITY;
DO $$ BEGIN
 IF EXISTS (SELECT 1 FROM expenses) OR EXISTS (SELECT 1 FROM debt_payments)
 OR EXISTS (SELECT 1 FROM debts WHERE source_kind<>'SALE')
 OR EXISTS (SELECT 1 FROM money_transactions WHERE kind IN ('EXPENSE','DEBT_PAYMENT','DEBT_PAYMENT_REVERSAL'))
 THEN RAISE EXCEPTION 'Phase 5 has financial postings; restore a consistent backup instead of downgrading';
 END IF;
END $$;
ALTER TABLE debts FORCE ROW LEVEL SECURITY;
ALTER TABLE money_transactions FORCE ROW LEVEL SECURITY;
DROP TABLE debt_payments;
ALTER TABLE debts DROP CONSTRAINT fk_debts_company_id_expenses;
ALTER TABLE debts DROP CONSTRAINT fk_debts_company_id_branches;
ALTER TABLE debts DROP CONSTRAINT uq_debts_company_id_expense_id;
ALTER TABLE debts DROP CONSTRAINT uq_debts_company_id_operation_id;
ALTER TABLE debts DROP CONSTRAINT ck_debts_source;
ALTER TABLE debts DROP CONSTRAINT ck_debts_type;
ALTER TABLE debts ADD CONSTRAINT ck_debts_type CHECK (type='RECEIVABLE');
ALTER TABLE debts ALTER COLUMN sale_id SET NOT NULL;
ALTER TABLE debts DROP COLUMN branch_id;
ALTER TABLE debts DROP COLUMN expense_id;
ALTER TABLE debts DROP COLUMN source_kind;
ALTER TABLE debts DROP COLUMN reason;
DROP TABLE expenses;
DROP TABLE expense_categories;
ALTER TABLE money_transactions DROP CONSTRAINT ck_money_transactions_kind;
ALTER TABLE money_transactions ADD CONSTRAINT ck_money_transactions_kind CHECK
 (kind IN ('OPENING','SALE_PAYMENT','TRANSFER'));
""")
