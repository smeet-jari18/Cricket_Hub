import 'package:cricket_hub/core/app_theme.dart';
import 'package:cricket_hub/l10n/generated/app_localizations.dart';
import 'package:cricket_hub/models/team_model.dart';
import 'package:cricket_hub/widgets/team_dropdown.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

/// The crash this widget removes:
///
///   There should be exactly one item with [DropdownButton]'s value:
///   Instance of 'Team'.
///
/// `Team` has no `==`, and a `StreamBuilder<List<Team>>` builds new instances
/// on every emit. So these tests always feed *fresh* `Team` objects with the
/// same ids — the precise situation that used to blow up the "Setup a match"
/// page after a team was selected.

Team _team(String id, String name, {String city = 'Ahmedabad'}) => Team(
      id: id,
      teamName: name,
      city: city,
      adminUid: 'u1',
    );

Widget _app({
  required List<Team> teams,
  String? selectedId,
  String? excludeId,
  ValueChanged<String?>? onChanged,
}) =>
    MaterialApp(
      theme: AppTheme.light,
      locale: const Locale('en'),
      localizationsDelegates: AppLocalizations.localizationsDelegates,
      supportedLocales: AppLocalizations.supportedLocales,
      home: Scaffold(
        body: Padding(
          padding: const EdgeInsets.all(16),
          child: TeamDropdown(
            label: 'Side A',
            teams: teams,
            selectedId: selectedId,
            excludeId: excludeId,
            onChanged: onChanged ?? (_) {},
          ),
        ),
      ),
    );

void main() {
  group('choicesFor', () {
    test('keeps one item per id — duplicate documents cannot crash the menu',
        () {
      final choices = TeamDropdown.choicesFor(
        teams: [
          _team('t1', 'Lions'),
          _team('t1', 'Lions'),
          _team('t2', 'Tigers'),
        ],
      );
      expect(choices.map((t) => t.id), ['t1', 't2']);
    });

    test('hides the team already picked on the other side', () {
      final choices = TeamDropdown.choicesFor(
        teams: [_team('t1', 'Lions'), _team('t2', 'Tigers')],
        excludeId: 't1',
      );
      expect(choices.map((t) => t.id), ['t2']);
    });

    test('drops documents with no id and sorts by name', () {
      final choices = TeamDropdown.choicesFor(
        teams: [
          _team('t3', 'Zebras'),
          _team('', 'No id'),
          _team('t1', 'alpha'),
          _team('t2', 'Beta'),
        ],
      );
      expect(choices.map((t) => t.teamName), ['alpha', 'Beta', 'Zebras']);
    });
  });

  group('valueFor', () {
    final choices = [
      _team('t1', 'Lions'),
      _team('t2', 'Tigers'),
    ];

    test('keeps an id that is still selectable', () {
      expect(TeamDropdown.valueFor(choices: choices, selectedId: 't2'), 't2');
    });

    test('returns null for a deleted team instead of an unfindable value', () {
      expect(TeamDropdown.valueFor(choices: choices, selectedId: 'gone'), isNull);
    });

    test('returns null when nothing is selected', () {
      expect(TeamDropdown.valueFor(choices: choices, selectedId: null), isNull);
    });
  });

  group('resolve', () {
    test('finds the team by id', () {
      final teams = [_team('t1', 'Lions'), _team('t2', 'Tigers')];
      expect(TeamDropdown.resolve(teams, 't2')?.teamName, 'Tigers');
    });

    test('returns null when the team is gone', () {
      expect(TeamDropdown.resolve([_team('t1', 'Lions')], 't2'), isNull);
    });
  });

  group('the widget survives what used to crash it', () {
    testWidgets('a stream re-emit with new Team instances keeps the selection',
        (tester) async {
      await tester.pumpWidget(_app(
        teams: [_team('t1', 'Lions'), _team('t2', 'Tigers')],
        selectedId: 't1',
      ));
      await tester.pump();
      expect(tester.takeException(), isNull);
      expect(find.text('Lions · Ahmedabad'), findsOneWidget);

      // Same documents, brand-new objects — every Firestore snapshot does this.
      await tester.pumpWidget(_app(
        teams: [
          _team('t1', 'Lions', city: 'Surat'),
          _team('t2', 'Tigers'),
        ],
        selectedId: 't1',
      ));
      await tester.pump();

      expect(tester.takeException(), isNull,
          reason: 'this was the red screen on "Setup a match"');
      expect(find.text('Lions · Surat'), findsOneWidget);
    });

    testWidgets('the selected team being deleted is not a crash',
        (tester) async {
      await tester.pumpWidget(_app(
        teams: [_team('t1', 'Lions'), _team('t2', 'Tigers')],
        selectedId: 't1',
      ));
      await tester.pump();

      await tester.pumpWidget(_app(
        teams: [_team('t2', 'Tigers')],
        selectedId: 't1', // stale id — the team is gone
      ));
      await tester.pump();

      expect(tester.takeException(), isNull);
      expect(find.text('Select a team'), findsOneWidget);
    });

    testWidgets('duplicate ids render one item', (tester) async {
      await tester.pumpWidget(_app(
        teams: [_team('t1', 'Lions'), _team('t1', 'Lions')],
        selectedId: 't1',
      ));
      await tester.pump();

      expect(tester.takeException(), isNull);
      expect(find.text('Lions · Ahmedabad'), findsOneWidget);
    });

    testWidgets('an empty list shows a hint and is disabled', (tester) async {
      await tester.pumpWidget(_app(teams: const []));
      await tester.pump();

      expect(tester.takeException(), isNull);
      expect(find.text('No teams available'), findsOneWidget);
      final field = tester.widget<DropdownButtonFormField<String>>(
        find.byType(DropdownButtonFormField<String>),
      );
      expect(field.onChanged, isNull);
    });

    testWidgets('picking a team reports its id, not an object', (tester) async {
      String? picked;
      await tester.pumpWidget(_app(
        teams: [_team('t1', 'Lions'), _team('t2', 'Tigers')],
        onChanged: (id) => picked = id,
      ));
      await tester.pump();

      await tester.tap(find.byType(DropdownButtonFormField<String>));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 350));
      await tester.tap(find.text('Tigers · Ahmedabad').last);
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 350));

      expect(tester.takeException(), isNull);
      expect(picked, 't2');
    });

    testWidgets('Hindi and Tamil hints are localized', (tester) async {
      for (final code in const ['hi', 'ta']) {
        await tester.pumpWidget(
          MaterialApp(
            theme: AppTheme.light,
            locale: Locale(code),
            localizationsDelegates: AppLocalizations.localizationsDelegates,
            supportedLocales: AppLocalizations.supportedLocales,
            home: Scaffold(
              body: TeamDropdown(
                label: 'Side A',
                teams: const [],
                selectedId: null,
                onChanged: (_) {},
              ),
            ),
          ),
        );
        await tester.pump();
        expect(tester.takeException(), isNull, reason: code);
        expect(find.text('No teams available'), findsNothing, reason: code);
      }
    });
  });
}
