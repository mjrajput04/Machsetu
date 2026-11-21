import { marketplaceSettings, sellRequests, type SettingsDoc } from "./db";
import { notify } from "./notify";

/**
 * Listing fees: what a seller pays per machine before the desk reviews it.
 *
 * Two modes, picked by Settings → Payments in the console:
 * - "razorpay" once both API keys are saved. The seller pays on a Razorpay
 *   payment link, and the server asks Razorpay whether it has been paid.
 * - "test" until then. The app shows the same payment step, and "Pay"
 *   always succeeds without any money changing hands.
 */
export type PaymentMode = "test" | "razorpay";

/** Kept on each seller submission as `payment`. */
export interface ListingPayment {
  status: "Pending" | "Paid" | "Not required";
  /** Whole rupees, fixed when the machine was submitted. */
  amount: number;
  mode: PaymentMode | null;
  method?: "test" | "razorpay" | "manual";
  /** Razorpay payment id, or a note for manual and test payments. */
  reference?: string;
  linkId?: string;
  linkUrl?: string;
  paidAt?: Date;
}

export function paymentMode(config: SettingsDoc): PaymentMode {
  const { keyId, keySecret } = config.razorpay ?? { keyId: "", keySecret: "" };
  return keyId.trim() && keySecret.trim() ? "razorpay" : "test";
}

/** The payment a new submission starts with. */
export function newListingPayment(config: SettingsDoc): ListingPayment {
  const fee = config.listingFee ?? { enabled: false, amount: 0 };
  const amount = Math.round(Number(fee.amount) || 0);
  if (!fee.enabled || amount <= 0) {
    return { status: "Not required", amount: 0, mode: null };
  }
  return { status: "Pending", amount, mode: paymentMode(config) };
}

/* -------------------------------------------------------------- razorpay -- */

const RAZORPAY = "https://api.razorpay.com/v1";

function authHeader(keyId: string, keySecret: string): string {
  return `Basic ${Buffer.from(`${keyId}:${keySecret}`).toString("base64")}`;
}

/**
 * Checks a key pair against Razorpay. Returns null when they work, or the
 * message to show in the console.
 */
export async function verifyRazorpayKeys(
  keyId: string,
  keySecret: string,
): Promise<string | null> {
  try {
    const response = await fetch(`${RAZORPAY}/payment_links?count=1`, {
      headers: { authorization: authHeader(keyId, keySecret) },
      signal: AbortSignal.timeout(15_000),
    });
    if (response.status === 401) {
      return "Razorpay rejected these keys. Check the Key ID and Key Secret.";
    }
    if (!response.ok) {
      return `Razorpay answered ${response.status} while checking the keys.`;
    }
    return null;
  } catch {
    return "Could not reach Razorpay to check the keys. Try again.";
  }
}

interface RazorpayLink {
  id: string;
  short_url: string;
  status: "created" | "partially_paid" | "expired" | "cancelled" | "paid";
  payments?: { payment_id: string; status: string }[] | null;
}

async function razorpay<T>(
  config: SettingsDoc,
  path: string,
  init: RequestInit = {},
): Promise<T> {
  const response = await fetch(`${RAZORPAY}${path}`, {
    ...init,
    headers: {
      authorization: authHeader(config.razorpay.keyId, config.razorpay.keySecret),
      "content-type": "application/json",
    },
    signal: AbortSignal.timeout(20_000),
  });
  const body = (await response.json().catch(() => ({}))) as T & {
    error?: { description?: string };
  };
  if (!response.ok) {
    throw new Error(body.error?.description ?? `Razorpay answered ${response.status}`);
  }
  return body;
}

/** Opens a Razorpay payment link for one submission's listing fee. */
async function createPaymentLink(
  config: SettingsDoc,
  request: Record<string, unknown>,
  payment: ListingPayment,
): Promise<RazorpayLink> {
  const seller = (request.sellerInfo ?? {}) as Record<string, string>;
  const contact = String(seller.mobile ?? "").replace(/\D/g, "").slice(-10);

  return razorpay<RazorpayLink>(config, "/payment_links", {
    method: "POST",
    body: JSON.stringify({
      amount: payment.amount * 100,
      currency: "INR",
      description: `MachSetu listing fee - ${String(request.machine ?? "")}`.slice(0, 255),
      // Must be unique per link, and a fresh link replaces an expired one.
      reference_id: `${request.id}-${Date.now()}`.slice(0, 40),
      customer: {
        name: String(seller.name || request.seller || ""),
        ...(contact.length === 10 ? { contact: `+91${contact}` } : {}),
        ...(seller.email ? { email: String(seller.email) } : {}),
      },
      notify: { sms: false, email: false },
      reminder_enable: false,
      notes: { requestId: String(request.id) },
    }),
  });
}

/* ------------------------------------------------------------ lifecycle -- */

/**
 * Records a fee as paid and moves the submission on to the desk's review
 * queue. Safe to call twice — a second call changes nothing.
 */
export async function markListingPaid(
  requestId: string,
  method: "test" | "razorpay" | "manual",
  reference: string,
): Promise<void> {
  const col = await sellRequests();
  const found = await col.findOne({ id: requestId });
  if (!found) return;

  const payment = (found.payment ?? {}) as ListingPayment;
  if (payment.status === "Paid") return;

  const now = new Date();
  await col.updateOne(
    { id: requestId },
    {
      $set: {
        "payment.status": "Paid",
        "payment.method": method,
        "payment.reference": reference,
        "payment.paidAt": now,
        // Only a submission still waiting on payment moves on; one the desk
        // has already handled keeps its status.
        ...(found.status === "Payment Pending" ? { status: "Awaiting Review" } : {}),
        updatedAt: now,
      },
    },
  );

  if (typeof found.userCode === "string") {
    await notify(found.userCode, {
      title: "Listing fee received",
      body: `Thanks — we received ₹${payment.amount} for ${String(found.machine ?? "your machine")}. The desk will review it shortly.`,
      kind: "listing",
      reference: requestId,
      image: Array.isArray(found.images) ? (found.images[0] ?? null) : null,
    });
  }
}

export interface PaymentState {
  status: ListingPayment["status"];
  amount: number;
  mode: PaymentMode | null;
  /** Where to send the seller to pay, in Razorpay mode. */
  url: string | null;
}

function stateOf(payment: ListingPayment, url: string | null = null): PaymentState {
  return {
    status: payment.status,
    amount: payment.amount,
    mode: payment.mode,
    url,
  };
}

/**
 * Where a submission's fee stands. In Razorpay mode an open link is checked
 * with Razorpay, so a payment made in the browser shows up here.
 */
export async function listingPaymentState(
  request: Record<string, unknown>,
): Promise<PaymentState> {
  const payment = (request.payment ?? { status: "Not required", amount: 0, mode: null }) as ListingPayment;
  if (payment.status !== "Pending" || !payment.linkId) {
    return stateOf(payment, payment.status === "Pending" ? (payment.linkUrl ?? null) : null);
  }

  const config = await marketplaceSettings();
  if (paymentMode(config) !== "razorpay") return stateOf(payment);

  try {
    const link = await razorpay<RazorpayLink>(config, `/payment_links/${payment.linkId}`);
    if (link.status === "paid") {
      const paid = link.payments?.find((p) => p.status === "captured") ?? link.payments?.[0];
      await markListingPaid(String(request.id), "razorpay", paid?.payment_id ?? link.id);
      return stateOf({ ...payment, status: "Paid" });
    }
    return stateOf(payment, link.status === "created" || link.status === "partially_paid" ? link.short_url : null);
  } catch {
    return stateOf(payment, payment.linkUrl ?? null);
  }
}

/**
 * The seller tapped "Pay". In test mode the fee is marked paid at once; in
 * Razorpay mode a payment link is opened (or the open one reused) and its
 * address handed back for the app to show.
 */
export async function startListingPayment(
  request: Record<string, unknown>,
): Promise<PaymentState> {
  const payment = (request.payment ?? { status: "Not required", amount: 0, mode: null }) as ListingPayment;
  if (payment.status !== "Pending") return stateOf(payment);

  const config = await marketplaceSettings();
  const mode = paymentMode(config);

  if (mode === "test") {
    await markListingPaid(String(request.id), "test", "Test payment — no money collected");
    return { status: "Paid", amount: payment.amount, mode: "test", url: null };
  }

  // Reuse a link that can still be paid; a payment may already be under way.
  if (payment.linkId) {
    const current = await listingPaymentState(request);
    if (current.status === "Paid" || current.url) return current;
  }

  const link = await createPaymentLink(config, request, payment);
  await (await sellRequests()).updateOne(
    { id: String(request.id) },
    {
      $set: {
        "payment.mode": "razorpay",
        "payment.linkId": link.id,
        "payment.linkUrl": link.short_url,
        updatedAt: new Date(),
      },
    },
  );
  return { status: "Pending", amount: payment.amount, mode: "razorpay", url: link.short_url };
}
