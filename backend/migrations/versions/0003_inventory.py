"""Inventory catalog, branch assignments, immutable postings and tenant RLS. Explicit snapshot."""

from alembic import op

revision = "0003_inventory"
down_revision = "0002_auth_tenants"
branch_labels = None
depends_on = None


def upgrade() -> None:
    op.execute(
        "ALTER TABLE company_memberships ADD COLUMN scope_mode VARCHAR(16) DEFAULT 'ALL' NOT NULL"
    )
    op.execute(
        "ALTER TABLE company_memberships ADD CONSTRAINT ck_company_memberships_scope CHECK (scope_mode IN ('ALL','ASSIGNED') AND (role<>'OWNER' OR scope_mode='ALL'))"
    )
    op.execute("""
CREATE TABLE business_operations (
	id UUID NOT NULL, 
	company_id UUID NOT NULL, 
	actor_id UUID NOT NULL, 
	type VARCHAR(32) NOT NULL, 
	status VARCHAR(16) DEFAULT 'POSTED' NOT NULL, 
	posted_at TIMESTAMP WITH TIME ZONE DEFAULT now() NOT NULL, 
	CONSTRAINT pk_business_operations PRIMARY KEY (id), 
	CONSTRAINT uq_business_operations_company_id_id UNIQUE (company_id, id), 
	CONSTRAINT ck_business_operations_status CHECK (status='POSTED'), 
	CONSTRAINT fk_business_operations_company_id_companies FOREIGN KEY(company_id) REFERENCES companies (id), 
	CONSTRAINT fk_business_operations_actor_id_users FOREIGN KEY(actor_id) REFERENCES users (id)
)

""")
    op.execute("""
CREATE TABLE product_categories (
	id UUID NOT NULL, 
	company_id UUID NOT NULL, 
	name VARCHAR(160) NOT NULL, 
	parent_id UUID, 
	CONSTRAINT pk_product_categories PRIMARY KEY (id), 
	CONSTRAINT uq_product_categories_company_id_id UNIQUE (company_id, id), 
	CONSTRAINT uq_product_categories_company_id_name UNIQUE (company_id, name), 
	CONSTRAINT fk_product_categories_company_id_product_categories FOREIGN KEY(company_id, parent_id) REFERENCES product_categories (company_id, id), 
	CONSTRAINT fk_product_categories_company_id_companies FOREIGN KEY(company_id) REFERENCES companies (id)
)

""")
    op.execute("""
CREATE TABLE membership_scopes (
	id UUID NOT NULL, 
	company_id UUID NOT NULL, 
	membership_id UUID NOT NULL, 
	branch_id UUID NOT NULL, 
	CONSTRAINT pk_membership_scopes PRIMARY KEY (id), 
	CONSTRAINT uq_membership_scopes_company_id_membership_id_branch_id UNIQUE (company_id, membership_id, branch_id), 
	CONSTRAINT fk_membership_scopes_company_id_company_memberships FOREIGN KEY(company_id, membership_id) REFERENCES company_memberships (company_id, id), 
	CONSTRAINT fk_membership_scopes_company_id_branches FOREIGN KEY(company_id, branch_id) REFERENCES branches (company_id, id), 
	CONSTRAINT fk_membership_scopes_company_id_companies FOREIGN KEY(company_id) REFERENCES companies (id)
)

""")
    op.execute("""
CREATE TABLE products (
	id UUID NOT NULL, 
	company_id UUID NOT NULL, 
	sku VARCHAR(80) NOT NULL, 
	barcode VARCHAR(80), 
	name VARCHAR(200) NOT NULL, 
	description VARCHAR(2000), 
	category_id UUID, 
	unit VARCHAR(16) NOT NULL, 
	purchase_price NUMERIC(18, 2) DEFAULT '0' NOT NULL, 
	sale_price NUMERIC(18, 2) DEFAULT '0' NOT NULL, 
	minimum_stock NUMERIC(18, 6) DEFAULT '0' NOT NULL, 
	is_active BOOLEAN DEFAULT 'true' NOT NULL, 
	version INTEGER DEFAULT '1' NOT NULL, 
	created_at TIMESTAMP WITH TIME ZONE DEFAULT now() NOT NULL, 
	updated_at TIMESTAMP WITH TIME ZONE DEFAULT now() NOT NULL, 
	CONSTRAINT pk_products PRIMARY KEY (id), 
	CONSTRAINT uq_products_company_id_id UNIQUE (company_id, id), 
	CONSTRAINT uq_products_company_id_sku UNIQUE (company_id, sku), 
	CONSTRAINT uq_products_company_id_barcode UNIQUE (company_id, barcode), 
	CONSTRAINT fk_products_company_id_product_categories FOREIGN KEY(company_id, category_id) REFERENCES product_categories (company_id, id), 
	CONSTRAINT ck_products_nonnegative CHECK (purchase_price>=0 AND sale_price>=0 AND minimum_stock>=0), 
	CONSTRAINT ck_products_unit CHECK (unit IN ('dona','kg','gram','litr','metr','quti','paket')), 
	CONSTRAINT fk_products_company_id_companies FOREIGN KEY(company_id) REFERENCES companies (id)
)

""")
    op.execute("""
CREATE TABLE warehouses (
	id UUID NOT NULL, 
	company_id UUID NOT NULL, 
	branch_id UUID NOT NULL, 
	name VARCHAR(160) NOT NULL, 
	is_active BOOLEAN DEFAULT 'true' NOT NULL, 
	created_at TIMESTAMP WITH TIME ZONE DEFAULT now() NOT NULL, 
	CONSTRAINT pk_warehouses PRIMARY KEY (id), 
	CONSTRAINT uq_warehouses_company_id_id UNIQUE (company_id, id), 
	CONSTRAINT fk_warehouses_company_id_branches FOREIGN KEY(company_id, branch_id) REFERENCES branches (company_id, id), 
	CONSTRAINT fk_warehouses_company_id_companies FOREIGN KEY(company_id) REFERENCES companies (id)
)

""")
    op.execute("""
CREATE TABLE inventory_stocks (
	id UUID NOT NULL, 
	company_id UUID NOT NULL, 
	warehouse_id UUID NOT NULL, 
	product_id UUID NOT NULL, 
	quantity NUMERIC(18, 6) DEFAULT '0' NOT NULL, 
	inventory_value NUMERIC(18, 2) DEFAULT '0' NOT NULL, 
	average_cost NUMERIC(24, 8) DEFAULT '0' NOT NULL, 
	version INTEGER DEFAULT '0' NOT NULL, 
	CONSTRAINT pk_inventory_stocks PRIMARY KEY (id), 
	CONSTRAINT uq_inventory_stocks_company_id_warehouse_id_product_id UNIQUE (company_id, warehouse_id, product_id), 
	CONSTRAINT fk_inventory_stocks_company_id_warehouses FOREIGN KEY(company_id, warehouse_id) REFERENCES warehouses (company_id, id), 
	CONSTRAINT fk_inventory_stocks_company_id_products FOREIGN KEY(company_id, product_id) REFERENCES products (company_id, id), 
	CONSTRAINT ck_inventory_stocks_nonnegative CHECK (quantity>=0 AND inventory_value>=0 AND average_cost>=0), 
	CONSTRAINT ck_inventory_stocks_zero_stock CHECK (quantity<>0 OR (inventory_value=0 AND average_cost=0)), 
	CONSTRAINT fk_inventory_stocks_company_id_companies FOREIGN KEY(company_id) REFERENCES companies (id)
)

""")
    op.execute("""
CREATE TABLE inventory_transactions (
	id UUID NOT NULL, 
	company_id UUID NOT NULL, 
	operation_id UUID NOT NULL, 
	warehouse_id UUID NOT NULL, 
	product_id UUID NOT NULL, 
	type VARCHAR(16) NOT NULL, 
	quantity_delta NUMERIC(18, 6) NOT NULL, 
	value_delta NUMERIC(18, 2) NOT NULL, 
	created_at TIMESTAMP WITH TIME ZONE DEFAULT now() NOT NULL, 
	CONSTRAINT pk_inventory_transactions PRIMARY KEY (id), 
	CONSTRAINT uq_inventory_transactions_company_id_operation_id_wareh_c42f UNIQUE (company_id, operation_id, warehouse_id, product_id), 
	CONSTRAINT fk_inventory_transactions_company_id_business_operations FOREIGN KEY(company_id, operation_id) REFERENCES business_operations (company_id, id), 
	CONSTRAINT fk_inventory_transactions_company_id_warehouses FOREIGN KEY(company_id, warehouse_id) REFERENCES warehouses (company_id, id), 
	CONSTRAINT fk_inventory_transactions_company_id_products FOREIGN KEY(company_id, product_id) REFERENCES products (company_id, id), 
	CONSTRAINT ck_inventory_transactions_quantity CHECK (quantity_delta<>0), 
	CONSTRAINT ck_inventory_transactions_value_sign CHECK ((quantity_delta>0 AND value_delta>=0) OR (quantity_delta<0 AND value_delta<=0)), 
	CONSTRAINT fk_inventory_transactions_company_id_companies FOREIGN KEY(company_id) REFERENCES companies (id)
)

""")
    op.execute(
        """CREATE INDEX ix_inventory_transactions_company_warehouse_product ON inventory_transactions (company_id, warehouse_id, product_id)"""
    )
    op.execute("""
CREATE TABLE stock_documents (
	id UUID NOT NULL, 
	company_id UUID NOT NULL, 
	operation_id UUID NOT NULL, 
	warehouse_id UUID NOT NULL, 
	destination_warehouse_id UUID, 
	type VARCHAR(16) NOT NULL, 
	reason VARCHAR(500) NOT NULL, 
	total_value NUMERIC(18, 2) NOT NULL, 
	created_by UUID NOT NULL, 
	created_at TIMESTAMP WITH TIME ZONE DEFAULT now() NOT NULL, 
	CONSTRAINT pk_stock_documents PRIMARY KEY (id), 
	CONSTRAINT uq_stock_documents_company_id_id UNIQUE (company_id, id), 
	CONSTRAINT uq_stock_documents_company_id_operation_id UNIQUE (company_id, operation_id), 
	CONSTRAINT fk_stock_documents_company_id_business_operations FOREIGN KEY(company_id, operation_id) REFERENCES business_operations (company_id, id), 
	CONSTRAINT fk_stock_documents_company_id_warehouses FOREIGN KEY(company_id, warehouse_id) REFERENCES warehouses (company_id, id), 
	CONSTRAINT fk_stock_documents_destination_warehouse FOREIGN KEY(company_id, destination_warehouse_id) REFERENCES warehouses (company_id, id), 
	CONSTRAINT ck_stock_documents_type CHECK (type IN ('OPENING','RECEIPT','WRITE_OFF','TRANSFER','ADJUSTMENT')), 
	CONSTRAINT ck_stock_documents_destination CHECK ((type='TRANSFER' AND destination_warehouse_id IS NOT NULL AND destination_warehouse_id<>warehouse_id) OR (type<>'TRANSFER' AND destination_warehouse_id IS NULL)), 
	CONSTRAINT ck_stock_documents_value CHECK (total_value>=0), 
	CONSTRAINT fk_stock_documents_company_id_companies FOREIGN KEY(company_id) REFERENCES companies (id), 
	CONSTRAINT fk_stock_documents_created_by_users FOREIGN KEY(created_by) REFERENCES users (id)
)

""")
    op.execute("""
CREATE TABLE idempotency_records (
	id UUID NOT NULL, 
	company_id UUID NOT NULL, 
	actor_id UUID NOT NULL, 
	route VARCHAR(32) NOT NULL, 
	key VARCHAR(128) NOT NULL, 
	request_hash VARCHAR(64) NOT NULL, 
	document_id UUID NOT NULL, 
	created_at TIMESTAMP WITH TIME ZONE DEFAULT now() NOT NULL, 
	CONSTRAINT pk_idempotency_records PRIMARY KEY (id), 
	CONSTRAINT uq_idempotency_records_company_id_actor_id_route_key UNIQUE (company_id, actor_id, route, key), 
	CONSTRAINT fk_idempotency_records_company_id_stock_documents FOREIGN KEY(company_id, document_id) REFERENCES stock_documents (company_id, id), 
	CONSTRAINT fk_idempotency_records_company_id_companies FOREIGN KEY(company_id) REFERENCES companies (id), 
	CONSTRAINT fk_idempotency_records_actor_id_users FOREIGN KEY(actor_id) REFERENCES users (id)
)

""")
    op.execute("""
CREATE TABLE stock_document_items (
	id UUID NOT NULL, 
	company_id UUID NOT NULL, 
	document_id UUID NOT NULL, 
	product_id UUID NOT NULL, 
	quantity NUMERIC(18, 6) NOT NULL, 
	unit_cost NUMERIC(24, 8) NOT NULL, 
	value_amount NUMERIC(18, 2) NOT NULL, 
	quantity_delta NUMERIC(18, 6) NOT NULL, 
	CONSTRAINT pk_stock_document_items PRIMARY KEY (id), 
	CONSTRAINT uq_stock_document_items_company_id_document_id_product_id UNIQUE (company_id, document_id, product_id), 
	CONSTRAINT fk_stock_document_items_company_id_stock_documents FOREIGN KEY(company_id, document_id) REFERENCES stock_documents (company_id, id), 
	CONSTRAINT fk_stock_document_items_company_id_products FOREIGN KEY(company_id, product_id) REFERENCES products (company_id, id), 
	CONSTRAINT ck_stock_document_items_amounts CHECK (quantity>0 AND unit_cost>=0 AND value_amount>=0), 
	CONSTRAINT fk_stock_document_items_company_id_companies FOREIGN KEY(company_id) REFERENCES companies (id)
)

""")
    apply_rls()


def apply_rls() -> None:
    cid = "NULLIF(current_setting('app.company_id', true), '')::uuid"
    for table in [
        "business_operations",
        "product_categories",
        "membership_scopes",
        "products",
        "warehouses",
        "inventory_stocks",
        "inventory_transactions",
        "stock_documents",
        "idempotency_records",
        "stock_document_items",
    ]:
        op.execute(f"ALTER TABLE {table} ENABLE ROW LEVEL SECURITY")
        op.execute(f"ALTER TABLE {table} FORCE ROW LEVEL SECURITY")
        op.execute(
            f"CREATE POLICY tenant_scope ON {table} FOR ALL USING (company_id={cid}) WITH CHECK (company_id={cid})"
        )
    op.execute(
        "GRANT SELECT, INSERT ON business_operations, idempotency_records, inventory_stocks, inventory_transactions, membership_scopes, product_categories, products, stock_document_items, stock_documents, warehouses TO ai_buxgalter_app"
    )
    op.execute(
        "GRANT UPDATE ON products, product_categories, warehouses, inventory_stocks TO ai_buxgalter_app"
    )
    op.execute("GRANT DELETE ON membership_scopes TO ai_buxgalter_app")


def downgrade() -> None:
    op.drop_table("stock_document_items")
    op.drop_table("idempotency_records")
    op.drop_table("stock_documents")
    op.drop_table("inventory_transactions")
    op.drop_table("inventory_stocks")
    op.drop_table("warehouses")
    op.drop_table("products")
    op.drop_table("membership_scopes")
    op.drop_table("product_categories")
    op.drop_table("business_operations")
    op.execute("ALTER TABLE company_memberships DROP CONSTRAINT ck_company_memberships_scope")
    op.execute("ALTER TABLE company_memberships DROP COLUMN scope_mode")
