import '../../../core/services/api_client.dart';
import '../../../core/services/session_store.dart';

/// Where a listing fee stands, as the server reports it.
class PaymentState {
  const PaymentState({
    required this.paid,
    required this.amount,
    required this.testMode,
    this.url,
  });

  factory PaymentState.fromJson(Map<String, dynamic> json) {
    final amount = json['amount'];
    final url = (json['url'] ?? '').toString();
    return PaymentState(
      paid: json['status'] == 'Paid' || json['status'] == 'Not required',
      amount: amount is num ? amount.round() : 0,
      testMode: json['mode'] != 'razorpay',
      url: url.isEmpty ? null : url,
    );
  }

  final bool paid;
  final int amount;

  /// No Razorpay keys on the server: "Pay" settles without charging.
  final bool testMode;

  /// Razorpay payment page to open, while the fee is still owed.
  final String? url;
}

/// The listing-fee calls behind the payment step.
class ListingPaymentApi {
  ListingPaymentApi._();

  static String _path(String reference) =>
      '/api/listings/${Uri.encodeComponent(reference)}/payment';

  /// "Pay": settles a test payment at once, or returns the Razorpay link.
  static Future<({PaymentState? state, String? error})> start(
    String reference,
  ) async {
    final token = await SessionStore.instance.token();
    if (token == null) return (state: null, error: 'Please sign in again');

    final result = await ApiClient.instance.post(
      _path(reference),
      token: token,
      body: const {},
    );
    return _read(result);
  }

  /// Asks whether the fee has come in — Razorpay is checked server-side.
  static Future<({PaymentState? state, String? error})> check(
    String reference,
  ) async {
    final token = await SessionStore.instance.token();
    if (token == null) return (state: null, error: 'Please sign in again');

    final result = await ApiClient.instance.get(_path(reference), token: token);
    return _read(result);
  }

  static ({PaymentState? state, String? error}) _read(ApiResult result) {
    final raw = result.data['payment'];
    if (!result.ok || raw is! Map<String, dynamic>) {
      return (
        state: null,
        error: result.message ?? 'Could not reach the payment service',
      );
    }
    return (state: PaymentState.fromJson(raw), error: null);
  }
}
