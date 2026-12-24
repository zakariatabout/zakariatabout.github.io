import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:latlong2/latlong.dart';

import '../design_system/design_system.dart';
import '../l10n/l10n.dart';
import '../services/haptics_service.dart';
import '../services/street_photos.dart';

/// Un lieu tel qu'on le voit de la rue : un appui, et l'on regarde autour de
/// soi. Rien ne s'affiche là où il n'y a pas de photo.
///
/// Les places vides ou prises qu'on y voit l'étaient ce jour-là : elle dit
/// toujours que c'est une photo d'archive.
class ParkStreetPhoto extends StatefulWidget {
  const ParkStreetPhoto({
    super.key,
    required this.photos,
    required this.place,
    required this.name,
  });

  final StreetPhotos photos;
  final LatLng place;

  /// Ce qu'on vient y chercher : le parking, la borne.
  final String name;

  @override
  State<ParkStreetPhoto> createState() => _ParkStreetPhotoState();
}

class _ParkStreetPhotoState extends State<ParkStreetPhoto>
    with _LooksAround<ParkStreetPhoto> {
  Uint8List? _photo;
  bool _isAsked = false;

  Future<void> _ask(Size size, double pixelRatio) async {
    if (_isAsked) return;
    _isAsked = true;
    final photo = await widget.photos.photoAt(
      widget.place,
      size: size,
      pixelRatio: pixelRatio,
    );
    if (photo != null && mounted) setState(() => _photo = photo);
  }

  @override
  Widget build(BuildContext context) {
    // Sur un téléphone couché, la suite de la fiche d'abord.
    final height = (MediaQuery.sizeOf(context).height * 0.19).clamp(
      88.0,
      168.0,
    );
    final pixelRatio = MediaQuery.devicePixelRatioOf(context);
    return LayoutBuilder(
      builder: (context, constraints) {
        final width = constraints.maxWidth;
        unawaited(_ask(Size(width, height), pixelRatio));
        final photo = _photo;
        return _Unfolding(
          photo == null
              ? null
              : Padding(
                  padding: const EdgeInsets.only(top: ParkRadarSpacing.sm),
                  child: SizedBox(
                    width: width,
                    height: height,
                    child: _card(photo),
                  ),
                ),
        );
      },
    );
  }

  Widget _card(Uint8List photo) {
    void open() => _lookAround(widget.photos, widget.place);
    return Semantics(
      button: true,
      label: tr('{name}, photo d’archive depuis la rue', {'name': widget.name}),
      onTap: open,
      onTapHint: tr('regarder autour de soi'),
      excludeSemantics: true,
      child: ClipRRect(
        borderRadius: ParkRadarRadii.card,
        child: Stack(
          fit: StackFit.expand,
          children: [
            Image.memory(photo, fit: BoxFit.cover, gaplessPlayback: true),
            Align(
              alignment: Alignment.bottomLeft,
              child: Padding(
                padding: const EdgeInsets.all(ParkRadarSpacing.xs),
                child: _caption(),
              ),
            ),
            Material(
              type: MaterialType.transparency,
              child: InkWell(onTap: open),
            ),
          ],
        ),
      ),
    );
  }

  Widget _caption() {
    return MediaQuery.withClampedTextScaling(
      maxScaleFactor: 1.4,
      child: DecoratedBox(
        decoration: BoxDecoration(
          color: Colors.black.withValues(alpha: 0.62),
          borderRadius: BorderRadius.circular(20),
        ),
        child: Padding(
          padding: const EdgeInsets.fromLTRB(9, 5, 11, 5),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              if (_isOpening)
                const SizedBox.square(
                  dimension: 14,
                  child: CircularProgressIndicator(
                    strokeWidth: 2,
                    color: Colors.white,
                  ),
                )
              else
                const Icon(Icons.open_in_full, size: 14, color: Colors.white),
              const SizedBox(width: 6),
              Flexible(
                child: Text(
                  _hasFailed
                      ? tr('Photo indisponible pour l’instant')
                      : tr('Photo d’archive · Apple Plans'),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(
                    fontSize: 13,
                    height: 1.2,
                    fontWeight: FontWeight.w600,
                    color: Colors.white,
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// La même chose pour une rue. Son image montrerait la façade d'en face : une
/// ligne suffit, et l'on tourne la tête soi-même, jusqu'aux panneaux.
class ParkStreetLink extends StatefulWidget {
  const ParkStreetLink({super.key, required this.photos, required this.place});

  final StreetPhotos photos;
  final LatLng place;

  @override
  State<ParkStreetLink> createState() => _ParkStreetLinkState();
}

class _ParkStreetLinkState extends State<ParkStreetLink>
    with _LooksAround<ParkStreetLink> {
  bool _isSeen = false;

  @override
  void initState() {
    super.initState();
    unawaited(_ask());
  }

  Future<void> _ask() async {
    final isSeen = await widget.photos.sees(widget.place);
    if (isSeen && mounted) setState(() => _isSeen = true);
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final color = theme.colorScheme.primary;
    return _Unfolding(
      !_isSeen
          ? null
          : Material(
              type: MaterialType.transparency,
              child: InkWell(
                onTap: () => _lookAround(widget.photos, widget.place),
                borderRadius: ParkRadarRadii.control,
                child: ConstrainedBox(
                  constraints: const BoxConstraints(
                    minHeight: ParkRadarSizes.minimumTouchTarget,
                  ),
                  child: Row(
                    children: [
                      if (_isOpening)
                        const SizedBox.square(
                          dimension: 19,
                          child: CircularProgressIndicator(strokeWidth: 2),
                        )
                      else
                        Icon(Icons.threesixty, size: 19, color: color),
                      const SizedBox(width: 10),
                      Expanded(
                        child: Text(
                          _hasFailed
                              ? tr('Photo indisponible pour l’instant')
                              : tr('Voir la rue et ses panneaux en photo'),
                          style: theme.textTheme.bodyMedium?.copyWith(
                            fontWeight: FontWeight.w600,
                            color: color,
                          ),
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

mixin _LooksAround<T extends StatefulWidget> on State<T> {
  bool _isOpening = false;
  bool _hasFailed = false;

  Future<void> _lookAround(StreetPhotos photos, LatLng place) async {
    if (_isOpening) return;
    Haptics.selection();
    setState(() {
      _isOpening = true;
      _hasFailed = false;
    });
    final isOpen = await photos.lookAround(place);
    if (!mounted) return;
    setState(() {
      _isOpening = false;
      _hasFailed = !isOpen;
    });
  }
}

/// Se déplie quand il y a quelque chose à montrer : vers le haut dans une
/// fiche, dont les boutons ne bougent pas sous le doigt.
class _Unfolding extends StatelessWidget {
  const _Unfolding(this.child);

  final Widget? child;

  @override
  Widget build(BuildContext context) => AnimatedSize(
    duration: ParkRadarMotion.standard,
    curve: ParkRadarMotion.enter,
    alignment: Alignment.topCenter,
    child: child ?? const SizedBox(width: double.infinity),
  );
}
