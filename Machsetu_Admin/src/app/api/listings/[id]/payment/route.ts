import { ensureIndexes, sellRequests } from "@/server/db";
import { fail, ok, readToken } from "@/server/auth";
import { listingPaymentState, startListingPayment } from "@/server/payments";

type Ctx = { params: Promise<{ id: string }> };

/** The seller's own submission, or the response to send instead. */
async function ownRequest(request: Request, ctx: Ctx) {
  const token = readToken(request.headers.get("authorization"));
  if (!token || token.kind !== "user") {
    return { error: fail("Not authorised", 401) };
  }
  const { id } = await ctx.params;
  const found = await (await sellRequests()).findOne(
    { id, userCode: token.sub },
    { projection: { _id: 0 } },
  );
  if (!found) return { error: fail("Listing not found", 404) };
  return { found };
}

/** Where the listing fee stands — checked with Razorpay when a link is open. */
export async function GET(request: Request, ctx: Ctx) {
  await ensureIndexes();
  const { found, error } = await ownRequest(request, ctx);
  if (error) return error;
  return ok({ payment: await listingPaymentState(found) });
}

/**
 * "Pay" on the app's payment step. Test mode settles at once; Razorpay mode
 * returns the payment link to open.
 */
export async function POST(request: Request, ctx: Ctx) {
  await ensureIndexes();
  const { found, error } = await ownRequest(request, ctx);
  if (error) return error;

  try {
    return ok({ payment: await startListingPayment(found) });
  } catch (err) {
    console.error("Listing payment failed", err);
    return fail("We couldn't start the payment right now. Please try again.", 502);
  }
}
