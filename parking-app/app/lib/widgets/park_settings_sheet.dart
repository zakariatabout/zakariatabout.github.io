import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';

import '../design_system/design_system.dart';
import '../services/app_settings_store.dart';

/// Feuille de réglages : véhicule, carte PMR, guidage vocal, relief, puis
/// l'accès à « À propos, sources et vos données ».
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
              Text('Réglages', style: theme.textTheme.titleLarge),
              const SizedBox(height: ParkRadarSpacing.sm),
              Text('Mon véhicule', style: theme.textTheme.titleMedium),
              const SizedBox(height: ParkRadarSpacing.xs),
              // RadioListTile plutôt qu'un contrôle segmenté : trois libellés
              // longs ne tiennent pas côte à côte sur un petit écran ou en
              // texte agrandi.
              RadioGroup<VehicleProfile>(
                groupValue: _settings.vehicle,
                onChanged: (value) {
                  if (value != null) {
                    _update(_settings.copyWith(vehicle: value));
                  }
                },
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    for (final vehicle in VehicleProfile.values)
                      RadioListTile<VehicleProfile>(
                        value: vehicle,
                        contentPadding: EdgeInsets.zero,
                        title: Text(vehicle.label),
                        subtitle: switch (vehicle) {
                          VehicleProfile.car => null,
                          VehicleProfile.motorbike => const Text(
                            'Tarif et emplacements deux-roues motorisés',
                          ),
                          VehicleProfile.heavy => const Text(
                            'Mêmes emplacements qu’une voiture ; à Paris, '
                            'tarif spécifique',
                          ),
                        },
                      ),
                  ],
                ),
              ),
              if (_settings.vehicle == VehicleProfile.heavy)
                Padding(
                  padding: const EdgeInsets.only(bottom: ParkRadarSpacing.xs),
                  child: Row(
                    children: [
                      Expanded(
                        child: Text(
                          'À Paris, le tarif «\u00A0véhicule lourd\u00A0» dépend du poids '
                          'et de la motorisation : vérifiez votre cas auprès de '
                          'la Ville.',
                          style: muted,
                        ),
                      ),
                      if (widget.onOpenTariffRules != null)
                        IconButton(
                          tooltip: 'Tarifs officiels',
                          icon: const Icon(Icons.open_in_new),
                          onPressed: widget.onOpenTariffRules,
                        ),
                    ],
                  ),
                ),
              const Divider(),
              SwitchListTile(
                contentPadding: EdgeInsets.zero,
                value: _settings.hasPmrPermit,
                onChanged: _settings.vehicle == VehicleProfile.motorbike
                    ? null
                    : (value) =>
                          _update(_settings.copyWith(hasPmrPermit: value)),
                title: const Text('Carte mobilité inclusion'),
                subtitle: const Text(
                  'Mention «\u00A0stationnement\u00A0» : emplacements réservés inclus, '
                  'voirie gratuite à Paris. Ailleurs, les droits varient',
                ),
              ),
              SwitchListTile(
                contentPadding: EdgeInsets.zero,
                value: !_settings.voiceMuted,
                onChanged: (value) =>
                    _update(_settings.copyWith(voiceMuted: !value)),
                title: const Text('Guidage vocal'),
                subtitle: const Text(
                  'Annonce les manœuvres et les rues où chercher',
                ),
              ),
              if (!_settings.voiceMuted && widget.onChooseVoice != null)
                ListTile(
                  contentPadding: EdgeInsets.zero,
                  minTileHeight: ParkRadarSizes.minimumTouchTarget,
                  title: const Text('Voix et débit'),
                  subtitle: const Text('Écouter et choisir'),
                  trailing: const Icon(Icons.chevron_right),
                  onTap: _chooseVoice,
                ),
              SwitchListTile(
                contentPadding: EdgeInsets.zero,
                value: !_settings.prefersFlatMap,
                onChanged: (value) =>
                    _update(_settings.copyWith(prefersFlatMap: !value)),
                title: const Text('Ville en 3D'),
                subtitle: const Text(
                  'Immeubles en relief sur la carte et pendant la conduite',
                ),
              ),
              const Divider(),
              if (widget.onAbout != null)
                ListTile(
                  contentPadding: EdgeInsets.zero,
                  minTileHeight: ParkRadarSizes.minimumTouchTarget,
                  leading: const Icon(Icons.info_outline),
                  title: const Text('À propos, sources et vos données'),
                  trailing: const Icon(Icons.chevron_right),
                  onTap: widget.onAbout,
                ),
              if (widget.onEraseData != null)
                ListTile(
                  contentPadding: EdgeInsets.zero,
                  minTileHeight: ParkRadarSizes.minimumTouchTarget,
                  leading: const Icon(Icons.delete_outline),
                  title: const Text('Effacer mes données locales'),
                  onTap: widget.onEraseData,
                ),
              const SizedBox(height: ParkRadarSpacing.xs),
              Text(
                'ParkRadar ${widget.version} · Vos réglages, lieux et '
                'stationnements restent sur cet appareil.',
                style: muted,
              ),
            ],
          ),
        ),
      ),
    );
  }
}
