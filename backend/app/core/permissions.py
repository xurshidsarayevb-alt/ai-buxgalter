from enum import StrEnum

from app.core.errors import AppError


class Role(StrEnum):
    OWNER = "OWNER"
    DIRECTOR = "DIRECTOR"
    ACCOUNTANT = "ACCOUNTANT"
    MANAGER = "MANAGER"
    CASHIER = "CASHIER"
    WAREHOUSE_MANAGER = "WAREHOUSE_MANAGER"
    VIEWER = "VIEWER"


# Role grants must be immutable: CASHIER and VIEWER share the base reads, and
# adding permissions to one role must never mutate the other role's grants.
READ = frozenset(
    {"company.read", "branches.read", "products.read", "warehouses.read", "inventory.read"}
)
STOCK_WRITES = {
    "inventory.opening",
    "inventory.receipt",
    "inventory.write_off",
    "inventory.transfer",
    "inventory.adjustment",
}
CATALOG_WRITES = {"products.write", "warehouses.write"}
PERMISSIONS: dict[Role, frozenset[str]] = {
    Role.OWNER: READ
    | {
        "company.write",
        "branches.write",
        "members.read",
        "members.manage",
        "audit.read",
        "inventory.cost.read",
    }
    | STOCK_WRITES
    | CATALOG_WRITES,
    Role.DIRECTOR: READ | {"members.read", "audit.read", "inventory.cost.read"},
    Role.ACCOUNTANT: READ | {"audit.read", "inventory.cost.read"} | STOCK_WRITES,
    Role.MANAGER: READ
    | {"branches.write", "inventory.write_off", "inventory.transfer"}
    | CATALOG_WRITES,
    Role.CASHIER: READ,
    Role.WAREHOUSE_MANAGER: READ | {"inventory.write_off", "inventory.transfer"},
    Role.VIEWER: READ,
}


def require_permission(role: str, permission: str) -> None:
    if permission not in PERMISSIONS.get(role, set()):
        raise AppError("FORBIDDEN", "Bu amal uchun ruxsat yo‘q", 403)


def can_read_cost(ctx):
    return "inventory.cost.read" in PERMISSIONS[ctx.membership.role]


COMMERCIAL_READ = {"sales.read", "cash.read", "customers.read", "debts.read"}
COMMERCIAL_WRITE = {"sales.create", "customers.write"}
for role in (Role.OWNER, Role.DIRECTOR, Role.ACCOUNTANT, Role.MANAGER, Role.CASHIER, Role.VIEWER):
    PERMISSIONS[role] |= COMMERCIAL_READ
for role in (Role.OWNER, Role.ACCOUNTANT, Role.MANAGER, Role.CASHIER):
    PERMISSIONS[role] |= COMMERCIAL_WRITE
for role in (Role.OWNER, Role.ACCOUNTANT, Role.MANAGER):
    PERMISSIONS[role] |= {"sales.price_override", "sales.discount"}
for role in (Role.OWNER, Role.ACCOUNTANT):
    PERMISSIONS[role] |= {"cash.opening", "cash.transfer"}
for role in (Role.OWNER, Role.DIRECTOR, Role.ACCOUNTANT, Role.MANAGER):
    PERMISSIONS[role] |= {"customers.private.read"}
PERMISSIONS[Role.OWNER] |= {"cash.manage"}

for role in (Role.OWNER, Role.DIRECTOR, Role.ACCOUNTANT, Role.MANAGER, Role.VIEWER):
    PERMISSIONS[role] |= {"expenses.read", "suppliers.read"}
for role in (Role.OWNER, Role.ACCOUNTANT, Role.MANAGER):
    PERMISSIONS[role] |= {"suppliers.write"}
for role in (Role.OWNER, Role.ACCOUNTANT):
    PERMISSIONS[role] |= {"expenses.write", "debts.opening", "debts.pay", "debts.reverse"}
for role in (Role.OWNER, Role.ACCOUNTANT, Role.CASHIER):
    PERMISSIONS[role] |= {"debts.collect"}

for role in (Role.OWNER, Role.DIRECTOR, Role.ACCOUNTANT, Role.MANAGER, Role.VIEWER):
    PERMISSIONS[role] |= {"reports.read"}
for role in (Role.OWNER, Role.DIRECTOR, Role.ACCOUNTANT):
    PERMISSIONS[role] |= {"reports.profit"}

for role in (Role.OWNER, Role.DIRECTOR, Role.ACCOUNTANT, Role.MANAGER, Role.VIEWER):
    PERMISSIONS[role] |= {"ai.read"}
for role in (Role.OWNER, Role.ACCOUNTANT):
    PERMISSIONS[role] |= {"ai.propose"}

for role in (Role.OWNER, Role.DIRECTOR, Role.ACCOUNTANT):
    PERMISSIONS[role] |= {"documents.read"}
for role in (Role.OWNER, Role.ACCOUNTANT):
    PERMISSIONS[role] |= {"documents.write"}
