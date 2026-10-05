"""Sales, cash, customers and initial receivables. Explicit schema snapshot."""

from alembic import op

revision = "0004_sales_cash"
down_revision = "0003_inventory"
branch_labels = None
depends_on = None


def upgrade() -> None:
    op.execute("""
CREATE TABLE parties (
	id UUID NOT NULL, 
	company_id UUID NOT NULL, 
	name VARCHAR(160) NOT NULL, 
	phone VARCHAR(13), 
	address VARCHAR(500), 
	notes VARCHAR(2000), 
	is_customer BOOLEAN DEFAULT 'true' NOT NULL, 
	is_supplier BOOLEAN DEFAULT 'false' NOT NULL, 
	is_active BOOLEAN DEFAULT 'true' NOT NULL, 
	version INTEGER DEFAULT '1' NOT NULL, 
	created_at TIMESTAMP WITH TIME ZONE DEFAULT now() NOT NULL, 
	CONSTRAINT pk_parties PRIMARY KEY (id), 
	CONSTRAINT uq_parties_company_id_id UNIQUE (company_id, id), 
	CONSTRAINT ck_parties_role CHECK (is_customer OR is_supplier), 
	CONSTRAINT fk_parties_company_id_companies FOREIGN KEY(company_id) REFERENCES companies (id)
)

""")
    op.execute("""
CREATE TABLE command_keys (
	id UUID NOT NULL, 
	company_id UUID NOT NULL, 
	actor_id UUID NOT NULL, 
	route VARCHAR(32) NOT NULL, 
	key VARCHAR(128) NOT NULL, 
	request_hash VARCHAR(64) NOT NULL, 
	operation_id UUID NOT NULL, 
	created_at TIMESTAMP WITH TIME ZONE DEFAULT now() NOT NULL, 
	CONSTRAINT pk_command_keys PRIMARY KEY (id), 
	CONSTRAINT uq_command_keys_company_id_actor_id_route_key UNIQUE (company_id, actor_id, route, key), 
	CONSTRAINT fk_command_keys_company_id_business_operations FOREIGN KEY(company_id, operation_id) REFERENCES business_operations (company_id, id), 
	CONSTRAINT fk_command_keys_company_id_companies FOREIGN KEY(company_id) REFERENCES companies (id), 
	CONSTRAINT fk_command_keys_actor_id_users FOREIGN KEY(actor_id) REFERENCES users (id)
)

""")
    op.execute("""
CREATE TABLE financial_accounts (
	id UUID NOT NULL, 
	company_id UUID NOT NULL, 
	branch_id UUID, 
	cashier_membership_id UUID, 
	name VARCHAR(160) NOT NULL, 
	type VARCHAR(16) NOT NULL, 
	currency VARCHAR(3) DEFAULT 'UZS' NOT NULL, 
	opening_balance NUMERIC(18, 2) DEFAULT '0' NOT NULL, 
	current_balance NUMERIC(18, 2) DEFAULT '0' NOT NULL, 
	version INTEGER DEFAULT '0' NOT NULL, 
	is_active BOOLEAN DEFAULT 'true' NOT NULL, 
	created_at TIMESTAMP WITH TIME ZONE DEFAULT now() NOT NULL, 
	CONSTRAINT pk_financial_accounts PRIMARY KEY (id), 
	CONSTRAINT uq_financial_accounts_company_id_id UNIQUE (company_id, id), 
	CONSTRAINT uq_financial_accounts_company_id_name UNIQUE (company_id, name), 
	CONSTRAINT fk_financial_accounts_company_id_branches FOREIGN KEY(company_id, branch_id) REFERENCES branches (company_id, id), 
	CONSTRAINT fk_financial_accounts_company_id_company_memberships FOREIGN KEY(company_id, cashier_membership_id) REFERENCES company_memberships (company_id, id), 
	CONSTRAINT ck_financial_accounts_type CHECK (type IN ('CASH','BANK','CARD','OTHER')), 
	CONSTRAINT ck_financial_accounts_currency CHECK (currency='UZS'), 
	CONSTRAINT ck_financial_accounts_balance CHECK (opening_balance>=0 AND current_balance>=0 AND version>=0), 
	CONSTRAINT ck_financial_accounts_assignment CHECK (cashier_membership_id IS NULL OR branch_id IS NOT NULL), 
	CONSTRAINT fk_financial_accounts_company_id_companies FOREIGN KEY(company_id) REFERENCES companies (id)
)

""")
    op.execute("""
CREATE TABLE account_transfers (
	id UUID NOT NULL, 
	company_id UUID NOT NULL, 
	operation_id UUID NOT NULL, 
	from_account_id UUID NOT NULL, 
	to_account_id UUID NOT NULL, 
	amount NUMERIC(18, 2) NOT NULL, 
	reason VARCHAR(500) NOT NULL, 
	created_at TIMESTAMP WITH TIME ZONE DEFAULT now() NOT NULL, 
	CONSTRAINT pk_account_transfers PRIMARY KEY (id), 
	CONSTRAINT uq_account_transfers_company_id_id UNIQUE (company_id, id), 
	CONSTRAINT uq_account_transfers_company_id_operation_id UNIQUE (company_id, operation_id), 
	CONSTRAINT fk_account_transfers_company_id_business_operations FOREIGN KEY(company_id, operation_id) REFERENCES business_operations (company_id, id), 
	CONSTRAINT fk_account_transfers_company_id_financial_accounts FOREIGN KEY(company_id, from_account_id) REFERENCES financial_accounts (company_id, id), 
	CONSTRAINT fk_account_transfers_to_account FOREIGN KEY(company_id, to_account_id) REFERENCES financial_accounts (company_id, id), 
	CONSTRAINT ck_account_transfers_transfer CHECK (from_account_id<>to_account_id AND amount>0), 
	CONSTRAINT fk_account_transfers_company_id_companies FOREIGN KEY(company_id) REFERENCES companies (id)
)

""")
    op.execute("""
CREATE TABLE money_transactions (
	id UUID NOT NULL, 
	company_id UUID NOT NULL, 
	operation_id UUID NOT NULL, 
	account_id UUID NOT NULL, 
	direction VARCHAR(3) NOT NULL, 
	amount NUMERIC(18, 2) NOT NULL, 
	kind VARCHAR(24) NOT NULL, 
	created_at TIMESTAMP WITH TIME ZONE DEFAULT now() NOT NULL, 
	CONSTRAINT pk_money_transactions PRIMARY KEY (id), 
	CONSTRAINT uq_money_transactions_company_id_id UNIQUE (company_id, id), 
	CONSTRAINT uq_money_transactions_company_id_operation_id_account_id UNIQUE (company_id, operation_id, account_id), 
	CONSTRAINT fk_money_transactions_company_id_business_operations FOREIGN KEY(company_id, operation_id) REFERENCES business_operations (company_id, id), 
	CONSTRAINT fk_money_transactions_company_id_financial_accounts FOREIGN KEY(company_id, account_id) REFERENCES financial_accounts (company_id, id), 
	CONSTRAINT ck_money_transactions_amount CHECK (direction IN ('IN','OUT') AND amount>0), 
	CONSTRAINT ck_money_transactions_kind CHECK (kind IN ('OPENING','SALE_PAYMENT','TRANSFER')), 
	CONSTRAINT fk_money_transactions_company_id_companies FOREIGN KEY(company_id) REFERENCES companies (id)
)

""")
    op.execute(
        """CREATE INDEX ix_money_transactions_company_account_created ON money_transactions (company_id, account_id, created_at)"""
    )
    op.execute("""
CREATE TABLE payments (
	id UUID NOT NULL, 
	company_id UUID NOT NULL, 
	operation_id UUID NOT NULL, 
	account_id UUID NOT NULL, 
	party_id UUID, 
	direction VARCHAR(3) DEFAULT 'IN' NOT NULL, 
	amount NUMERIC(18, 2) NOT NULL, 
	method VARCHAR(16) NOT NULL, 
	paid_at TIMESTAMP WITH TIME ZONE DEFAULT now() NOT NULL, 
	CONSTRAINT pk_payments PRIMARY KEY (id), 
	CONSTRAINT uq_payments_company_id_id UNIQUE (company_id, id), 
	CONSTRAINT uq_payments_company_id_operation_id_account_id UNIQUE (company_id, operation_id, account_id), 
	CONSTRAINT fk_payments_company_id_business_operations FOREIGN KEY(company_id, operation_id) REFERENCES business_operations (company_id, id), 
	CONSTRAINT fk_payments_company_id_financial_accounts FOREIGN KEY(company_id, account_id) REFERENCES financial_accounts (company_id, id), 
	CONSTRAINT fk_payments_company_id_parties FOREIGN KEY(company_id, party_id) REFERENCES parties (company_id, id), 
	CONSTRAINT ck_payments_amount CHECK (amount>0 AND direction='IN'), 
	CONSTRAINT ck_payments_method CHECK (method IN ('CASH','BANK','CARD','OTHER')), 
	CONSTRAINT fk_payments_company_id_companies FOREIGN KEY(company_id) REFERENCES companies (id)
)

""")
    op.execute("""
CREATE TABLE sales (
	id UUID NOT NULL, 
	company_id UUID NOT NULL, 
	operation_id UUID NOT NULL, 
	branch_id UUID NOT NULL, 
	warehouse_id UUID NOT NULL, 
	customer_id UUID, 
	cashier_id UUID NOT NULL, 
	document_number VARCHAR(40) NOT NULL, 
	status VARCHAR(16) DEFAULT 'POSTED' NOT NULL, 
	payment_status VARCHAR(16) NOT NULL, 
	gross_amount NUMERIC(18, 2) NOT NULL, 
	line_discount_amount NUMERIC(18, 2) NOT NULL, 
	discount_amount NUMERIC(18, 2) NOT NULL, 
	total_amount NUMERIC(18, 2) NOT NULL, 
	paid_amount NUMERIC(18, 2) NOT NULL, 
	debt_amount NUMERIC(18, 2) NOT NULL, 
	cogs_amount NUMERIC(18, 2) NOT NULL, 
	created_at TIMESTAMP WITH TIME ZONE DEFAULT now() NOT NULL, 
	CONSTRAINT pk_sales PRIMARY KEY (id), 
	CONSTRAINT uq_sales_company_id_id UNIQUE (company_id, id), 
	CONSTRAINT uq_sales_company_id_operation_id UNIQUE (company_id, operation_id), 
	CONSTRAINT uq_sales_company_id_document_number UNIQUE (company_id, document_number), 
	CONSTRAINT fk_sales_company_id_business_operations FOREIGN KEY(company_id, operation_id) REFERENCES business_operations (company_id, id), 
	CONSTRAINT fk_sales_company_id_warehouses FOREIGN KEY(company_id, warehouse_id) REFERENCES warehouses (company_id, id), 
	CONSTRAINT fk_sales_company_id_branches FOREIGN KEY(company_id, branch_id) REFERENCES branches (company_id, id), 
	CONSTRAINT fk_sales_company_id_parties FOREIGN KEY(company_id, customer_id) REFERENCES parties (company_id, id), 
	CONSTRAINT ck_sales_amounts CHECK (gross_amount>=0 AND line_discount_amount>=0 AND discount_amount>=0 AND total_amount>=0 AND paid_amount>=0 AND debt_amount>=0 AND cogs_amount>=0), 
	CONSTRAINT ck_sales_totals CHECK (gross_amount-line_discount_amount-discount_amount=total_amount AND paid_amount+debt_amount=total_amount), 
	CONSTRAINT ck_sales_credit_customer CHECK (debt_amount=0 OR customer_id IS NOT NULL), 
	CONSTRAINT ck_sales_status CHECK (status='POSTED'), 
	CONSTRAINT ck_sales_payment_status CHECK ((payment_status='PAID' AND debt_amount=0) OR (payment_status='UNPAID' AND paid_amount=0 AND debt_amount>0) OR (payment_status='PARTIAL' AND paid_amount>0 AND debt_amount>0)), 
	CONSTRAINT fk_sales_company_id_companies FOREIGN KEY(company_id) REFERENCES companies (id), 
	CONSTRAINT fk_sales_cashier_id_users FOREIGN KEY(cashier_id) REFERENCES users (id)
)

""")
    op.execute(
        """CREATE INDEX ix_sales_company_branch_created ON sales (company_id, branch_id, created_at)"""
    )
    op.execute("""
CREATE TABLE debts (
	id UUID NOT NULL, 
	company_id UUID NOT NULL, 
	operation_id UUID NOT NULL, 
	party_id UUID NOT NULL, 
	sale_id UUID NOT NULL, 
	type VARCHAR(16) DEFAULT 'RECEIVABLE' NOT NULL, 
	original_amount NUMERIC(18, 2) NOT NULL, 
	remaining_amount NUMERIC(18, 2) NOT NULL, 
	due_date DATE, 
	settlement_status VARCHAR(16) DEFAULT 'OPEN' NOT NULL, 
	created_at TIMESTAMP WITH TIME ZONE DEFAULT now() NOT NULL, 
	CONSTRAINT pk_debts PRIMARY KEY (id), 
	CONSTRAINT uq_debts_company_id_id UNIQUE (company_id, id), 
	CONSTRAINT uq_debts_company_id_sale_id UNIQUE (company_id, sale_id), 
	CONSTRAINT fk_debts_company_id_business_operations FOREIGN KEY(company_id, operation_id) REFERENCES business_operations (company_id, id), 
	CONSTRAINT fk_debts_company_id_parties FOREIGN KEY(company_id, party_id) REFERENCES parties (company_id, id), 
	CONSTRAINT fk_debts_company_id_sales FOREIGN KEY(company_id, sale_id) REFERENCES sales (company_id, id), 
	CONSTRAINT ck_debts_type CHECK (type='RECEIVABLE'), 
	CONSTRAINT ck_debts_amounts CHECK (original_amount>0 AND remaining_amount>=0 AND remaining_amount<=original_amount), 
	CONSTRAINT ck_debts_settlement CHECK ((settlement_status='OPEN' AND remaining_amount=original_amount) OR (settlement_status='PARTIAL' AND remaining_amount>0 AND remaining_amount<original_amount) OR (settlement_status='PAID' AND remaining_amount=0)), 
	CONSTRAINT fk_debts_company_id_companies FOREIGN KEY(company_id) REFERENCES companies (id)
)

""")
    op.execute(
        """CREATE INDEX ix_debts_company_party_due ON debts (company_id, party_id, due_date)"""
    )
    op.execute("""
CREATE TABLE payment_allocations (
	id UUID NOT NULL, 
	company_id UUID NOT NULL, 
	payment_id UUID NOT NULL, 
	sale_id UUID NOT NULL, 
	amount NUMERIC(18, 2) NOT NULL, 
	CONSTRAINT pk_payment_allocations PRIMARY KEY (id), 
	CONSTRAINT uq_payment_allocations_company_id_payment_id UNIQUE (company_id, payment_id), 
	CONSTRAINT fk_payment_allocations_company_id_payments FOREIGN KEY(company_id, payment_id) REFERENCES payments (company_id, id), 
	CONSTRAINT fk_payment_allocations_company_id_sales FOREIGN KEY(company_id, sale_id) REFERENCES sales (company_id, id), 
	CONSTRAINT ck_payment_allocations_amount CHECK (amount>0), 
	CONSTRAINT fk_payment_allocations_company_id_companies FOREIGN KEY(company_id) REFERENCES companies (id)
)

""")
    op.execute(
        """CREATE INDEX ix_payment_allocations_company_sale ON payment_allocations (company_id, sale_id)"""
    )
    op.execute("""
CREATE TABLE sale_items (
	id UUID NOT NULL, 
	company_id UUID NOT NULL, 
	sale_id UUID NOT NULL, 
	product_id UUID NOT NULL, 
	product_name VARCHAR(200) NOT NULL, 
	sku VARCHAR(80) NOT NULL, 
	unit VARCHAR(16) NOT NULL, 
	quantity NUMERIC(18, 6) NOT NULL, 
	price NUMERIC(18, 2) NOT NULL, 
	gross_amount NUMERIC(18, 2) NOT NULL, 
	discount_amount NUMERIC(18, 2) NOT NULL, 
	allocated_discount NUMERIC(18, 2) NOT NULL, 
	total_amount NUMERIC(18, 2) NOT NULL, 
	unit_cost_snapshot NUMERIC(24, 8) NOT NULL, 
	cogs_amount NUMERIC(18, 2) NOT NULL, 
	CONSTRAINT pk_sale_items PRIMARY KEY (id), 
	CONSTRAINT uq_sale_items_company_id_id UNIQUE (company_id, id), 
	CONSTRAINT uq_sale_items_company_id_sale_id_product_id UNIQUE (company_id, sale_id, product_id), 
	CONSTRAINT fk_sale_items_company_id_sales FOREIGN KEY(company_id, sale_id) REFERENCES sales (company_id, id), 
	CONSTRAINT fk_sale_items_company_id_products FOREIGN KEY(company_id, product_id) REFERENCES products (company_id, id), 
	CONSTRAINT ck_sale_items_amounts CHECK (quantity>0 AND price>=0 AND gross_amount>=0 AND discount_amount>=0 AND allocated_discount>=0 AND total_amount>=0 AND unit_cost_snapshot>=0 AND cogs_amount>=0), 
	CONSTRAINT ck_sale_items_total CHECK (gross_amount-discount_amount-allocated_discount=total_amount), 
	CONSTRAINT fk_sale_items_company_id_companies FOREIGN KEY(company_id) REFERENCES companies (id)
)

""")
    apply_rls()


def apply_rls() -> None:
    cid = "NULLIF(current_setting('app.company_id', true), '')::uuid"
    for table in [
        "parties",
        "command_keys",
        "financial_accounts",
        "account_transfers",
        "money_transactions",
        "payments",
        "sales",
        "debts",
        "payment_allocations",
        "sale_items",
    ]:
        op.execute(f"ALTER TABLE {table} ENABLE ROW LEVEL SECURITY")
        op.execute(f"ALTER TABLE {table} FORCE ROW LEVEL SECURITY")
        op.execute(
            f"CREATE POLICY tenant_scope ON {table} FOR ALL USING (company_id={cid}) WITH CHECK (company_id={cid})"
        )
    op.execute(
        "GRANT SELECT, INSERT ON account_transfers, command_keys, debts, financial_accounts, money_transactions, parties, payment_allocations, payments, sale_items, sales TO ai_buxgalter_app"
    )
    op.execute("GRANT UPDATE ON parties, financial_accounts TO ai_buxgalter_app")


def downgrade() -> None:
    op.drop_table("sale_items")
    op.drop_table("payment_allocations")
    op.drop_table("debts")
    op.drop_table("sales")
    op.drop_table("payments")
    op.drop_table("money_transactions")
    op.drop_table("account_transfers")
    op.drop_table("financial_accounts")
    op.drop_table("command_keys")
    op.drop_table("parties")
