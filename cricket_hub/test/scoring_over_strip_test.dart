import 'package:cricket_hub/core/app_theme.dart';
import 'package:cricket_hub/l10n/generated/app_localizations.dart';
import 'package:cricket_hub/providers/scoring_engine.dart';
import 'package:cricket_hub/widgets/over_strip.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

/// Regression cover for the "THIS OVER" strip.
///
/// Reported from the device: after the first over the strip stopped being
/// "this over" — it kept the innings' first six deliveries forever, because
/// `thisOverBalls` only ever grew and the header clipped it with `.take(6)`.
///
/// The engine now ends an over by moving its balls to `lastOverBalls` and
/// starting `thisOverBalls` empty.

ScoringEngine _engine({int overs = 10}) {
  final engine = ScoringEngine(ScoringState(
    battingTeamName: 'BHMS',
    bowlingTeamName: 'FBI',
    totalOvers: overs,
    maxWickets: 10,
  ));
  engine.setOpener('Cri');
  engine.setSecondOpener('FBI');
  engine.setBowler('Servo');
  return engine;
}

/// Bowl six legal balls with the given runs.
///
/// After a completed over the engine correctly refuses deliveries until the
/// next bowler is named (`pendingNewBowler`), so name one in between — that is
/// exactly what the app's "Over complete! Next bowler" dialog does.
void _over(ScoringEngine e, List<int> runs, {int bowlerNo = 0}) {
  if (e.state.pendingNewBowler) {
    e.setBowler('Bowler${bowlerNo + 1}');
  }
  for (final r in runs) {
    e.recordRuns(r);
  }
}

void main() {
  group('the live over resets when the over ends', () {
    test('six legal balls move to lastOverBalls and clear thisOver', () {
      final e = _engine();
      _over(e, [0, 1, 2, 3, 4, 6]);

      expect(e.state.thisOverBalls, isEmpty,
          reason: 'over 1 is finished — the strip must start empty');
      expect(e.state.lastOverBalls, ['0', '1', '2', '3', '4', '6']);
      expect(e.state.lastOverNumber, 1);
      expect(e.state.completedOvers, 1);
    });

    test('the next over only contains its own balls', () {
      final e = _engine();
      _over(e, [1, 1, 1, 1, 1, 1]);
      e.setBowler('Servo'); // the "next bowler" dialog
      e.recordRuns(4);

      expect(e.state.thisOverBalls, ['4'],
          reason: 'ball 1 of over 2 — over 1 must not bleed in');
      expect(e.state.completedOvers, 1);
    });

    test('three overs in a row never accumulate', () {
      final e = _engine();
      for (var over = 0; over < 3; over++) {
        _over(e, [2, 2, 2, 2, 2, 2], bowlerNo: over);
        expect(e.state.thisOverBalls, isEmpty, reason: 'over ${over + 1}');
        expect(e.state.lastOverBalls.length, 6);
        expect(e.state.lastOverNumber, over + 1);
      }
      expect(e.state.completedOvers, 3);
      expect(e.state.legalBalls, 18);
    });

    test('an over with a wide keeps all seven tokens', () {
      final e = _engine();
      e.recordRuns(1);   // legal 1
      e.recordWide();    // not a legal ball
      _over(e, [1, 1, 1, 1, 1]); // legal balls 2-6 -> the over ends here
      e.setBowler('Bowler2'); // "Over complete! Next bowler"
      e.recordRuns(6); // first ball of over 2

      expect(e.state.lastOverBalls, ['1', 'WD', '1', '1', '1', '1', '1'],
          reason: 'seven tokens — nothing may be truncated like the old '
              '.take(6) did');
      expect(e.state.thisOverBalls, ['6']);
    });

    test('a wicket on the last ball still ends the over cleanly', () {
      final e = _engine();
      _over(e, [1, 1, 1, 1, 1]);
      e.recordWicket();
      e.confirmNewBatsman('New Bat');

      expect(e.state.thisOverBalls, isEmpty);
      expect(e.state.lastOverBalls, ['1', '1', '1', '1', '1', 'W']);
      expect(e.state.pendingNewBowler, isTrue,
          reason: 'wicket on the last ball still needs a new bowler');
    });
  });

  group('what the header shows', () {
    test('mid-over it is THIS OVER, numbered from completedOvers', () {
      final e = _engine();
      e.recordRuns(1);
      e.recordRuns(4);

      expect(e.state.visibleOverBalls, ['1', '4']);
      expect(e.state.showingCompletedOver, isFalse);
      expect(e.state.visibleOverNumber, 1);
    });

    test('between overs it is the completed over, kept under its number', () {
      final e = _engine();
      _over(e, [0, 1, 2, 3, 4, 6]);

      expect(e.state.showingCompletedOver, isTrue);
      expect(e.state.visibleOverBalls, ['0', '1', '2', '3', '4', '6']);
      expect(e.state.visibleOverNumber, 1,
          reason: 'the strip is over 1, not the empty over 2');
    });

    test('the first ball of the new over takes the strip back', () {
      final e = _engine();
      _over(e, [0, 1, 2, 3, 4, 6]);
      e.setBowler('Bowler2');
      e.recordRuns(3);

      expect(e.state.showingCompletedOver, isFalse);
      expect(e.state.visibleOverBalls, ['3']);
      expect(e.state.visibleOverNumber, 2);
    });

    test('a fresh innings shows nothing yet', () {
      final e = _engine();
      expect(e.state.visibleOverBalls, isEmpty);
      expect(e.state.showingCompletedOver, isFalse);
      expect(e.state.visibleOverNumber, 1);
    });
  });

  group('undo', () {
    test('undoing the last ball of an over restores that ball to the strip', () {
      final e = _engine();
      _over(e, [1, 1, 1, 1, 1, 4]);
      expect(e.state.thisOverBalls, isEmpty);

      e.undo();

      expect(e.state.thisOverBalls, ['1', '1', '1', '1', '1'],
          reason: 'back to 5 legal balls, 6th ball un-scored');
      expect(e.state.completedOvers, 0);
      expect(e.state.lastOverBalls, isEmpty);
    });

    test('undo across the over boundary puts the whole over back', () {
      final e = _engine();
      _over(e, [1, 1, 1, 1, 1, 1]);
      e.setBowler('Bowler2');
      e.recordRuns(2); // first ball of over 2
      expect(e.state.thisOverBalls, ['2']);

      e.undo();
      expect(e.state.thisOverBalls, isEmpty);
      expect(e.state.showingCompletedOver, isTrue);
      expect(e.state.visibleOverNumber, 1);
    });
  });

  group('OverStrip widget', () {
    Widget app(ScoringState state, {Locale locale = const Locale('en')}) =>
        MaterialApp(
          theme: AppTheme.light,
          locale: locale,
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          home: Scaffold(
            body: SizedBox(width: 360, child: OverStrip(state: state)),
          ),
        );

    testWidgets('mid-over shows THIS OVER and only the live over\'s balls',
        (tester) async {
      final e = _engine();
      await tester.pumpWidget(app(e.state));
      await tester.pump();
      expect(find.text('THIS OVER (1)'), findsOneWidget);
      expect(find.text('Ready to bowl'), findsOneWidget);
      expect(find.byType(ScoreBallChip), findsNothing);

      e.recordRuns(1);
      e.recordRuns(4);
      await tester.pumpWidget(app(e.state));
      await tester.pump();

      expect(find.text('THIS OVER (1)'), findsOneWidget);
      expect(find.byType(ScoreBallChip), findsNWidgets(2));
      expect(find.text('4'), findsOneWidget);
    });

    testWidgets('after the over the label is OVER 1, not a growing strip',
        (tester) async {
      final e = _engine();
      _over(e, [0, 1, 2, 3, 4, 6]);
      await tester.pumpWidget(app(e.state));
      await tester.pump();

      expect(tester.takeException(), isNull);
      expect(find.text('OVER 1'), findsOneWidget);
      expect(find.textContaining('THIS OVER'), findsNothing);
      expect(find.byType(ScoreBallChip), findsNWidgets(6));
    });

    testWidgets('the next over starts clean', (tester) async {
      final e = _engine();
      _over(e, [0, 1, 2, 3, 4, 6]);
      e.setBowler('Bowler2');
      e.recordRuns(2);
      await tester.pumpWidget(app(e.state));
      await tester.pump();

      expect(find.text('THIS OVER (2)'), findsOneWidget,
          reason: 'second over, one ball bowled');
      expect(find.byType(ScoreBallChip), findsNWidgets(1));
      expect(find.text('2'), findsOneWidget);
    });

    testWidgets('a 9-token over wraps instead of overflowing', (tester) async {
      // Six legal balls + two wides + a no-ball would be 9 chips in a narrow
      // row; the old Row + take(6) both clipped and dropped deliveries.
      const state = ScoringState(
        battingTeamName: 'BHMS',
        bowlingTeamName: 'FBI',
        totalOvers: 10,
        maxWickets: 10,
        thisOverBalls: ['1', 'WD', '4', 'NB2', 'W', 'B1', '6', 'LB2', '0'],
      );
      await tester.pumpWidget(app(state));
      await tester.pump();

      expect(tester.takeException(), isNull);
      expect(find.byType(ScoreBallChip), findsNWidgets(9),
          reason: 'every delivery stays visible');
    });

    testWidgets('Hindi and Tamil labels are translated', (tester) async {
      final e = _engine();
      _over(e, [1, 1, 1, 1, 1, 1]);

      await tester.pumpWidget(app(e.state, locale: const Locale('hi')));
      await tester.pump();
      expect(find.text('OVER 1'), findsNothing, reason: 'Hindi build');
      expect(find.text('ओवर 1'), findsOneWidget);

      await tester.pumpWidget(app(e.state, locale: const Locale('ta')));
      await tester.pump();
      expect(find.text('ஓவர் 1'), findsOneWidget);
    });
  });

  group('the exact match in the screenshot (30/0 after 2.0 overs)', () {
    test('the strip is over 2, not the innings\' first six balls', () {
      final e = _engine();
      // Over 1: 0,1,2,3,4,6 = 16  (the chips in the screenshot)
      _over(e, [0, 1, 2, 3, 4, 6]);
      // Over 2: 4,4,6,0,0,0 = 14  -> 30/0 in 2.0 overs
      _over(e, [4, 4, 6, 0, 0, 0], bowlerNo: 1);

      expect(e.state.totalRuns, 30);
      expect(e.state.completedOvers, 2);

      // Before the fix this list was ['0','1','2','3','4','6'] forever.
      expect(e.state.visibleOverBalls, ['4', '4', '6', '0', '0', '0'],
          reason: 'the strip must follow the innings, not freeze on over 1');
      expect(e.state.visibleOverBalls, isNot(['0', '1', '2', '3', '4', '6']));
      expect(e.state.showingCompletedOver, isTrue);
      expect(e.state.visibleOverNumber, 2);
    });
  });

  group('the 2.2-over screenshot (38/0 chasing 89)', () {
    testWidgets('shows only the live over: 2 chips, labelled THIS OVER (3)',
        (tester) async {
      // The screen in the report: TARGET 89, Need 51, 38/0 in 2.2 overs, and a
      // strip holding six chips (0,1,6,2,6,3 — the whole of over 1).
      // In this code that frame can only have TWO deliveries in the live over.
      const openingState = ScoringState(
        battingTeamName: 'NIGGA',
        bowlingTeamName: 'X',
        totalOvers: 20,
        maxWickets: 10,
        target: 89,
      );
      final e = ScoringEngine(openingState);
      e.setOpener('T');
      e.setSecondOpener('Ramesh');
      e.setBowler('B1');
      for (final r in [0, 1, 6, 2, 6, 3]) {
        e.recordRuns(r); // over 1 = 18
      }
      e.setBowler('Eas');
      for (final r in [6, 6, 2, 2, 1, 1]) {
        e.recordRuns(r); // over 2 = 18
      }
      e.setBowler('Eas2');
      e.recordRuns(1);
      e.recordRuns(1); // over 3, after 2 balls: 38/0 in 2.2

      expect(e.state.oversDisplay, '2.2');
      expect(e.state.totalRuns, 38);
      expect(e.state.visibleOverBalls, ['1', '1']);
      expect(e.state.visibleOverNumber, 3);

      await tester.pumpWidget(MaterialApp(
        theme: AppTheme.light,
        locale: const Locale('en'),
        localizationsDelegates: AppLocalizations.localizationsDelegates,
        supportedLocales: AppLocalizations.supportedLocales,
        home: Scaffold(
          body: SizedBox(width: 360, child: OverStrip(state: e.state)),
        ),
      ));
      await tester.pump();

      expect(find.byType(ScoreBallChip), findsNWidgets(2),
          reason: 'six chips at 2.2 overs means the build is not this code');
      expect(find.text('THIS OVER (3)'), findsOneWidget);
    });
  });
}
