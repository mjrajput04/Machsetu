import {
  ensureIndexes,
  marketplaceSettings,
  products,
  sellRequests,
  users,
} from "@/server/db";
import { fail, ok, readToken } from "@/server/auth";

type Ctx = { params: Promise<{ id: string }> };

const text = (value: unknown) => String(value ?? "").trim();

/**
 * How to reach the seller of a listing, so a buyer can deal with them
 * directly. Signed-in buyers only — this is a person's phone and address.
 *
 * Filled from the registration form; anything left blank there falls back
 * to the seller's own account. Machines the desk listed itself, with no
 * seller behind them, show MachSetu's support contact.
 */
export async function GET(request: Request, ctx: Ctx) {
  await ensureIndexes();
  const token = readToken(request.headers.get("authorization"));
  if (!token || token.kind !== "user") {
    return fail("Sign in to see the seller's contact details", 401);
  }

  const { id } = await ctx.params;
  const product = await (await products()).findOne({ id });
  if (!product) return fail("Listing not found", 404);

  const form = (product.sellerInfo ?? {}) as Record<string, unknown>;

  // Older listings predate `sellerCode`; their submission still knows.
  let code = text(product.sellerCode);
  if (!code) {
    const origin = await (await sellRequests()).findOne(
      { publishedProductId: id },
      { projection: { userCode: 1 } },
    );
    code = text(origin?.userCode);
  }
  const account = code ? await (await users()).findOne({ code }) : null;

  const pick = (formKey: string, accountValue: unknown) =>
    text(form[formKey]) || text(accountValue);

  const seller = {
    name: pick("name", account?.name),
    company: pick("company", account?.company) || text(product.seller),
    mobile: pick("mobile", account?.phone),
    whatsapp: text(form.whatsapp) || pick("mobile", account?.phone),
    email: pick("email", account?.email),
    gstNumber: pick("gstNumber", account?.gstin),
    address: pick("address", account?.address),
    city: pick("city", account?.city),
    state: pick("state", account?.state),
    pincode: pick("pincode", account?.zip),
  };

  if (!seller.mobile && !seller.email) {
    const { support } = await marketplaceSettings();
    return ok({
      seller: {
        ...seller,
        name: seller.name || "MachSetu Sourcing Desk",
        company: seller.company || "MachSetu",
        mobile: support.phone,
        whatsapp: support.phone,
        email: support.email,
      },
      viaMachSetu: true,
    });
  }

  return ok({ seller, viaMachSetu: false });
}
