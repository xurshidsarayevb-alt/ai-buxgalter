import {
  test,
  expect,
  type Page,
  type APIRequestContext,
} from "@playwright/test";
import { randomUUID } from "node:crypto";
import { createClient } from "redis";
import { digest, seal, unseal } from "../../src/lib/server/crypto";
import type { Session } from "../../src/lib/server/session";

const origin = process.env.APP_ORIGIN!,
  password = "Synthetic-test-password-42!";

test("localized recovery forms and cross-origin protection", async ({
  page,
  request,
}) => {
  await page.goto("/uz/dashboard");
  await page
    .getByRole("button", { name: "Hisobni tasdiqlash", exact: true })
    .click();
  await expect(
    page.getByRole("heading", { name: "Hisobni tasdiqlash" }),
  ).toBeVisible();
  await page
    .getByRole("textbox", { name: "Email yoki telefon" })
    .fill("absent@example.com");
  await page.getByRole("button", { name: "Kod yuborish", exact: true }).click();
  await expect(
    page.getByText("Kod yuborish xizmati vaqtincha mavjud emas."),
  ).toBeVisible();
  await page.getByRole("button", { name: "Kirishga qaytish" }).click();
  await page.getByRole("button", { name: "Parolni unutdingizmi?" }).click();
  await expect(
    page.getByRole("heading", { name: "Parolni tiklash" }),
  ).toBeVisible();
  await page.goto("/ru/dashboard");
  await page.getByRole("button", { name: "Забыли пароль?" }).click();
  await expect(
    page.getByRole("heading", { name: "Восстановление пароля" }),
  ).toBeVisible();
  expect(
    (
      await request.post("/api/auth/recovery/request", {
        headers: { Origin: "https://other.example" },
        data: { identifier: "absent@example.com", purpose: "RESET" },
      })
    ).status(),
  ).toBe(403);
  expect(
    (
      await request.post("/api/auth/recovery/logout", {
        headers: { Origin: origin },
        data: {},
      })
    ).status(),
  ).toBe(404);
});
type Account = {
  csrf: string;
  user: { id: string };
  email: string;
  company?: string;
};
async function account(request: APIRequestContext): Promise<Account> {
  const email = "web-" + randomUUID() + "@example.com";
  let r = await request.post("/api/auth/register", {
    headers: { Origin: origin },
    data: { name: "Web Test", email, password },
  });
  expect(r.status()).toBe(201);
  const user = (await r.json()).data;
  r = await request.post("/api/auth/login", {
    headers: { Origin: origin },
    data: { identifier: email, password },
  });
  expect(r.status()).toBe(200);
  const data = (await r.json()).data;
  expect(data.access_token).toBeUndefined();
  expect(data.refresh_token).toBeUndefined();
  return { email, user, csrf: data.csrf };
}
async function call(
  request: APIRequestContext,
  a: Account,
  path: string,
  body?: unknown,
  method = body === undefined ? "GET" : "POST",
) {
  const r = await request.fetch("/api/backend" + path, {
    method,
    headers: {
      Origin: origin,
      "X-CSRF-Token": a.csrf,
      ...(a.company ? { "X-Company-ID": a.company } : {}),
      ...(method === "POST" ? { "Idempotency-Key": randomUUID() } : {}),
    },
    ...(body === undefined ? {} : { data: body }),
  });
  expect(r.status(), path + " " + (r.ok() ? "" : await r.text())).toBeLessThan(
    300,
  );
  return (await r.json()).data;
}
async function seed(request: APIRequestContext) {
  const a = await account(request);
  const company = await call(request, a, "/companies", {
    name: "Web Company " + randomUUID().slice(0, 6),
  });
  a.company = company.id;
  const branch = await call(request, a, "/branches", { name: "Markaz" }),
    warehouse = await call(request, a, "/warehouses", {
      name: "Asosiy ombor",
      branch_id: branch.id,
    }),
    product = await call(request, a, "/products", {
      sku: "SKU-1",
      name: "Qalam",
      sale_price: "25.00",
      purchase_price: "10.00",
    }),
    cash = await call(request, a, "/financial-accounts", {
      name: "Kassa",
      type: "CASH",
      branch_id: branch.id,
    }),
    customer = await call(request, a, "/customers", { name: "Ali" });
  await call(request, a, "/inventory/openings", {
    warehouse_id: warehouse.id,
    reason: "Test",
    items: [{ product_id: product.id, quantity: "10", unit_cost: "10" }],
  });
  return { a, company, branch, warehouse, product, cash, customer };
}
async function go(page: Page, section: string, locale = "uz") {
  await page.goto("/" + locale + "/" + section);
  await expect(page.locator("#main")).toBeVisible();
  await expect(page.locator("#main .loading")).toHaveCount(0);
}
async function saveDialog(page: Page) {
  await page
    .getByRole("dialog")
    .getByRole("button", { name: "Saqlash", exact: true })
    .click();
  await expect(page.getByRole("dialog")).toHaveCount(0);
}
async function confirmDialog(page: Page) {
  const d = page.getByRole("dialog");
  await d.getByRole("button", { name: "Tekshirish", exact: true }).click();
  await d.getByRole("checkbox").check();
  await d.getByRole("button", { name: "Tasdiqlash", exact: true }).click();
  await expect(page.getByRole("dialog")).toHaveCount(0);
}

test("UI registration, setup, sale timeout recovery, debt payment and report", async ({
  page,
  context,
}) => {
  test.setTimeout(180000);
  const errors: string[] = [];
  page.on("pageerror", (e) => errors.push(e.message));
  page.on("dialog", (dialog) => dialog.accept());
  await page.goto("/uz/dashboard");
  await page.getByRole("button", { name: "Hisob ochish", exact: true }).click();
  const email = "ui-" + randomUUID() + "@example.com";
  await page.getByLabel("Ismingiz").fill("UI Owner");
  await page.getByLabel("Email yoki telefon").fill(email);
  await page.getByLabel("Parol", { exact: true }).fill(password);
  await page.getByRole("button", { name: "Hisob ochish", exact: true }).click();
  await expect(
    page.getByRole("heading", { name: "Kirish", exact: true }),
  ).toBeVisible();
  await page.getByLabel("Email yoki telefon").fill(email);
  await page.getByLabel("Parol", { exact: true }).fill(password);
  await page.getByRole("button", { name: "Kirish", exact: true }).click();
  await page
    .getByRole("button", { name: "Kompaniya yaratish", exact: true })
    .click();
  await page.getByRole("dialog").getByLabel("Nomi").fill("Sinov do‘koni");
  await saveDialog(page);
  await go(page, "settings");
  await page.getByRole("tab", { name: "Filiallar", exact: true }).click();
  await page.getByRole("button", { name: "Qo‘shish", exact: true }).click();
  await page.getByRole("dialog").getByLabel("Nomi").fill("Markaz");
  await saveDialog(page);
  await go(page, "inventory");
  await page.getByRole("tab", { name: "Omborlar", exact: true }).click();
  await page.getByRole("button", { name: "Qo‘shish", exact: true }).click();
  await page.getByRole("dialog").getByLabel("Nomi").fill("Asosiy ombor");
  await page
    .getByRole("dialog")
    .getByLabel("Filial")
    .selectOption({ label: "Markaz" });
  await saveDialog(page);
  await go(page, "products");
  await page.getByRole("button", { name: "Qo‘shish", exact: true }).click();
  let d = page.getByRole("dialog");
  await d.getByLabel("Artikul").fill("PEN-01");
  await d.getByLabel("Nomi").fill("Qalam");
  await d.getByLabel("Sotuv narxi").fill("25");
  await d.getByLabel("Xarid narxi").fill("10");
  await saveDialog(page);
  await go(page, "inventory");
  await page
    .getByRole("button", { name: "Boshlang‘ich qoldiq", exact: true })
    .click();
  d = page.getByRole("dialog");
  await d
    .getByLabel("Ombor", { exact: false })
    .selectOption({ label: "Asosiy ombor" });
  await d
    .getByLabel("Mahsulot", { exact: false })
    .selectOption({ label: "Qalam" });
  await d.getByLabel("Miqdor").fill("10");
  await d.getByLabel("Birlik tannarxi").fill("10");
  await d.getByLabel("Sabab").fill("Dastlabki qoldiq");
  await confirmDialog(page);
  await go(page, "finance");
  await page.getByRole("button", { name: "Qo‘shish", exact: true }).click();
  d = page.getByRole("dialog");
  await d.getByLabel("Nomi").fill("Kassa");
  await d.getByLabel("Filial").selectOption({ label: "Markaz" });
  await saveDialog(page);
  await go(page, "customers");
  await page.getByRole("button", { name: "Qo‘shish", exact: true }).click();
  await page.getByRole("dialog").getByLabel("Nomi").fill("Ali");
  await saveDialog(page);
  const session = (await (await page.request.get("/api/auth/session")).json())
    .data;
  const a: Account = { email, user: session.user, csrf: session.csrf };
  a.company = (await call(page.request, a, "/companies"))[0].id;
  await go(page, "sales");
  await page.getByRole("button", { name: "Yangi savdo", exact: true }).click();
  d = page.getByRole("dialog");
  await d.getByLabel("Ombor").selectOption({ label: "Asosiy ombor" });
  await d.getByLabel("Mijoz").selectOption({ label: "Ali" });
  await d
    .getByRole("button", { name: "Mahsulot qo‘shish", exact: true })
    .click();
  await d
    .getByLabel("Mahsulot", { exact: true })
    .selectOption({ label: "Qalam · PEN-01" });
  await d.getByLabel("Miqdor", { exact: true }).fill("2");
  await d.getByRole("button", { name: "To‘lov qo‘shish", exact: true }).click();
  await d.getByLabel("Hisob", { exact: true }).selectOption({ label: "Kassa" });
  await d.getByLabel("Summa", { exact: true }).fill("20");
  await d.getByRole("button", { name: "Tekshirish", exact: true }).click();
  expect(await call(page.request, a, "/sales")).toHaveLength(0);
  const keys: string[] = [];
  let lost = false;
  await page.route("**/api/backend/sales", async (route) => {
    if (route.request().method() !== "POST") return route.continue();
    keys.push(route.request().headers()["idempotency-key"]);
    if (!lost) {
      lost = true;
      const response = await route.fetch();
      expect(response.status()).toBe(201);
      await route.abort("connectionfailed");
    } else await route.continue();
  });
  await d.getByRole("checkbox").check();
  await d.getByRole("button", { name: "Tasdiqlash", exact: true }).click();
  await expect(
    page.getByRole("button", {
      name: "Kutilayotgan amalni tekshirish",
      exact: true,
    }),
  ).toBeVisible();
  expect(await call(page.request, a, "/sales")).toHaveLength(1);
  await page.reload();
  await page
    .getByRole("button", {
      name: "Kutilayotgan amalni tekshirish",
      exact: true,
    })
    .click();
  await page
    .getByRole("dialog")
    .getByRole("button", { name: "Qayta urinish", exact: true })
    .click();
  await expect(page.getByRole("dialog")).toHaveCount(0);
  expect(keys).toHaveLength(2);
  expect(keys[0]).toBe(keys[1]);
  expect(await call(page.request, a, "/sales")).toHaveLength(1);
  await go(page, "debts");
  await page
    .getByRole("row")
    .filter({ hasText: "Ali" })
    .getByRole("button", { name: "Tekshirish", exact: true })
    .click();
  await page
    .getByRole("dialog")
    .getByRole("button", { name: "To‘lovni yozish", exact: true })
    .click();
  d = page.getByRole("dialog");
  await d.getByLabel("Hisob").selectOption({ label: "Kassa" });
  await d.getByLabel("Sabab").fill("Qarz yopildi");
  await confirmDialog(page);
  const debts = await call(page.request, a, "/debts");
  expect(debts[0].remaining_amount).toBe("0.00");
  expect(
    (await call(page.request, a, "/financial-accounts"))[0].current_balance,
  ).toBe("50.00");
  await go(page, "reports");
  const download = page.waitForEvent("download");
  await page.getByRole("button", { name: "Excel", exact: true }).click();
  expect((await download).suggestedFilename()).toMatch(/sales.*xlsx$/);
  expect((await call(page.request, a, "/reports/sales")).summary.revenue).toBe(
    "50.00",
  );
  const cookies = await context.cookies();
  expect(cookies.find((c) => c.name === "bux_session")?.httpOnly).toBe(true);
  expect(await page.evaluate(() => localStorage.length)).toBe(0);
  expect(errors).toEqual([]);
});

test("CSRF, proxy allowlist, company boundary and viewer UI", async ({
  page,
  browser,
}) => {
  const s = await seed(page.request);
  let r = await page.request.post("/api/backend/products", {
    headers: { "X-Company-ID": s.a.company! },
    data: { name: "Bad", sku: "BAD" },
  });
  expect(r.status()).toBe(403);
  r = await page.request.post("/api/backend/products", {
    headers: {
      Origin: "https://evil.example",
      "X-CSRF-Token": s.a.csrf,
      "X-Company-ID": s.a.company!,
    },
    data: { name: "Bad", sku: "BAD" },
  });
  expect(r.status()).toBe(403);
  expect(
    (
      await page.request.post("/api/backend/auth/refresh", {
        headers: { Origin: origin },
        data: { refresh_token: "anything" },
      })
    ).status(),
  ).toBe(404);
  const otherContext = await browser.newContext({ baseURL: origin });
  const other = await account(otherContext.request);
  await call(page.request, s.a, "/memberships", {
    user_id: other.user.id,
    role: "VIEWER",
  });
  const memberships = await call(page.request, s.a, "/memberships");
  const member = memberships.find(
    (m: { user_id: string }) => m.user_id === other.user.id,
  );
  await call(
    page.request,
    s.a,
    "/memberships/" + member.id + "/scope",
    { scope_mode: "ALL", branch_ids: [] },
    "PATCH",
  );
  other.company = s.a.company;
  const otherPage = await otherContext.newPage();
  await go(otherPage, "products");
  await expect(
    otherPage.getByRole("button", { name: "Qo‘shish", exact: true }),
  ).toHaveCount(0);
  await expect(
    otherPage.getByRole("columnheader", { name: "Xarid narxi", exact: true }),
  ).toHaveCount(0);
  const products = await call(otherContext.request, other, "/products");
  expect(products[0].purchase_price).toBeUndefined();
  r = await otherContext.request.post("/api/backend/products", {
    headers: {
      Origin: origin,
      "X-CSRF-Token": other.csrf,
      "X-Company-ID": other.company!,
    },
    data: { name: "Bad", sku: "BAD" },
  });
  expect(r.status()).toBe(403);
  const foreign = await call(page.request, s.a, "/companies", {
    name: "Other Tenant",
  });
  expect(
    (
      await otherContext.request.get("/api/backend/products", {
        headers: { "X-Company-ID": foreign.id },
      })
    ).status(),
  ).toBe(404);
  await otherContext.close();
});

test("concurrent access refresh rotates the server-held family once", async ({
  page,
  context,
}) => {
  const s = await seed(page.request),
    cookie = (await context.cookies()).find((c) => c.name === "bux_session")!,
    key = "bux-web:session:" + digest(cookie.value),
    redis = createClient({ url: process.env.WEB_REDIS_URL });
  await redis.connect();
  try {
    const encryptionKey = Buffer.from(process.env.BFF_SESSION_KEY!, "hex"),
      session = unseal<Session>((await redis.get(key))!, encryptionKey, key);
    await redis.set(
      key,
      seal({ ...session, accessExpiresAt: 0 }, encryptionKey, key),
      { KEEPTTL: true },
    );
    const responses = await Promise.all(
      Array.from({ length: 12 }, () =>
        page.request.get("/api/backend/products", {
          headers: { "X-Company-ID": s.a.company! },
        }),
      ),
    );
    expect(responses.map((r) => r.status())).toEqual(Array(12).fill(200));
    const fresh = unseal<Session>((await redis.get(key))!, encryptionKey, key);
    expect(fresh.refresh !== session.refresh).toBe(true);
    expect(fresh.csrf === session.csrf).toBe(true);
    expect((await page.request.get("/api/auth/session")).status()).toBe(200);
  } finally {
    await redis.close();
  }
});

test("AI proposals and actual OCR require a separate financial confirmation", async ({
  page,
}) => {
  const s = await seed(page.request);
  await call(
    page.request,
    s.a,
    "/financial-accounts/" + s.cash.id + "/opening",
    { amount: "100", reason: "Test" },
  );
  await go(page, "ai");
  await page
    .getByLabel("Savolingizni yozing")
    .fill("Ali akaga 2 million qarz yoz");
  await page.getByRole("button", { name: "Yuborish", exact: true }).click();
  await expect(
    page.getByRole("button", { name: "Tasdiqlash", exact: true }),
  ).toBeVisible();
  expect(await call(page.request, s.a, "/debts")).toHaveLength(0);
  await page.getByRole("checkbox").check();
  await page.getByRole("button", { name: "Tasdiqlash", exact: true }).click();
  await expect(page.getByText("Amal bajarildi", { exact: true })).toBeVisible();
  expect((await call(page.request, s.a, "/debts"))[0].original_amount).toBe(
    "2000000.00",
  );
  await go(page, "documents");
  await page.getByLabel("Filial").selectOption({ label: "Markaz" });
  await page
    .locator('input[type="file"]')
    .setInputFiles("tests/fixtures/receipt.png");
  await page.getByRole("button", { name: "Rasm yuklash", exact: true }).click();
  let d = page.getByRole("dialog");
  await expect(
    d.getByRole("button", { name: "Xarajatni tekshirish", exact: true }),
  ).toBeVisible();
  expect(await call(page.request, s.a, "/expenses")).toHaveLength(0);
  await d
    .getByRole("button", { name: "Xarajatni tekshirish", exact: true })
    .click();
  d = page.getByRole("dialog");
  await d
    .getByRole("button", { name: "Standart toifalarni qo‘shish", exact: true })
    .click();
  await d.getByLabel("Kategoriya").selectOption({ index: 1 });
  await expect(d.getByLabel("Summa", { exact: false }).first()).toHaveValue(
    "20.00",
  );
  await d.getByLabel("To‘langan").fill("20");
  await d.getByLabel("To‘lov hisobi").selectOption({ label: "Kassa" });
  await d.getByRole("button", { name: "Saqlash", exact: true }).click();
  d = page.getByRole("dialog");
  await expect(
    d.getByRole("button", { name: "Tasdiqlash", exact: true }),
  ).toBeVisible();
  expect(await call(page.request, s.a, "/expenses")).toHaveLength(0);
  await d.getByRole("checkbox").check();
  await d.getByRole("button", { name: "Tasdiqlash", exact: true }).click();
  await expect(d.getByText("Amal bajarildi", { exact: true })).toBeVisible();
  expect((await call(page.request, s.a, "/expenses"))[0].amount).toBe("20.00");
});

test("every workspace page renders in both languages and at phone width", async ({
  page,
}, info) => {
  await seed(page.request);
  const errors: string[] = [];
  page.on("pageerror", (e) => errors.push(e.message));
  for (const section of [
    "dashboard",
    "sales",
    "products",
    "inventory",
    "finance",
    "debts",
    "customers",
    "reports",
    "ai",
    "documents",
    "settings",
  ]) {
    await go(page, section);
    await expect(page.locator("#main").getByRole("alert")).toHaveCount(0);
  }
  await go(page, "dashboard");
  await page.screenshot({
    path: info.outputPath("desktop.png"),
    fullPage: true,
  });
  await page.setViewportSize({ width: 390, height: 844 });
  await go(page, "dashboard", "ru");
  await expect(
    page.getByRole("heading", { name: "Обзор", exact: true }),
  ).toBeVisible();
  await expect(page.locator(".bottom-nav")).toBeVisible();
  expect(
    await page.evaluate(
      () => document.documentElement.scrollWidth <= innerWidth,
    ),
  ).toBe(true);
  await page.screenshot({
    path: info.outputPath("mobile-ru.png"),
    fullPage: true,
  });
  await page.getByRole("button", { name: "Меню", exact: true }).last().click();
  await expect(page.locator(".sidebar")).toHaveClass(/open/);
  expect(errors).toEqual([]);
});
