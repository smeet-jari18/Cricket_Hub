import 'package:flutter/material.dart';

import '../core/app_theme.dart';
import '../l10n/generated/app_localizations.dart';
import '../models/team_model.dart';

/// Team chooser that is keyed by **id**, never by the `Team` object.
///
/// Why this exists
/// ---------------
/// `Team` is a plain class with no `==`, so two reads of the same Firestore
/// document are *different* objects. A `StreamBuilder` re-emits on every
/// snapshot — including metadata-only and offline-cache events — and each emit
/// builds brand-new `Team` instances from `Team.fromFirestore`.
///
/// A `DropdownButton<Team>` holds the old instance as its value while its items
/// are new instances. Flutter then fails its own assertion:
///
///     There should be exactly one item with [DropdownButton]'s value:
///     Instance of 'Team'.
///     Either zero or 2 or more [DropdownMenuItem]s were detected with the
///     same value
///
/// ...and the user gets the red/grey error screen instead of the app.
///
/// Ids are `String`s, so they compare by value and survive any number of
/// re-emits. Three more failure modes are handled here, all of which used to be
/// possible crashes:
///
///   * the selected team is deleted (or filtered out) — the id is simply no
///     longer one of the choices, so the field falls back to the hint instead
///     of failing the assertion;
///   * the same team id appears twice in the list — items are de-duped, because
///     two items with one value is the other half of that same assertion;
///   * two teams share a name — both stay selectable (they differ by id).
///
/// Keep this widget for any model-backed dropdown: `DropdownButton<SomeModel>`
/// has the same problem for every model that does not implement `==`.
class TeamDropdown extends StatelessWidget {
  const TeamDropdown({
    super.key,
    required this.label,
    required this.teams,
    required this.selectedId,
    required this.onChanged,
    this.excludeId,
  });

  /// Field label above the dropdown.
  final String label;

  /// Every team the user can see (usually straight from the stream).
  final List<Team> teams;

  /// Id of the chosen team, or null for "nothing chosen".
  final String? selectedId;

  /// Id of the team already picked on the other side — hidden from this list.
  final String? excludeId;

  final ValueChanged<String?> onChanged;

  /// The exact list of teams this dropdown may offer, in a stable order.
  ///
  /// Sorted by name so the list does not jump around when Firestore re-emits
  /// the same documents; de-duped by id so one team can never produce two
  /// items with the same value.
  static List<Team> choicesFor({
    required List<Team> teams,
    String? excludeId,
  }) {
    final seen = <String>{};
    final choices = <Team>[];
    for (final team in teams) {
      // A document without an id cannot be selected or submitted.
      if (team.id.isEmpty) continue;
      if (team.id == excludeId) continue;
      if (!seen.add(team.id)) continue;
      choices.add(team);
    }
    choices.sort(
      (a, b) => a.teamName.toLowerCase().compareTo(b.teamName.toLowerCase()),
    );
    return choices;
  }

  /// The value to give the dropdown: [selectedId] only if it is still one of
  /// [choices], otherwise null.
  ///
  /// This single line is what keeps the Flutter assertion impossible: the
  /// widget never receives a value it cannot find among its own items.
  static String? valueFor({
    required List<Team> choices,
    required String? selectedId,
  }) {
    if (selectedId == null) return null;
    return choices.any((team) => team.id == selectedId) ? selectedId : null;
  }

  /// The chosen team itself, or null when the id is gone from [teams].
  /// Callers use this to decide whether the form is complete.
  static Team? resolve(List<Team> teams, String? id) {
    if (id == null) return null;
    for (final team in teams) {
      if (team.id == id) return team;
    }
    return null;
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final choices = choicesFor(teams: teams, excludeId: excludeId);
    final value = valueFor(choices: choices, selectedId: selectedId);

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          label,
          style: Theme.of(context)
              .textTheme
              .labelLarge
              ?.copyWith(color: AppTheme.textSecondary),
        ),
        const SizedBox(height: 7),
        DropdownButtonFormField<String>(
          // `initialValue` is re-synced by the FormField whenever it changes
          // (see _DropdownButtonFormFieldState.didUpdateWidget), so this stays
          // a controlled field: the displayed value is always `value` above.
          initialValue: value,
          isExpanded: true,
          hint: Text(
            choices.isEmpty ? l10n.no_teams_available : l10n.select_a_team,
          ),
          items: [
            for (final team in choices)
              DropdownMenuItem<String>(
                value: team.id,
                child: Text(
                  team.city.isEmpty
                      ? team.teamName
                      : '${team.teamName} · ${team.city}',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                ),
              ),
          ],
          onChanged: choices.isEmpty ? null : onChanged,
        ),
      ],
    );
  }
}
