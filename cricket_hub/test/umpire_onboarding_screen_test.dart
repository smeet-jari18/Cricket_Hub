import 'package:cricket_hub/core/app_theme.dart';
import 'package:cricket_hub/l10n/generated/app_localizations.dart';
import 'package:cricket_hub/models/app_user.dart';
import 'package:cricket_hub/providers/auth_provider.dart';
import 'package:cricket_hub/models/ground_model.dart';
import 'package:cricket_hub/models/umpire_model.dart';
import 'package:cricket_hub/screens/umpire/umpire_dashboard.dart';
import 'package:cricket_hub/screens/umpire/umpire_onboarding_screen.dart';
import 'package:cricket_hub/services/umpire_service.dart';
import 'package:firebase_auth/firebase_auth.dart' show User;
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:provider/provider.dart';

/// Regression cover for the "Become an umpire → white screen" report.
///
/// The photo row used to put a bare `OutlinedButton` straight inside a `Row`.
/// `AppTheme` gives OutlinedButton `minimumSize: Size.fromHeight(52)` — an
/// infinite minimum width — and a Row hands its children unbounded width, so
/// layout aborted with "BoxConstraints forces an infinite width" and the body
/// painted nothing.
///
/// Two details made this invisible to the old tests:
///   * the form sits in a ListView, so the row is only built once the viewport
///     is tall enough — the 800x600 default test surface never built it;
///   * the widgets are still in the element tree, so `find.text` kept passing
///     while the screen was blank.
///
/// These tests therefore pin a real phone viewport and assert on exceptions,
/// not just on finders.

/// Stand-in for the real [AuthProvider]: its constructor opens FirebaseAuth +
/// Firestore, which widget tests do not have. Only `appUser` carries data.
class _FakeAuth extends ChangeNotifier implements AuthProvider {
  _FakeAuth(this._user);

  final AppUser? _user;

  @override
  AppUser? get appUser => _user;
  @override
  User? get firebaseUser => null;
  @override
  bool get isLoading => false;
  @override
  String? get errorMessage => null;
  @override
  bool get isLoggedIn => _user != null;
  @override
  bool get isReady => true;
  @override
  bool get needsProfileSetup => false;

  @override
  Future<void> sendOtp(String phoneNumber,
          {required void Function(String verificationId) onCodeSent}) async =>
      throw UnimplementedError();
  @override
  Future<bool> verifyOtp(String verificationId, String smsCode) async =>
      throw UnimplementedError();
  @override
  Future<bool> signInWithGoogle() async => throw UnimplementedError();
  @override
  Future<void> completeProfile({
    required String name,
    required String battingStyle,
    required String bowlingStyle,
  }) async =>
      throw UnimplementedError();
  @override
  Future<void> signOut() async {}
  @override
  void clearError() {}
}

/// Streams "no umpire document" — the state in which the dashboard shows the
/// "Become an umpire" button.
class _FakeUmpireService implements UmpireService {
  @override
  Stream<Umpire?> umpireStream(String uid) => Stream<Umpire?>.value(null);
  @override
  Stream<List<Umpire>> umpiresByCityStream(String city, {int limit = 50}) =>
      const Stream<List<Umpire>>.empty();
  @override
  Future<Umpire?> getUmpire(String uid) async => null;
  @override
  Future<void> registerUmpire(Umpire umpire) async {}
  @override
  Future<void> updateUmpire(String uid, Map<String, dynamic> updates) async {}
  @override
  Future<void> submitForVerification(String uid) async {}
  @override
  Stream<GroundSlotDay> availabilityStream(String uid, String dateIso) =>
      const Stream<GroundSlotDay>.empty();
}

const _user = AppUser(
  uid: 'u1',
  phoneNumber: '+919000000000',
  displayName: 'Test Umpire',
);

Widget _app(AuthProvider auth, {Locale locale = const Locale('en')}) =>
    ChangeNotifierProvider<AuthProvider>.value(
      value: auth,
      child: MaterialApp(
        theme: AppTheme.light,
        locale: locale,
        localizationsDelegates: AppLocalizations.localizationsDelegates,
        supportedLocales: AppLocalizations.supportedLocales,
        home: const UmpireOnboardingScreen(),
      ),
    );

/// Sizes taken from real phones: Pixel-class 411x914, a small 360x640 and a
/// tablet-ish 800x1280. The tall one is the case that used to crash.
void _phone(WidgetTester tester, Size logical, {double dpr = 2.625}) {
  tester.view.physicalSize = logical * dpr;
  tester.view.devicePixelRatio = dpr;
  addTearDown(tester.view.reset);
}

void main() {
  testWidgets('Menu → Umpire dashboard → "Become an umpire" opens the form',
      (tester) async {
    // The exact path the report described: the button used to land on a blank
    // page. This drives the real route names and the real button.
    _phone(tester, const Size(411, 914));
    await tester.pumpWidget(
      MultiProvider(
        providers: [
          ChangeNotifierProvider<AuthProvider>.value(value: _FakeAuth(_user)),
          Provider<UmpireService>(create: (_) => _FakeUmpireService()),
        ],
        child: MaterialApp(
          theme: AppTheme.light,
          locale: const Locale('en'),
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          routes: {
            UmpireDashboard.route: (_) => const UmpireDashboard(),
            UmpireOnboardingScreen.route: (_) => const UmpireOnboardingScreen(),
          },
          home: const UmpireDashboard(),
        ),
      ),
    );
    await tester.pump(); // let the umpire stream deliver "no document"

    expect(find.text('Become an umpire'), findsOneWidget);
    await tester.tap(find.text('Become an umpire'));
    await tester.pump(); // start the route transition
    await tester.pump(const Duration(milliseconds: 400)); // finish it

    expect(tester.takeException(), isNull);
    expect(find.byType(UmpireOnboardingScreen), findsOneWidget);
    expect(find.text('Add photo'), findsOneWidget);
    expect(find.text('Submit for verification'), findsOneWidget);
  });

  group('Umpire onboarding renders without a layout crash', () {
    for (final size in const [
      Size(411, 914), // tall phone — the white-screen case
      Size(360, 640), // small phone
      Size(800, 1280), // tablet
    ]) {
      testWidgets('at ${size.width.toInt()}x${size.height.toInt()}',
          (tester) async {
        _phone(tester, size);
        await tester.pumpWidget(_app(_FakeAuth(_user)));
        await tester.pump();

        expect(tester.takeException(), isNull,
            reason: 'a layout exception here is the blank/white screen');
        expect(find.text('Test Umpire'), findsOneWidget);
        expect(find.text('+919000000000'), findsOneWidget);
      });
    }
  });

  testWidgets('the photo row and the submit button lay out on a tall phone',
      (tester) async {
    _phone(tester, const Size(411, 914));
    await tester.pumpWidget(_app(_FakeAuth(_user)));
    await tester.pump();

    expect(tester.takeException(), isNull);
    expect(find.text('Add photo'), findsOneWidget);
    expect(find.text('Submit for verification'), findsOneWidget);
  });

  group('It is fully localized', () {
    for (final locale in const [Locale('en'), Locale('hi'), Locale('ta')]) {
      testWidgets('${locale.languageCode}: no missing key, no crash',
          (tester) async {
        _phone(tester, const Size(411, 914));
        await tester.pumpWidget(_app(_FakeAuth(_user), locale: locale));
        await tester.pump();

        expect(tester.takeException(), isNull, reason: locale.languageCode);
        expect(find.byType(TextFormField), findsNWidgets(6),
            reason: 'name, phone, experience, hourly, day, bio');
        // No English leaking into the translated builds.
        if (locale.languageCode != 'en') {
          expect(find.text('Add photo'), findsNothing);
          expect(find.text('Submit for verification'), findsNothing);
          expect(find.text('Full name'), findsNothing);
        }
      });
    }
  });

  testWidgets('a signed-out visitor still gets a usable form', (tester) async {
    _phone(tester, const Size(411, 914));
    await tester.pumpWidget(_app(_FakeAuth(null)));
    await tester.pump();

    expect(tester.takeException(), isNull);
    expect(find.byType(TextFormField), findsNWidgets(6));
    expect(find.text('Add photo'), findsOneWidget);
  });

  testWidgets('an empty name is caught by the validator, before any service',
      (tester) async {
    _phone(tester, const Size(411, 914));
    await tester.pumpWidget(_app(_FakeAuth(_user)));

    // Clear the prefilled name, then submit. Validation fails, so `_submit`
    // returns before it reads UmpireService / StorageService — which is why
    // this test needs no Firebase fakes at all.
    await tester.enterText(find.byType(TextFormField).first, '');
    final submit = find.text('Submit for verification');
    await tester.ensureVisible(submit);
    await tester.pump();
    await tester.tap(submit);
    await tester.pump();

    expect(tester.takeException(), isNull);
    expect(find.text('Enter your name'), findsOneWidget);
  });
}
