import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:machsetu_app/core/routes/app_routes.dart';
import 'package:machsetu_app/core/services/session_store.dart';
import 'package:machsetu_app/features/auth/forgot_password_screen.dart';
import 'package:machsetu_app/features/auth/login_screen.dart';
import 'package:machsetu_app/features/auth/register_screen.dart';
import 'package:machsetu_app/features/home/main_shell.dart';
import 'package:machsetu_app/features/splash/splash_screen.dart';
import 'package:machsetu_app/main.dart';

void main() {
  // No stored session by default, so every test starts signed out.
  setUp(() {
    SharedPreferences.setMockInitialValues({});
    SessionStore.instance.signedIn.value = false;
  });

  testWidgets('splash animates the brand in, then opens the marketplace', (
    tester,
  ) async {
    await tester.pumpWidget(const MachSetuApp());

    expect(find.text('SYNCING GLOBAL NODES'), findsOneWidget);
    expect(find.byType(SplashScreen), findsOneWidget);

    // Halfway through, the wordmark letters have started landing.
    await tester.pump(const Duration(milliseconds: 1800));
    expect(find.text('M'), findsOneWidget);
    expect(find.text('MACHINE SETU'), findsNothing);

    // The splash loops ambient animations forever, so step the clock by hand
    // rather than pumpAndSettle-ing while it is still on screen.
    await tester.pump(const Duration(seconds: 2));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 600));
    await tester.pump(const Duration(milliseconds: 600));

    // Browsing needs no account, so a first launch lands on Home.
    expect(find.byType(MainShell), findsOneWidget);
    expect(find.byType(LoginScreen), findsNothing);
  });

  testWidgets('login validates its fields before submitting', (tester) async {
    await tester.pumpWidget(
      MaterialApp(
        onGenerateRoute: AppRoutes.onGenerateRoute,
        home: const LoginScreen(),
      ),
    );

    await tester.tap(find.widgetWithText(ElevatedButton, 'Login'));
    await tester.pump();

    expect(find.text('Enter your email or mobile number'), findsOneWidget);
    expect(find.text('Password is required'), findsOneWidget);
    expect(find.byType(MainShell), findsNothing);
  });

  testWidgets('login accepts an email or a mobile number', (tester) async {
    await tester.pumpWidget(
      MaterialApp(
        onGenerateRoute: AppRoutes.onGenerateRoute,
        home: const LoginScreen(),
      ),
    );

    final identifier = find.widgetWithText(
      TextFormField,
      'you@company.com or 98765 43210',
    );

    // A bare mobile number clears validation, same as an email would.
    await tester.enterText(identifier, '9876543210');
    await tester.enterText(
      find.widgetWithText(TextFormField, '••••••••'),
      'secret123',
    );
    await tester.tap(find.widgetWithText(ElevatedButton, 'Login'));
    await tester.pump();

    expect(
      find.text('Enter a valid email address or 10-digit mobile number'),
      findsNothing,
    );

    // Nonsense in the same field is still rejected.
    await tester.enterText(identifier, 'not-a-contact');
    await tester.tap(find.widgetWithText(ElevatedButton, 'Login'));
    await tester.pump();

    expect(
      find.text('Enter a valid email address or 10-digit mobile number'),
      findsOneWidget,
    );
    expect(find.byType(MainShell), findsNothing);
  });

  testWidgets('a stored session skips login on relaunch', (tester) async {
    await SessionStore.instance.saveSession(
      token: 'test-token',
      user: const {'name': 'Rajesh Kumar', 'email': 'buyer@machsetu.in'},
    );

    await tester.pumpWidget(const MachSetuApp());
    await tester.pump(const Duration(seconds: 4));
    await tester.pumpAndSettle();

    expect(find.byType(MainShell), findsOneWidget);
    expect(find.byType(LoginScreen), findsNothing);
  });

  testWidgets('logging out clears the stored session', (tester) async {
    await SessionStore.instance.saveSession(
      token: 'test-token',
      user: const {'name': 'Rajesh Kumar', 'email': 'buyer@machsetu.in'},
    );

    await tester.pumpWidget(
      MaterialApp(
        onGenerateRoute: AppRoutes.onGenerateRoute,
        home: const MainShell(),
      ),
    );
    await tester.pumpAndSettle();

    await tester.tap(find.text('Profile'));
    await tester.pumpAndSettle();

    await tester.dragUntilVisible(
      find.text('Logout'),
      find.byType(Scrollable).first,
      const Offset(0, -160),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.text('Logout'));
    await tester.pumpAndSettle();

    // Confirmation guards the destructive action.
    expect(find.text('Log out?'), findsOneWidget);

    await tester.tap(find.widgetWithText(TextButton, 'Cancel'));
    await tester.pumpAndSettle();
    // Cancelling leaves the token in place.
    expect(await SessionStore.instance.token(), 'test-token');

    await tester.tap(find.text('Logout'));
    await tester.pumpAndSettle();
    await tester.tap(find.widgetWithText(ElevatedButton, 'Log Out'));
    await tester.pumpAndSettle();

    expect(await SessionStore.instance.isLoggedIn(), isFalse);
    // Signed out, the app carries on as a guest rather than locking up.
    expect(find.byType(MainShell), findsOneWidget);
    expect(find.byType(LoginScreen), findsNothing);
  });

  testWidgets('auth links stay reachable at phone width', (tester) async {
    tester.view.physicalSize = const Size(1170, 2532); // ~390x844 logical
    tester.view.devicePixelRatio = 3.0;
    addTearDown(tester.view.reset);

    await tester.pumpWidget(
      MaterialApp(
        onGenerateRoute: AppRoutes.onGenerateRoute,
        home: const LoginScreen(),
      ),
    );

    await tester.tap(find.widgetWithText(TextButton, 'Forgot Password?'));
    await tester.pumpAndSettle();
    expect(find.byType(ForgotPasswordScreen), findsOneWidget);

    Navigator.of(tester.element(find.byType(ForgotPasswordScreen))).pop();
    await tester.pumpAndSettle();

    await tester.tap(find.widgetWithText(TextButton, 'Register'));
    await tester.pumpAndSettle();
    expect(find.byType(RegisterScreen), findsOneWidget);
  });
}
