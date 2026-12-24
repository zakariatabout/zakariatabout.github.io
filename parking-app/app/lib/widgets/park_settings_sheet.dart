import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';

import '../design_system/design_system.dart';
import '../l10n/l10n.dart';
import '../services/app_settings_store.dart';

/// Réglages, d'un coup d'œil : le véhicule en trois cases, puis une ligne par
/// choix, puis ce que l'app garde.
///
/// Chaque changement est remonté immédiatement par [onChanged] : pas de
/// bouton « Enregistrer » à oublier.
class ParkSettingsSheet extends StatefulWidget {
  const ParkSettingsSheet({
    super.key,
    required this.settings,
    required this.onChanged,
    required this.version,
    this.onChooseVoice,
    this.onAbout,
    this.onOpenTariffRules,
    this.onEraseData,
  });

  final AppSettings settings;
  final ValueChanged<AppSettings> onChanged;
  final String version;

  /// Ouvre le choix de la voix, et rend les réglages tels qu'ils en sortent.
  final AsyncValueGetter<AppSettings>? onChooseVoice;
  final VoidCallback? onAbout;

  /// Ouvre la page officielle des tarifs (définition du véhicule lourd).
  final VoidCallback? onOpenTariffRules;

  /// Efface toutes les données gardées sur l'appareil (après confirmation
  /// par l'appelant).
  final VoidCallback? onEraseData;

  @override
  State<ParkSettingsSheet> createState() => _ParkSettingsSheetState();
}

class _ParkSettingsSheetState extends State<ParkSettingsSheet> {
  late AppSettings _settings = widget.settings;

  void _update(AppSettings next) {
    setState(() => _settings = next);
    widget.onChanged(next);
  }

  Future<void> _chooseVoice() async {
    final settings = await widget.onChooseVoice!();
    if (mounted) setState(() => _settings = settings);
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final muted = theme.textTheme.bodySmall?.copyWith(
      color: theme.colorScheme.onSurfaceVariant,
    );
    return SafeArea(
      child: ConstrainedBox(
        constraints: BoxConstraints(
          maxHeight: MediaQuery.sizeOf(context).height * 0.78,
        ),
        // Feuille courte : une colonne défilante (et non une liste
        // paresseuse) garde toutes les lignes construites, donc atteignables
        // par les lecteurs d'écran et les tests.
        child: SingleChildScrollView(
          key: const Key('settings-sheet'),
          padding: const EdgeInsets.fromLTRB(
            ParkRadarSpacing.md,
            0,
            ParkRadarSpacing.md,
            ParkRadarSpacing.lg,
          ),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Text(tr('Réglages'), style: theme.textTheme.titleLarge),
              const SizedBox(height: ParkRadarSpacing.md),
              Text(tr('Mon véhicule'), style: theme.textTheme.labelLarge),
              const SizedBox(height: ParkRadarSpacing.xs),
              IntrinsicHeight(
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    for (final vehicle in VehicleProfile.values) ...[
                      if (vehicle != VehicleProfile.values.first)
                        const SizedBox(width: ParkRadarSpacing.xs),
                      Expanded(
                        child: _VehicleTile(
                          vehicle: vehicle,
                          isChosen: vehicle == _settings.vehicle,
                          onTap: () =>
                              _update(_settings.copyWith(vehicle: vehicle)),
                        ),
                      ),
                    ],
                  ],
                ),
              ),
              if (_settings.vehicle == VehicleProfile.heavy)
                Padding(
                  padding: const EdgeInsets.only(top: ParkRadarSpacing.xs),
                  child: Row(
                    children: [
                      Expanded(
                        child: Text(
                          tr(
                            'À Paris, ce tarif dépend du poids et de la '
                            'motorisation\u00A0: vérifiez votre cas auprès de la '
                            'Ville.',
                          ),
                          style: muted,
                        ),
                      ),
                      if (widget.onOpenTariffRules != null)
                        IconButton(
                          tooltip: tr('Tarifs officiels'),
                          icon: const Icon(Icons.open_in_new),
                          onPressed: widget.onOpenTariffRules,
                        ),
                    ],
                  ),
                ),
              const SizedBox(height: ParkRadarSpacing.sm),
              _SwitchRow(
                icon: Icons.accessible,
                title: tr('Carte mobilité inclusion'),
                detail: tr('Places réservées, et voirie gratuite à Paris'),
                value: _settings.hasPmrPermit,
                onChanged: _settings.vehicle == VehicleProfile.motorbike
                    ? null
                    : (value) =>
                          _update(_settings.copyWith(hasPmrPermit: value)),
              ),
              _SwitchRow(
                icon: Icons.volume_up_outlined,
                title: tr('Guidage vocal'),
                value: !_settings.voiceMuted,
                onChanged: (value) =>
                    _update(_settings.copyWith(voiceMuted: !value)),
              ),
              if (!_settings.voiceMuted && widget.onChooseVoice != null)
                _LinkRow(
                  icon: Icons.graphic_eq,
                  title: tr('Voix et débit'),
                  onTap: _chooseVoice,
                ),
              _SwitchRow(
                icon: Icons.location_city,
                title: tr('Ville en 3D'),
                value: !_settings.prefersFlatMap,
                onChanged: (value) =>
                    _update(_settings.copyWith(prefersFlatMap: !value)),
              ),
              _ChoiceRow(
                icon: Icons.translate,
                title: tr('Langue'),
                chosen: _settings.language,
                choices: {
                  null: tr('Celle du téléphone'),
                  for (final language in AppLanguage.values)
                    language: language.label,
                },
                onChosen: (language) =>
                    _update(_settings.copyWith(language: () => language)),
              ),
              _ChoiceRow(
                icon: Icons.straighten,
                title: tr('Distances'),
                chosen: _settings.units,
                choices: {
                  null: tr('Celles du téléphone'),
                  DistanceUnits.metric: tr('Mètres et kilomètres'),
                  DistanceUnits.feet: tr('Pieds et miles'),
                  DistanceUnits.yards: tr('Yards et miles'),
                },
                onChosen: (units) =>
                    _update(_settings.copyWith(units: () => units)),
              ),
              const Divider(height: ParkRadarSpacing.md),
              if (widget.onAbout != null)
                _LinkRow(
                  icon: Icons.info_outline,
                  title: tr('À propos, sources et vos données'),
                  onTap: widget.onAbout!,
                ),
              if (widget.onEraseData != null)
                _LinkRow(
                  icon: Icons.delete_outline,
                  title: tr('Effacer mes données locales'),
                  onTap: widget.onEraseData!,
                  opensMore: false,
                ),
              const SizedBox(height: ParkRadarSpacing.xs),
              Text(
                tr(
                  'ParkRadar {version} · Réglages et lieux restent sur '
                  'cet appareil.',
                  {'version': widget.version},
                ),
                style: muted,
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// Un véhicule, en case à toucher.
class _VehicleTile extends StatelessWidget {
  const _VehicleTile({
    required this.vehicle,
    required this.isChosen,
    required this.onTap,
  });

  final VehicleProfile vehicle;
  final bool isChosen;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final ink = isChosen ? scheme.onPrimaryContainer : scheme.onSurfaceVariant;
    return Semantics(
      inMutuallyExclusiveGroup: true,
      checked: isChosen,
      button: true,
      label: vehicle.label,
      excludeSemantics: true,
      onTap: onTap,
      child: AnimatedContainer(
        duration: ParkRadarMotion.standard,
        decoration: BoxDecoration(
          color: isChosen
              ? scheme.primaryContainer
              : scheme.onSurface.withValues(alpha: 0.05),
          borderRadius: ParkRadarRadii.card,
          border: Border.all(
            color: isChosen ? scheme.primary : Colors.transparent,
            width: 2,
          ),
        ),
        child: Material(
          type: MaterialType.transparency,
          child: InkWell(
            onTap: onTap,
            borderRadius: ParkRadarRadii.card,
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 12),
              child: Column(
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  Icon(switch (vehicle) {
                    VehicleProfile.car => Icons.directions_car_filled,
                    VehicleProfile.motorbike => Icons.two_wheeler,
                    VehicleProfile.heavy => Icons.airport_shuttle,
                  }, color: ink),
                  const SizedBox(height: 6),
                  Text(
                    vehicle.shortLabel,
                    textAlign: TextAlign.center,
                    style: theme.textTheme.labelMedium?.copyWith(
                      color: ink,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _SwitchRow extends StatelessWidget {
  const _SwitchRow({
    required this.icon,
    required this.title,
    required this.value,
    required this.onChanged,
    this.detail,
  });

  final IconData icon;
  final String title;
  final String? detail;
  final bool value;
  final ValueChanged<bool>? onChanged;

  @override
  Widget build(BuildContext context) => SwitchListTile(
    contentPadding: EdgeInsets.zero,
    secondary: Icon(icon),
    title: Text(title),
    subtitle: detail == null ? null : Text(detail!),
    value: value,
    onChanged: onChanged,
  );
}

/// Un réglage à plusieurs valeurs : l'actuelle se lit sous son nom, les autres
/// s'ouvrent dans un menu, sans quitter la fiche.
class _ChoiceRow<T extends Object> extends StatelessWidget {
  const _ChoiceRow({
    required this.icon,
    required this.title,
    required this.chosen,
    required this.choices,
    required this.onChosen,
  });

  final IconData icon;
  final String title;

  /// `null` : automatique.
  final T? chosen;
  final Map<T?, String> choices;
  final ValueChanged<T?> onChosen;

  @override
  Widget build(BuildContext context) => PopupMenuButton<(T?,)>(
    tooltip: title,
    position: PopupMenuPosition.under,
    initialValue: (chosen,),
    onSelected: (choice) => onChosen(choice.$1),
    itemBuilder: (context) => [
      for (final MapEntry(key: value, value: label) in choices.entries)
        CheckedPopupMenuItem(
          value: (value,),
          checked: value == chosen,
          child: Text(label),
        ),
    ],
    child: ListTile(
      contentPadding: EdgeInsets.zero,
      minTileHeight: ParkRadarSizes.minimumTouchTarget,
      leading: Icon(icon),
      title: Text(title),
      subtitle: Text(choices[chosen]!),
      trailing: const Icon(Icons.unfold_more),
    ),
  );
}

class _LinkRow extends StatelessWidget {
  const _LinkRow({
    required this.icon,
    required this.title,
    required this.onTap,
    this.opensMore = true,
  });

  final IconData icon;
  final String title;
  final VoidCallback onTap;

  /// Vrai si la ligne mène à une autre fiche.
  final bool opensMore;

  @override
  Widget build(BuildContext context) => ListTile(
    contentPadding: EdgeInsets.zero,
    minTileHeight: ParkRadarSizes.minimumTouchTarget,
    leading: Icon(icon),
    title: Text(title),
    trailing: opensMore ? const Icon(Icons.chevron_right) : null,
    onTap: onTap,
  );
}
