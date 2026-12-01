import 'dart:async';

import 'package:flutter/material.dart';
import 'package:url_launcher/url_launcher.dart';

import '../../core/routes/app_routes.dart';
import '../../core/services/settings_service.dart';
import '../../core/theme/app_colors.dart';
import '../../core/utils/currency.dart';
import '../../core/widgets/app_image.dart';
import '../../core/widgets/primary_button.dart';
import 'data/listing_payment.dart';
import 'data/sell_store.dart';

/// The listing-fee step between submitting a machine and the desk's review.
///
/// Until the desk connects Razorpay this is a test payment that always
/// succeeds. With Razorpay it opens a secure payment page in the browser and
/// watches for the payment to come through — on return to the app, every few
/// seconds, and when the seller taps "I have paid".
class ListingPaymentScreen extends StatefulWidget {
  const ListingPaymentScreen({super.key, required this.listing});

  final SellListing listing;

  @override
  State<ListingPaymentScreen> createState() => _ListingPaymentScreenState();
}

class _ListingPaymentScreenState extends State<ListingPaymentScreen>
    with WidgetsBindingObserver {
  bool _busy = false;

  /// Razorpay page handed out; now waiting for the money to land.
  String? _paymentUrl;
  Timer? _poll;
  bool _done = false;

  int get _fee => widget.listing.listingFee > 0
      ? widget.listing.listingFee
      : SettingsService.instance.listingFee;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _poll?.cancel();
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    // Back from the browser: the most likely moment the payment went through.
    if (state == AppLifecycleState.resumed && _paymentUrl != null) {
      _check(quiet: true);
    }
  }

  Future<void> _pay() async {
    setState(() => _busy = true);
    final result = await ListingPaymentApi.start(widget.listing.reference);
    if (!mounted) return;
    setState(() => _busy = false);

    final state = result.state;
    if (state == null) {
      _toast(result.error ?? 'Payment could not be started');
      return;
    }
    if (state.paid) {
      _finish();
      return;
    }
    if (state.url != null) {
      setState(() => _paymentUrl = state.url);
      _startWatching();
      await _openPaymentPage();
    }
  }

  Future<void> _openPaymentPage() async {
    final url = _paymentUrl;
    if (url == null) return;
    final opened = await launchUrl(
      Uri.parse(url),
      mode: LaunchMode.externalApplication,
    );
    if (!opened && mounted) _toast('Could not open the payment page');
  }

  void _startWatching() {
    _poll?.cancel();
    _poll = Timer.periodic(
      const Duration(seconds: 6),
      (_) => _check(quiet: true),
    );
  }

  Future<void> _check({bool quiet = false}) async {
    if (_done || (_busy && quiet)) return;
    if (!quiet) setState(() => _busy = true);
    final result = await ListingPaymentApi.check(widget.listing.reference);
    if (!mounted) return;
    if (!quiet) setState(() => _busy = false);

    final state = result.state;
    if (state?.paid == true) {
      _finish();
    } else if (!quiet) {
      _toast(
        result.error ??
            'Payment not received yet. If you have paid, give it a minute.',
      );
    }
  }

  void _finish() {
    if (_done) return;
    _done = true;
    _poll?.cancel();
    final paid = SellStore.instance.markPaid(widget.listing);
    _toast('Payment received. Your machine is now with our review desk.');
    Navigator.of(
      context,
    ).pushReplacementNamed(AppRoutes.submissionStatus, arguments: paid);
  }

  void _payLater() {
    _toast('You can pay any time from My Listings.');
    Navigator.of(context).pop();
  }

  void _toast(String message) {
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(SnackBar(content: Text(message)));
  }

  @override
  Widget build(BuildContext context) {
    final listing = widget.listing;
    final hero = listing.images.isEmpty ? null : listing.images.first;
    final testMode = SettingsService.instance.testPayments;
    final amount = Rupees.compact(_fee.toDouble());
    final waiting = _paymentUrl != null;

    return Scaffold(
      appBar: AppBar(
        titleSpacing: 0,
        leading: IconButton(
          icon: const Icon(Icons.arrow_back),
          onPressed: () => Navigator.of(context).pop(),
        ),
        title: const Text('Listing Fee'),
      ),
      body: ListView(
        padding: const EdgeInsets.fromLTRB(20, 20, 20, 28),
        children: [
          Container(
            padding: const EdgeInsets.all(12),
            decoration: BoxDecoration(
              color: AppColors.surface,
              borderRadius: BorderRadius.circular(14),
              border: Border.all(color: AppColors.border),
            ),
            child: Row(
              children: [
                ClipRRect(
                  borderRadius: BorderRadius.circular(10),
                  child: SizedBox(
                    height: 64,
                    width: 80,
                    child: hero == null
                        ? Container(
                            color: AppColors.steelBright,
                            child: const Icon(
                              Icons.precision_manufacturing,
                              color: AppColors.steel,
                            ),
                          )
                        : AppImage(hero, fit: BoxFit.cover),
                  ),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        listing.title,
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(
                          fontSize: 15.5,
                          fontWeight: FontWeight.w800,
                          color: AppColors.navy,
                        ),
                      ),
                      const SizedBox(height: 4),
                      Text(
                        'Ref ${listing.reference}',
                        style: const TextStyle(
                          fontSize: 12.5,
                          color: AppColors.textSecondary,
                        ),
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(height: 18),
          Container(
            padding: const EdgeInsets.all(18),
            decoration: BoxDecoration(
              color: AppColors.navy,
              borderRadius: BorderRadius.circular(16),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const Text(
                  'LISTING FEE',
                  style: TextStyle(
                    fontSize: 12,
                    letterSpacing: 1.2,
                    fontWeight: FontWeight.w700,
                    color: Colors.white70,
                  ),
                ),
                const SizedBox(height: 6),
                Text(
                  amount,
                  style: const TextStyle(
                    fontSize: 34,
                    fontWeight: FontWeight.w800,
                    color: Colors.white,
                  ),
                ),
                const SizedBox(height: 8),
                const Text(
                  'One-time fee to list this machine. Once it is paid, our '
                  'desk reviews the machine and publishes it to buyers.',
                  style: TextStyle(
                    fontSize: 13.5,
                    height: 1.5,
                    color: Colors.white70,
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(height: 16),
          for (final (icon, text) in [
            (Icons.verified_outlined, 'Reviewed by the Machine Setu desk'),
            (
              Icons.contact_phone_outlined,
              'Buyers contact you directly once it is live',
            ),
            if (!testMode)
              (Icons.lock_outline, 'Paid securely through Razorpay'),
          ])
            Padding(
              padding: const EdgeInsets.only(bottom: 10),
              child: Row(
                children: [
                  Icon(icon, size: 19, color: AppColors.success),
                  const SizedBox(width: 10),
                  Expanded(
                    child: Text(
                      text,
                      style: const TextStyle(
                        fontSize: 14,
                        color: AppColors.textPrimary,
                      ),
                    ),
                  ),
                ],
              ),
            ),
          if (testMode) ...[
            const SizedBox(height: 6),
            Container(
              padding: const EdgeInsets.all(12),
              decoration: BoxDecoration(
                color: AppColors.accent.withValues(alpha: 0.1),
                borderRadius: BorderRadius.circular(10),
                border: Border.all(
                  color: AppColors.accent.withValues(alpha: 0.35),
                ),
              ),
              child: const Row(
                children: [
                  Icon(Icons.science_outlined, color: AppColors.accentDark),
                  SizedBox(width: 10),
                  Expanded(
                    child: Text(
                      'Test payment — no money will be charged. Online '
                      'payments start once Machine Setu connects Razorpay.',
                      style: TextStyle(
                        fontSize: 13,
                        height: 1.45,
                        color: AppColors.accentDark,
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ],
          const SizedBox(height: 22),
          if (!waiting)
            PrimaryButton(
              label: 'Pay $amount',
              icon: Icons.lock_outline,
              loading: _busy,
              onPressed: _pay,
            )
          else ...[
            Container(
              padding: const EdgeInsets.all(14),
              decoration: BoxDecoration(
                color: AppColors.steelBright,
                borderRadius: BorderRadius.circular(12),
              ),
              child: const Row(
                children: [
                  SizedBox(
                    height: 18,
                    width: 18,
                    child: CircularProgressIndicator(strokeWidth: 2.2),
                  ),
                  SizedBox(width: 12),
                  Expanded(
                    child: Text(
                      'Complete the payment on the Razorpay page. This '
                      'screen updates by itself once it goes through.',
                      style: TextStyle(fontSize: 13.5, height: 1.45),
                    ),
                  ),
                ],
              ),
            ),
            const SizedBox(height: 14),
            PrimaryButton(
              label: 'I have paid — check now',
              icon: Icons.refresh,
              loading: _busy,
              onPressed: () => _check(),
            ),
            const SizedBox(height: 8),
            Center(
              child: TextButton(
                onPressed: _openPaymentPage,
                child: const Text('Open the payment page again'),
              ),
            ),
          ],
          const SizedBox(height: 6),
          Center(
            child: TextButton(
              style: TextButton.styleFrom(
                foregroundColor: AppColors.textSecondary,
              ),
              onPressed: _busy ? null : _payLater,
              child: const Text('Pay later'),
            ),
          ),
        ],
      ),
    );
  }
}
