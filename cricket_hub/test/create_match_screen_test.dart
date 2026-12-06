import 'dart:async';

import 'package:cricket_hub/core/app_theme.dart';
import 'package:cricket_hub/l10n/generated/app_localizations.dart';
import 'package:cricket_hub/models/app_user.dart';
import 'package:cricket_hub/models/team_model.dart';
import 'package:cricket_hub/providers/auth_provider.dart';
import 'package:cricket_hub/screens/match/create_match_screen.dart';
import 'package:cricket_hub/services/team_service.dart';
import 'package:firebase_auth/firebase_auth.dart' show User;
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:provider/provider.dart';

/// End-to-end cover for the red screen on "Setup a match".
///
/// The report: choose a team, and the page turns into
///
///   'items == null || items.isEmpty || …' There should be exactly one item
///   with [DropdownButton]'s value: Instance of 'Team'.
///
/// The screen held `Team? _teamA`, while the teams stream re-emits brand-new
/// `Team` objects on every snapshot. `Team` has no `==`, so the held object was
/// no longer among the items and Flutter failed its assertion.
///
/// These tests drive the real screen with a stream we control, and re-emit new
/// instances at the worst possible moments.

class _FakeAuth extends ChangeNotifier implements AuthProvider {
  @override
  AppUser? get appUser => const AppUser(
      uid: 'u1', phoneNumber: '+919000000000', displayName: 'Scorer');
  @override
  User? get firebaseUser => null;
  @override
  bool get isLoading => false;
  @override
  String? get errorMessage => null;
  @override
  bool get isLoggedIn => true;
  @override
  bool get isReady => true;
  @override
  bool get needsProfileSetup => false;
  @override
  Future<void> sendOtp(String phoneNumber,
          {required void Function(String verificationId) onCodeSent}) async {}
  @override
  Future<bool> verifyOtp(String verificationId, String smsCode) async => true;
  @override
  Future<bool> signInWithGoogle() async => true;
  @override
  Future<void> completeProfile({
    required String name,
    required String battingStyle,
    required String bowlingStyle,
  }) async {}
  @override
  Future<void> signOut() async {}
  @override
  void clearError() {}
}

/// `implements`, not `extends`: extending would run `FirebaseFirestore.instance`
/// in the field initializer and widget tests have no Firebase.
class _FakeTeamService implements TeamService {
  _FakeTeamService(this._controller);

  final StreamController<List<Team>> _controller;

  @override
  Stream<List<Team>> teamsStream() => _controller.stream;

  @override
  Stream<List<Team>> myTeamsStream(String uid) =>
      const Stream<List<Team>>.empty();
  @override
  Future<String> createTeam({
    required String name,
    required String city,
    required String adminUid,
  }) async =>
      'new-id';
  @override
  Future<void> addPlayerToRoster(String teamId, String playerName) async {}
  @override
  Future<void> removePlayerFromRoster(String teamId, String playerName) async {}
  @override
  Future<Team?> getTeam(String teamId) async => null;
}

Team _team(String id, String name, {String city = 'Ahmedabad'}) => Team(
      id: id,
      teamName: name,
      city: city,
      adminUid: 'u1',
    );

/// Three teams, built fresh every call — exactly what a Firestore snapshot does.
List<Team> _teams() => [
      _team('t1', 'Lions'),
      _team('t2', 'Tigers', city: 'Surat'),
      _team('t3', 'Bears', city: 'Pune'),
    ];

Widget _screen(StreamController<List<Team>> controller) => MultiProvider(
      providers: [
        ChangeNotifierProvider<AuthProvider>.value(value: _FakeAuth()),
        Provider<TeamService>(create: (_) => _FakeTeamService(controller)),
      ],
      child: MaterialApp(
        theme: AppTheme.light,
        locale: const Locale('en'),
        localizationsDelegates: AppLocalizations.localizationsDelegates,
        supportedLocales: AppLocalizations.supportedLocales,
        home: const CreateMatchScreen(),
      ),
    );

Future<void> _open(WidgetTester tester, int index) async {
  await tester.tap(find.byType(DropdownButtonFormField<String>).at(index));
  await tester.pump();
  await tester.pump(const Duration(milliseconds: 400));
}

Future<void> _pick(WidgetTester tester, String label) async {
  await tester.tap(find.text(label).last);
  await tester.pump();
  await tester.pump(const Duration(milliseconds: 400));
}

bool _enabled(WidgetTester tester) {
  final button = tester.widget<ElevatedButton>(find.byType(ElevatedButton));
  return button.onPressed != null;
}

void main() {
  testWidgets('a re-emit after choosing a team does not break the page',
      (tester) async {
    tester.view.physicalSize = const Size(411, 914) * 2.625;
    tester.view.devicePixelRatio = 2.625;
    addTearDown(tester.view.reset);

    final controller = StreamController<List<Team>>.broadcast();
    addTearDown(controller.close);

    await tester.pumpWidget(_screen(controller));
    controller.add(_teams());
    await tester.pump();
    await tester.pump();

    expect(tester.takeException(), isNull);

    // Side A ← Lions
    await _open(tester, 0);
    await _pick(tester, 'Lions · Ahmedabad');
    expect(tester.takeException(), isNull);
    expect(find.text('Lions · Ahmedabad'), findsOneWidget);

    // The stream re-emits — new objects, same documents. This is the step that
    // used to paint the red assertion screen.
    controller.add(_teams());
    await tester.pump();
    await tester.pump();

    expect(tester.takeException(), isNull,
        reason: 'new Team instances must not invalidate the selection');
    expect(find.text('Lions · Ahmedabad'), findsOneWidget);
    expect(_enabled(tester), isFalse, reason: 'only one side is chosen so far');

    // Side B ← Tigers (Lions must not be offered)
    await _open(tester, 1);
    expect(find.text('Lions · Ahmedabad'), findsOneWidget,
        reason: 'Lions is still the value of side A');
    expect(find.text('Tigers · Surat'), findsWidgets);
    expect(find.text('Bears · Pune'), findsWidgets);

    await _pick(tester, 'Tigers · Surat');
    controller.add(_teams());
    await tester.pump();
    await tester.pump();

    expect(tester.takeException(), isNull);
    expect(_enabled(tester), isTrue, reason: 'both sides chosen');
  });

  testWidgets('deleting the chosen team disables Continue instead of crashing',
      (tester) async {
    tester.view.physicalSize = const Size(411, 914) * 2.625;
    tester.view.devicePixelRatio = 2.625;
    addTearDown(tester.view.reset);

    final controller = StreamController<List<Team>>.broadcast();
    addTearDown(controller.close);

    await tester.pumpWidget(_screen(controller));
    controller.add(_teams());
    await tester.pump();
    await tester.pump();

    await _open(tester, 0);
    await _pick(tester, 'Lions · Ahmedabad');

    // Lions is deleted elsewhere (or hidden by a rule) while still selected.
    controller.add([_team('t2', 'Tigers'), _team('t3', 'Bears')]);
    await tester.pump();
    await tester.pump();

    expect(tester.takeException(), isNull);
    expect(
      find.descendant(
        of: find.byType(DropdownButtonFormField<String>).at(0),
        matching: find.text('Select a team'),
      ),
      findsOneWidget,
      reason: 'side A falls back to the hint',
    );
    expect(_enabled(tester), isFalse);
  });

  testWidgets('the same team cannot be picked on both sides',
      (tester) async {
    tester.view.physicalSize = const Size(411, 914) * 2.625;
    tester.view.devicePixelRatio = 2.625;
    addTearDown(tester.view.reset);

    final controller = StreamController<List<Team>>.broadcast();
    addTearDown(controller.close);

    await tester.pumpWidget(_screen(controller));
    controller.add(_teams());
    await tester.pump();
    await tester.pump();

    await _open(tester, 0);
    await _pick(tester, 'Lions · Ahmedabad');
    await tester.pump();

    await _open(tester, 1);
    // One item in the menu is side A's *value*, not a menu entry: the menu
    // itself must not offer Lions at all.
    final menuLions = find.descendant(
      of: find.byType(Scrollable).last,
      matching: find.text('Lions · Ahmedabad'),
    );
    expect(menuLions, findsNothing);
  });
}
