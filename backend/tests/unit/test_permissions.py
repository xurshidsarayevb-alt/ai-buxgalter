import pytest

from app.core.errors import AppError
from app.core.permissions import Role, require_permission


@pytest.mark.parametrize("permission", ["sales.create", "customers.write"])
def test_cashier_write_permissions_do_not_leak_to_viewer(permission):
    require_permission(Role.CASHIER, permission)

    with pytest.raises(AppError) as error:
        require_permission(Role.VIEWER, permission)

    assert error.value.status_code == 403
    assert error.value.code == "FORBIDDEN"
    for read in ("sales.read", "customers.read", "cash.read", "debts.read"):
        require_permission(Role.VIEWER, read)
