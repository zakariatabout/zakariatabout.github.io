import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../design_system/park_radar_tokens.dart';

/// Ce qu'on peut faire depuis une fiche.
@immutable
class ParkAction {
  const ParkAction({
    required this.icon,
    required this.label,
    required this.onTap,
    this.semanticsLabel,
    this.isBusy = false,
  });

  final IconData icon;

  /// Deux ou trois mots.
  final String label;

  /// Ce que dit un lecteur d'écran, quand [label] seul ne suffit pas.
  final String? semanticsLabel;

  /// Null : pas maintenant.
  final VoidCallback? onTap;
  final bool isBusy;

  Widget buildIcon({double? size, Color? color}) => isBusy
      ? SizedBox.square(
          dimension: size ?? 18,
          child: const CircularProgressIndicator(strokeWidth: 2),
        )
      : Icon(icon, size: size, color: color);
}

/// L'action du moment, sur toute la largeur.
class ParkMainAction extends StatelessWidget {
  const ParkMainAction(this.action, {super.key, this.isQuiet = false});

  final ParkAction action;

  /// Vrai si rien ne presse : le bouton n'attire pas l'œil.
  final bool isQuiet;

  @override
  Widget build(BuildContext context) {
    final onPressed = action.isBusy ? null : action.onTap;
    final icon = action.buildIcon();
    final label = Text(
      action.label,
      semanticsLabel: action.semanticsLabel,
      textAlign: TextAlign.center,
    );
    return isQuiet
        ? FilledButton.tonalIcon(onPressed: onPressed, icon: icon, label: label)
        : FilledButton.icon(onPressed: onPressed, icon: icon, label: label);
  }
}

/// Les autres, en cases égales : une icône, deux mots, un geste.
class ParkActionGrid extends StatelessWidget {
  const ParkActionGrid(this.actions, {super.key});

  final List<ParkAction> actions;

  static const _gap = ParkRadarSpacing.xs;
  static const double _narrowest = 78;

  @override
  Widget build(BuildContext context) {
    if (actions.isEmpty) return const SizedBox.shrink();
    return LayoutBuilder(
      builder: (context, constraints) {
        final narrowest =
            _narrowest * math.max(1, MediaQuery.textScalerOf(context).scale(1));
        final fitting = math.max(
          1,
          ((constraints.maxWidth + _gap) / (narrowest + _gap)).floor(),
        );
        // Cinq cases font trois et deux, pas quatre et une.
        final rows = (actions.length / fitting).ceil();
        final columns = (actions.length / rows).ceil();
        return Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            for (var start = 0; start < actions.length; start += columns)
              Padding(
                padding: EdgeInsets.only(top: start == 0 ? 0 : _gap),
                child: IntrinsicHeight(
                  child: Row(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      for (
                        var index = start;
                        index < math.min(start + columns, actions.length);
                        index++
                      ) ...[
                        if (index > start) const SizedBox(width: _gap),
                        Expanded(child: _ActionTile(actions[index])),
                      ],
                    ],
                  ),
                ),
              ),
          ],
        );
      },
    );
  }
}

class _ActionTile extends StatelessWidget {
  const _ActionTile(this.action);

  final ParkAction action;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final onTap = action.isBusy ? null : action.onTap;
    return Semantics(
      button: true,
      enabled: onTap != null,
      label: action.semanticsLabel,
      excludeSemantics: action.semanticsLabel != null,
      onTap: action.semanticsLabel == null ? null : onTap,
      child: Material(
        color: scheme.primary.withValues(alpha: 0.08),
        borderRadius: ParkRadarRadii.card,
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          onTap: onTap,
          child: Padding(
            padding: const EdgeInsets.fromLTRB(4, 10, 4, 9),
            child: Column(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                action.buildIcon(size: 22, color: scheme.primary),
                const SizedBox(height: 5),
                Text(
                  action.label,
                  textAlign: TextAlign.center,
                  style: theme.textTheme.bodySmall?.copyWith(
                    color: scheme.onSurface,
                    fontWeight: FontWeight.w600,
                    height: 1.2,
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// Prix par durée, en cases côte à côte : « 1 h / 6 € », « 2 h / 12 € »…
class ParkPriceGrid extends StatelessWidget {
  const ParkPriceGrid(this.title, this.prices, {super.key});

  final String title;
  final List<(String, String)> prices;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(title, style: theme.textTheme.labelLarge),
        const SizedBox(height: 6),
        Wrap(
          spacing: 6,
          runSpacing: 6,
          children: [
            for (final (label, price) in prices)
              Container(
                constraints: const BoxConstraints(minWidth: 62),
                padding: const EdgeInsets.symmetric(
                  horizontal: 10,
                  vertical: 7,
                ),
                decoration: BoxDecoration(
                  color: scheme.onSurface.withValues(alpha: 0.05),
                  borderRadius: ParkRadarRadii.control,
                ),
                child: Text.rich(
                  TextSpan(
                    text: '$label\n',
                    style: theme.textTheme.bodySmall?.copyWith(
                      color: scheme.onSurfaceVariant,
                    ),
                    children: [
                      TextSpan(
                        text: price,
                        style: theme.textTheme.bodyLarge?.copyWith(
                          fontWeight: FontWeight.w700,
                          fontFeatures: const [FontFeature.tabularFigures()],
                        ),
                      ),
                    ],
                  ),
                  textAlign: TextAlign.center,
                ),
              ),
          ],
        ),
      ],
    );
  }
}

/// Une précision, précédée de son symbole.
class ParkFact extends StatelessWidget {
  const ParkFact(this.icon, this.text, {super.key});

  final IconData icon;
  final String text;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 4),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Padding(
            padding: const EdgeInsets.only(top: 1),
            child: Icon(
              icon,
              size: 19,
              color: theme.colorScheme.onSurfaceVariant,
            ),
          ),
          const SizedBox(width: 10),
          Expanded(child: Text(text, style: theme.textTheme.bodyMedium)),
        ],
      ),
    );
  }
}
