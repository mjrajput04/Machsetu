import 'package:flutter/material.dart';

import '../routes/app_routes.dart';
import 'session_store.dart';

/// Browsing needs no account; selling a machine, buying, sending an inquiry
/// and seeing a seller's contact details do.
///
/// [ensure] lets a guest sign in (or register) on the spot and then carries
/// on with what they were doing, instead of throwing them back to Home.
class AuthGate {
  AuthGate._();

  /// Set while a sign-in was started by [ensure], so the auth screens know
  /// to return to the screen that asked rather than to Home.
  static bool _returning = false;

  static const Set<String> _authRoutes = {
    AppRoutes.login,
    AppRoutes.register,
    AppRoutes.otpVerify,
    AppRoutes.forgotPassword,
    AppRoutes.resetPassword,
  };

  /// True when signed in — straight away, or after the user signs in on the
  /// login screen this opens. False if they back out.
  static Future<bool> ensure(BuildContext context) async {
    if (await SessionStore.instance.isLoggedIn()) return true;
    if (!context.mounted) return false;

    _returning = true;
    await Navigator.of(context).pushNamed(AppRoutes.login);
    _returning = false;
    return SessionStore.instance.isLoggedIn();
  }

  /// Runs [action] once the user is signed in.
  static Future<void> run(BuildContext context, VoidCallback action) async {
    if (await ensure(context)) action();
  }

  /// Called by the auth screens once a session exists: back to the screen
  /// that asked for it, or Home when the app was opened at the login screen.
  static void finish(BuildContext context) {
    final navigator = Navigator.of(context);
    if (_returning) {
      navigator.popUntil(
        (route) => route.isFirst || !_authRoutes.contains(route.settings.name),
      );
    } else {
      navigator.pushNamedAndRemoveUntil(AppRoutes.home, (route) => false);
    }
  }

  /// Leaves the login screen without signing in.
  static void dismiss(BuildContext context) {
    final navigator = Navigator.of(context);
    if (navigator.canPop()) {
      navigator.pop();
    } else {
      navigator.pushReplacementNamed(AppRoutes.home);
    }
  }
}
