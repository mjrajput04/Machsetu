import 'package:flutter/material.dart';

import '../../../core/services/api_client.dart';
import '../../../core/services/auth_gate.dart';
import '../../../core/services/session_store.dart';
import '../../../core/theme/app_colors.dart';
import '../../../core/utils/launchers.dart';

/// How to reach a listing's seller directly, as the API returns it.
class SellerContact {
  const SellerContact({
    required this.name,
    required this.company,
    required this.mobile,
    required this.whatsapp,
    required this.email,
    required this.gstNumber,
    required this.address,
    required this.viaMachSetu,
  });

  factory SellerContact.fromJson(Map<String, dynamic> json, bool viaMachSetu) {
    String text(String key) => (json[key] ?? '').toString().trim();
    final address = [
      text('address'),
      text('city'),
      text('state'),
      text('pincode'),
    ].where((part) => part.isNotEmpty).join(', ');

    return SellerContact(
      name: text('name'),
      company: text('company'),
      mobile: text('mobile'),
      whatsapp: text('whatsapp'),
      email: text('email'),
      gstNumber: text('gstNumber'),
      address: address,
      viaMachSetu: viaMachSetu,
    );
  }

  final String name;
  final String company;
  final String mobile;
  final String whatsapp;
  final String email;
  final String gstNumber;
  final String address;

  /// The desk listed this machine itself, so the contact is MachSetu's.
  final bool viaMachSetu;
}

/// "Seller Details" on the product page. A guest sees a prompt to sign in;
/// a signed-in buyer sees the seller's name, phone, email and address, with
/// one-tap call, WhatsApp and email.
class SellerContactSection extends StatefulWidget {
  const SellerContactSection({
    super.key,
    required this.productId,
    required this.productTitle,
  });

  final String productId;
  final String productTitle;

  @override
  State<SellerContactSection> createState() => _SellerContactSectionState();
}

class _SellerContactSectionState extends State<SellerContactSection> {
  SellerContact? _seller;
  String? _error;
  bool _loading = false;

  @override
  void initState() {
    super.initState();
    SessionStore.instance.signedIn.addListener(_onSessionChanged);
    if (SessionStore.instance.signedIn.value) _load();
  }

  @override
  void dispose() {
    SessionStore.instance.signedIn.removeListener(_onSessionChanged);
    super.dispose();
  }

  void _onSessionChanged() {
    if (SessionStore.instance.signedIn.value) {
      _load();
    } else if (mounted) {
      setState(() => _seller = null);
    }
  }

  Future<void> _load() async {
    final token = await SessionStore.instance.token();
    if (token == null || _loading || widget.productId.isEmpty) return;
    if (mounted) {
      setState(() {
        _loading = true;
        _error = null;
      });
    }

    final result = await ApiClient.instance.get(
      '/api/products/${Uri.encodeComponent(widget.productId)}/seller',
      token: token,
    );
    if (!mounted) return;

    final raw = result.data['seller'];
    setState(() {
      _loading = false;
      if (result.ok && raw is Map<String, dynamic>) {
        _seller = SellerContact.fromJson(
          raw,
          result.data['viaMachSetu'] == true,
        );
      } else {
        _error = result.message ?? 'Could not load the seller details';
      }
    });
  }

  String get _greeting =>
      'Hi, I saw your ${widget.productTitle} (${widget.productId}) on '
      'Machine Setu and I am interested. Is it still available?';

  @override
  Widget build(BuildContext context) {
    if (widget.productId.isEmpty) return const SizedBox.shrink();

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        // Same heading style as the product page's other sections.
        const Text(
          'Seller Details',
          style: TextStyle(
            fontSize: 19,
            fontWeight: FontWeight.w800,
            color: AppColors.brandBlue,
          ),
        ),
        const SizedBox(height: 14),
        Container(
          width: double.infinity,
          padding: const EdgeInsets.all(16),
          decoration: BoxDecoration(
            color: AppColors.surface,
            borderRadius: BorderRadius.circular(14),
            border: Border.all(color: AppColors.border),
          ),
          child: !SessionStore.instance.signedIn.value
              ? _locked(context)
              : _loading && _seller == null
              ? const Padding(
                  padding: EdgeInsets.symmetric(vertical: 18),
                  child: Center(
                    child: SizedBox(
                      height: 22,
                      width: 22,
                      child: CircularProgressIndicator(strokeWidth: 2.4),
                    ),
                  ),
                )
              : _seller == null
              ? _failed()
              : _details(context, _seller!),
        ),
      ],
    );
  }

  Widget _locked(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        const Row(
          children: [
            Icon(Icons.lock_outline, size: 20, color: AppColors.brandBlue),
            SizedBox(width: 10),
            Expanded(
              child: Text(
                "Contact the seller directly",
                style: TextStyle(
                  fontSize: 15,
                  fontWeight: FontWeight.w700,
                  color: AppColors.navy,
                ),
              ),
            ),
          ],
        ),
        const SizedBox(height: 8),
        const Text(
          "Sign in to see the seller's name, mobile number, email and address.",
          style: TextStyle(
            fontSize: 13.5,
            height: 1.5,
            color: AppColors.textSecondary,
          ),
        ),
        const SizedBox(height: 14),
        SizedBox(
          width: double.infinity,
          child: ElevatedButton.icon(
            style: ElevatedButton.styleFrom(
              backgroundColor: AppColors.navy,
              minimumSize: const Size.fromHeight(46),
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(10),
              ),
            ),
            onPressed: () => AuthGate.ensure(context),
            icon: const Icon(Icons.login, size: 18),
            label: const Text(
              'Login to view seller details',
              style: TextStyle(fontWeight: FontWeight.w700),
            ),
          ),
        ),
      ],
    );
  }

  Widget _failed() {
    return Row(
      children: [
        Expanded(
          child: Text(
            _error ?? 'Could not load the seller details',
            style: const TextStyle(
              fontSize: 13.5,
              color: AppColors.textSecondary,
            ),
          ),
        ),
        TextButton(onPressed: _load, child: const Text('Retry')),
      ],
    );
  }

  Widget _details(BuildContext context, SellerContact seller) {
    final title = seller.name.isNotEmpty ? seller.name : seller.company;
    final subtitle = seller.name.isNotEmpty && seller.company.isNotEmpty
        ? seller.company
        : '';

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          children: [
            Container(
              height: 44,
              width: 44,
              decoration: BoxDecoration(
                color: AppColors.navy,
                borderRadius: BorderRadius.circular(12),
              ),
              alignment: Alignment.center,
              child: Text(
                title.isEmpty ? 'S' : title.substring(0, 1).toUpperCase(),
                style: const TextStyle(
                  color: Colors.white,
                  fontSize: 18,
                  fontWeight: FontWeight.w800,
                ),
              ),
            ),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    title.isEmpty ? 'Seller' : title,
                    style: const TextStyle(
                      fontSize: 16,
                      fontWeight: FontWeight.w800,
                      color: AppColors.navy,
                    ),
                  ),
                  if (subtitle.isNotEmpty)
                    Text(
                      subtitle,
                      style: const TextStyle(
                        fontSize: 13,
                        color: AppColors.textSecondary,
                      ),
                    ),
                ],
              ),
            ),
          ],
        ),
        if (seller.viaMachSetu) ...[
          const SizedBox(height: 10),
          const Text(
            'Listed by the Machine Setu desk — they will connect you with the owner.',
            style: TextStyle(fontSize: 12.5, color: AppColors.textSecondary),
          ),
        ],
        const SizedBox(height: 14),
        if (seller.mobile.isNotEmpty)
          _Line(icon: Icons.phone_outlined, value: seller.mobile),
        if (seller.email.isNotEmpty)
          _Line(icon: Icons.mail_outline, value: seller.email),
        if (seller.address.isNotEmpty)
          _Line(icon: Icons.place_outlined, value: seller.address),
        if (seller.gstNumber.isNotEmpty)
          _Line(
            icon: Icons.receipt_long_outlined,
            value: 'GST ${seller.gstNumber}',
          ),
        const SizedBox(height: 12),
        Row(
          children: [
            if (seller.mobile.isNotEmpty)
              Expanded(
                child: _Action(
                  icon: Icons.call,
                  label: 'Call',
                  color: AppColors.success,
                  onTap: () => Launchers.call(context, seller.mobile),
                ),
              ),
            if (seller.whatsapp.isNotEmpty) ...[
              const SizedBox(width: 8),
              Expanded(
                child: _Action(
                  icon: Icons.chat_outlined,
                  label: 'WhatsApp',
                  color: const Color(0xFF25D366),
                  onTap: () => Launchers.whatsapp(
                    context,
                    seller.whatsapp,
                    message: _greeting,
                  ),
                ),
              ),
            ],
            if (seller.email.isNotEmpty) ...[
              const SizedBox(width: 8),
              Expanded(
                child: _Action(
                  icon: Icons.mail_outline,
                  label: 'Email',
                  color: AppColors.brandBlue,
                  onTap: () => Launchers.email(
                    context,
                    seller.email,
                    subject: 'Enquiry: ${widget.productTitle}',
                    body: _greeting,
                  ),
                ),
              ),
            ],
          ],
        ),
      ],
    );
  }
}

class _Line extends StatelessWidget {
  const _Line({required this.icon, required this.value});

  final IconData icon;
  final String value;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 8),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Icon(icon, size: 17, color: AppColors.textSecondary),
          const SizedBox(width: 10),
          Expanded(
            child: SelectableText(
              value,
              style: const TextStyle(
                fontSize: 14,
                height: 1.4,
                color: AppColors.textPrimary,
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _Action extends StatelessWidget {
  const _Action({
    required this.icon,
    required this.label,
    required this.color,
    required this.onTap,
  });

  final IconData icon;
  final String label;
  final Color color;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return OutlinedButton.icon(
      style: OutlinedButton.styleFrom(
        foregroundColor: color,
        side: BorderSide(color: color.withValues(alpha: 0.5)),
        minimumSize: const Size.fromHeight(42),
        padding: const EdgeInsets.symmetric(horizontal: 6),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
      ),
      onPressed: onTap,
      icon: Icon(icon, size: 17),
      label: Text(
        label,
        maxLines: 1,
        overflow: TextOverflow.ellipsis,
        style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 13),
      ),
    );
  }
}
