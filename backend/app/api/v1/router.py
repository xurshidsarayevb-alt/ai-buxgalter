from fastapi import APIRouter

from app.api.v1.health import router as health_router
from app.modules.ai.router import router as ai_router
from app.modules.auth.router import router as auth_router
from app.modules.cash.router import router as cash_router
from app.modules.companies.router import router as companies_router
from app.modules.customers.router import router as customers_router
from app.modules.debts.router import router as debts_router
from app.modules.documents.router import router as documents_router
from app.modules.expenses.router import router as expenses_router
from app.modules.inventory.router import router as inventory_router
from app.modules.products.router import router as products_router
from app.modules.reports.router import router as reports_router
from app.modules.sales.router import router as sales_router
from app.modules.suppliers.router import router as suppliers_router
from app.modules.sync.router import router as sync_router

router = APIRouter(prefix="/api/v1")
router.include_router(health_router)
router.include_router(auth_router)
router.include_router(companies_router)
router.include_router(products_router)
router.include_router(inventory_router)
router.include_router(customers_router)
router.include_router(cash_router)
router.include_router(sales_router)
router.include_router(debts_router)
router.include_router(expenses_router)
router.include_router(suppliers_router)
router.include_router(reports_router)

router.include_router(ai_router)

router.include_router(documents_router)

router.include_router(sync_router)
