import { test, expect } from "@playwright/test";
import { fixture, ids, login, mockApi, session } from "./support";

const admin = session(["list-members", "view-member", "manage-members"]);

test.beforeEach(async ({ page }) => {
  await login(page);
});

test("member list opens the member detail", async ({ page }) => {
  await mockApi(page, {
    "GET /session/current": admin,
    "GET /stats/members/basic": fixture("stats_members"),
    "GET /members/new": [fixture("member_summary")],
    [`GET /members/${ids.member}`]: fixture("member_detail"),
  });

  await page.goto("/members");
  await expect(page.getByText("Nováková")).toBeVisible();

  await page.locator(`a[href="/members/${ids.member}"]`).click();
  await expect(page).toHaveURL(`/members/${ids.member}`);
  await expect(page.getByText("jana@example.com").first()).toBeVisible();
  await expect(page.getByText("Ulice 1")).toBeVisible();
});

test("adding a note to a member sends it to Orca", async ({ page }) => {
  const api = await mockApi(page, {
    "GET /session/current": admin,
    "GET /stats/members/basic": fixture("stats_members"),
    "GET /members/new": [fixture("member_summary")],
    [`PATCH /members/${ids.member}/note`]: { ...fixture("member_detail"), note: "Prefers email" },
  });

  await page.goto("/members");
  await page.getByText("Add note").click();
  await page.getByLabel("Note").fill("Prefers email");
  await page.getByRole("button", { name: "Update note" }).click();

  await expect(page.getByRole("button", { name: "Update note" })).toBeHidden();
  const patch = api.calls.find((c) => c.method === "PATCH");
  expect(patch).toEqual({
    method: "PATCH",
    path: `/members/${ids.member}/note`,
    body: { note: "Prefers email" },
  });
});

test("payments tab shows the member's payments from the bank API", async ({ page }) => {
  await mockApi(page, {
    "GET /session/current": session(["list-members", "view-member"], ["payment-history"]),
    [`GET /members/${ids.member}`]: fixture("member_detail"),
    "GET /payments/42/history": [fixture("payment_transaction")],
  });

  await page.goto(`/members/${ids.member}`);
  await page.getByRole("button", { name: "Payments", exact: true }).click();
  // The transaction covers April and May 2026: May shows the amount, April points to it.
  // The history is rendered twice (per-year tables and a grid); CSS hides one by screen width.
  await expect(page.getByText("Paid in May 2026").filter({ visible: true })).toBeVisible();
  await expect(page.getByText("150.00 CZK").filter({ visible: true })).toBeVisible();
});

test("QR Codes tab shows the missing-dues QR Platba code and downloads the PNG", async ({ page }) => {
  await mockApi(page, {
    "GET /session/current": session(["list-members", "view-member"], ["payment-history"]),
    [`GET /members/${ids.member}`]: fixture("member_detail"),
    "GET /payments/42/history": [],
    "GET /payments/42/qr": fixture("payment_qr"),
  });

  await page.goto(`/members/${ids.member}`);
  await page.getByRole("button", { name: "QR Codes", exact: true }).click();
  await expect(page.getByText("QR Platba: Missing dues")).toBeVisible();

  await expect(page.getByText("Amount: 1200.00 CZK")).toBeVisible();

  const download = page.waitForEvent("download");
  await page.getByRole("button", { name: "Download PNG" }).click();
  expect((await download).suggestedFilename()).toMatch(/^qr-42-missing-dues-\d{4}-\d{2}-\d{2}\.png$/);
});

test("QR Codes tab says so when the member owes nothing", async ({ page }) => {
  await mockApi(page, {
    "GET /session/current": session(["list-members", "view-member"], ["payment-history"]),
    [`GET /members/${ids.member}`]: fixture("member_detail"),
    "GET /payments/42/history": [],
  });
  // Registered later, so it wins over mockApi: the bank API's "nothing to pay".
  await page.route("**/api/payments/42/qr?type=missing-dues", (route) =>
    route.fulfill({ status: 204 }),
  );

  await page.goto(`/members/${ids.member}`);
  await page.getByRole("button", { name: "QR Codes", exact: true }).click();
  await expect(page.getByText("No missing dues to pay.")).toBeVisible();
  await expect(page.getByText("QR Platba: Missing dues")).toHaveCount(0);
});

test("filter narrows the member list by number or name", async ({ page }) => {
  const petr = {
    ...fixture("member_summary"),
    id: "00000000-0000-4000-8000-000000000003",
    member_number: 7,
    first_name: "Petr",
    last_name: "Král",
  };
  await mockApi(page, {
    "GET /session/current": admin,
    "GET /stats/members/basic": fixture("stats_members"),
    "GET /members/new": [fixture("member_summary"), petr],
  });

  await page.goto("/members");
  const filter = page.getByRole("searchbox", { name: "Filter by member number or name" });
  await expect(page.getByText("Nováková")).toBeVisible();
  await expect(page.getByText("Král")).toBeVisible();

  // Diacritics and case are ignored.
  await filter.fill("kral");
  await expect(page.getByText("Král")).toBeVisible();
  await expect(page.getByText("Nováková")).toBeHidden();

  // A number typed zero-padded, as the table shows it.
  await filter.fill("0000042");
  await expect(page.getByText("Nováková")).toBeVisible();
  await expect(page.getByText("Král")).toBeHidden();

  await filter.fill("nobody");
  await expect(page.getByText("No matching member found")).toBeVisible();

  await filter.fill("");
  await expect(page.getByText("Nováková")).toBeVisible();
  await expect(page.getByText("Král")).toBeVisible();
});
