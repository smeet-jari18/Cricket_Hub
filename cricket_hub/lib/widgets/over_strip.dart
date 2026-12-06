import 'package:flutter/material.dart';

import '../core/app_theme.dart';
import '../l10n/generated/app_localizations.dart';
import '../providers/scoring_engine.dart';

/// The "THIS OVER" strip above the bowler line.
///
/// Rules it encodes (all of them were wrong or missing before):
///
///   * it shows **one over**, never the innings — the engine clears the live
///     over the moment the 6th legal ball is bowled;
///   * between overs it keeps showing the over that just finished, under its
///     own number ("OVER 1"), so the last delivery does not disappear while
///     the scorer picks the next bowler;
///   * nothing is truncated: an over with wides/no-balls has more than six
///     tokens, so the chips **wrap** instead of being clipped;
///   * a fresh innings says "Ready to bowl" instead of drawing an empty box.
class OverStrip extends StatelessWidget {
  const OverStrip({super.key, required this.state});

  final ScoringState state;

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final balls = state.visibleOverBalls;

    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Padding(
          padding: const EdgeInsets.only(top: 5),
          child: Text(
            // The live label carries the over number on purpose: it makes an
            // out-of-date build impossible to mistake for a bug. A strip that
            // says "THIS OVER" with no number is not this code.
            state.showingCompletedOver
                ? l10n.overNumberLabel(state.visibleOverNumber)
                : l10n.this_over_number(state.visibleOverNumber),
            style: TextStyle(
              // The completed-over label is brand teal so the switch from
              // "THIS OVER" to "OVER 1" is visible at a glance — grey-on-grey
              // made it look like nothing had changed.
              color: state.showingCompletedOver
                  ? AppTheme.primary
                  : AppTheme.textSecondary,
              fontSize: 9,
              fontWeight: FontWeight.w800,
              letterSpacing: 0.55,
            ),
          ),
        ),
        const SizedBox(width: 8),
        Expanded(
          child: balls.isEmpty
              ? Padding(
                  padding: const EdgeInsets.only(top: 4),
                  child: Text(
                    l10n.ready_to_bowl,
                    style: const TextStyle(
                      color: AppTheme.textSecondary,
                      fontSize: 10,
                    ),
                  ),
                )
              : Wrap(
                  spacing: 4,
                  runSpacing: 4,
                  children: [
                    for (final ball in balls) ScoreBallChip(token: ball),
                  ],
                ),
        ),
      ],
    );
  }
}

/// One delivery token: "0".."6", "WD", "NB4", "B2", "LB1", "W".
class ScoreBallChip extends StatelessWidget {
  const ScoreBallChip({super.key, required this.token});

  final String token;

  @override
  Widget build(BuildContext context) {
    final upper = token.toUpperCase();
    final isWicket = upper == 'W';
    final isFour = token == '4';
    final isSix = token == '6';
    final isExtra = upper.startsWith('WD') ||
        upper.startsWith('NB') ||
        upper.startsWith('B') ||
        upper.startsWith('LB');
    final background = isWicket
        ? AppTheme.danger
        : isFour
            ? AppTheme.boundaryFour
            : isSix
                ? AppTheme.boundarySix
                : isExtra
                    ? AppTheme.accentContainer
                    : token == '0' || token == '.'
                        ? AppTheme.surfaceSoft
                        : AppTheme.primaryContainer;
    final foreground = isWicket || isSix
        ? Colors.white
        : isFour
            ? AppTheme.textPrimary
            : isExtra
                ? AppTheme.accentText
                : AppTheme.primary;

    return Container(
      width: 22,
      height: 22,
      alignment: Alignment.center,
      decoration: BoxDecoration(color: background, shape: BoxShape.circle),
      child: Text(
        token,
        maxLines: 1,
        style: TextStyle(
          color: foreground,
          fontSize: token.length > 2 ? 6 : (token.length > 1 ? 7 : 9),
          fontWeight: FontWeight.w800,
        ),
      ),
    );
  }
}
