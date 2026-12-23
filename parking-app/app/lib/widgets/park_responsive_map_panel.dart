import 'package:flutter/material.dart';

import '../design_system/design_system.dart';

enum ParkMapPanelPlacement { bottom, side }

/// Surface adaptative pour le contenu détaillé d'une carte.
///
/// Sur téléphone, elle reste bornée en hauteur au bas de la carte, et peut se
/// baisser pour la dégager. Sur grand écran ou téléphone en paysage, elle
/// devient un panneau latéral de 420 px.
class ParkResponsiveMapPanel extends StatelessWidget {
  const ParkResponsiveMapPanel({
    super.key,
    required this.child,
    this.sideAlignment = Alignment.centerLeft,
    this.aboveSheet,
    this.expanded = true,
    this.onExpandedChanged,
    this.onSettled,
    this.sheetKey,
  });

  /// Contenu de la fiche, en général un [ParkSheetContent].
  final Widget child;

  /// Clé posée sur la fiche elle-même, pour mesurer ce qu'elle recouvre.
  final Key? sheetKey;
  final Alignment sideAlignment;

  /// Fiche déployée, ou baissée pour laisser voir la carte. Sans effet en
  /// présentation latérale, où rien n'est caché.
  final bool expanded;

  /// Appelé quand on touche ou tire la poignée. Null : la fiche ne se baisse
  /// pas, et sa poignée n'est qu'un repère visuel.
  final ValueChanged<bool>? onExpandedChanged;

  /// Appelé quand la fiche a fini de se baisser ou de se déployer.
  final VoidCallback? onSettled;

  /// Élément flottant rendu au-dessus de la feuille basse, aligné à gauche
  /// (ex. attribution cartographique). Ignoré en présentation latérale.
  final Widget? aboveSheet;

  @override
  Widget build(BuildContext context) {
    return LayoutBuilder(
      builder: (context, constraints) {
        final size = constraints.biggest;
        final placement = ParkRadarBreakpoints.usesSidePanel(size)
            ? ParkMapPanelPlacement.side
            : ParkMapPanelPlacement.bottom;
        final panel = ParkMapPanelSurface(
          key: sheetKey,
          placement: placement,
          expanded: expanded,
          onExpandedChanged: onExpandedChanged,
          onSettled: onSettled,
          child: child,
        );

        if (placement == ParkMapPanelPlacement.side) {
          return Align(
            key: const ValueKey('park-map-panel-side'),
            alignment: sideAlignment,
            child: SafeArea(
              minimum: const EdgeInsets.all(ParkRadarSpacing.lg),
              child: SizedBox(
                width: ParkRadarBreakpoints.panelMaxWidth,
                child: panel,
              ),
            ),
          );
        }

        return Align(
          key: const ValueKey('park-map-panel-bottom'),
          alignment: Alignment.bottomCenter,
          child: SafeArea(
            top: false,
            minimum: const EdgeInsets.fromLTRB(
              ParkRadarSpacing.sm,
              0,
              ParkRadarSpacing.sm,
              ParkRadarSpacing.sm,
            ),
            child: ConstrainedBox(
              constraints: BoxConstraints(
                maxWidth: 640,
                maxHeight: size.height * 0.58,
              ),
              child: aboveSheet == null
                  ? panel
                  : Column(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Align(
                          alignment: Alignment.centerLeft,
                          child: aboveSheet,
                        ),
                        const SizedBox(height: ParkRadarSpacing.xxs),
                        Flexible(child: panel),
                      ],
                    ),
            ),
          ),
        );
      },
    );
  }
}

/// Dit à [ParkSheetContent] si la fiche qui le porte est déployée.
class _SheetScope extends InheritedWidget {
  const _SheetScope({
    required this.expanded,
    required this.onSettled,
    required super.child,
  });

  final bool expanded;
  final VoidCallback? onSettled;

  static _SheetScope? of(BuildContext context) =>
      context.dependOnInheritedWidgetOfExactType<_SheetScope>();

  @override
  bool updateShouldNotify(_SheetScope oldWidget) =>
      expanded != oldWidget.expanded;
}

/// Surface thémée d'une fiche posée sur la carte, avec sa poignée.
class ParkMapPanelSurface extends StatefulWidget {
  const ParkMapPanelSurface({
    super.key,
    required this.child,
    this.placement = ParkMapPanelPlacement.bottom,
    this.expanded = true,
    this.onExpandedChanged,
    this.onSettled,
  });

  final Widget child;
  final ParkMapPanelPlacement placement;
  final bool expanded;
  final ValueChanged<bool>? onExpandedChanged;
  final VoidCallback? onSettled;

  @override
  State<ParkMapPanelSurface> createState() => _ParkMapPanelSurfaceState();
}

class _ParkMapPanelSurfaceState extends State<ParkMapPanelSurface> {
  /// Course du doigt au-delà de laquelle la fiche change d'état.
  static const double _dragThreshold = 28;

  double _dragged = 0;

  bool get _canMove =>
      widget.onExpandedChanged != null &&
      widget.placement == ParkMapPanelPlacement.bottom;

  void _setExpanded(bool expanded) {
    if (_canMove && expanded != widget.expanded) {
      widget.onExpandedChanged!(expanded);
    }
  }

  void _onDragEnd(DragEndDetails details) {
    final velocity = details.primaryVelocity ?? 0;
    if (_dragged > _dragThreshold || velocity > 400) {
      _setExpanded(false);
    } else if (_dragged < -_dragThreshold || velocity < -400) {
      _setExpanded(true);
    }
  }

  /// Tirer vers le bas une liste déjà en haut baisse la fiche, comme dans
  /// les applications de cartes.
  bool _onScroll(ScrollNotification notification) {
    if (notification.metrics.axis != Axis.vertical) return false;
    final pulled = switch (notification) {
      // iOS : la liste dépasse son début sous le doigt.
      ScrollUpdateNotification(:final metrics, :final dragDetails?)
          when dragDetails.delta.dy > 0 =>
        metrics.minScrollExtent - metrics.pixels,
      // Android, web : elle s'arrête net et signale le dépassement.
      OverscrollNotification(:final overscroll, dragDetails: _?) =>
        overscroll < -8 ? _dragThreshold + 1 : 0.0,
      _ => 0.0,
    };
    if (pulled > _dragThreshold) _setExpanded(false);
    return false;
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final isDark = theme.brightness == Brightness.dark;
    final isBottom = widget.placement == ParkMapPanelPlacement.bottom;
    final borderRadius = isBottom ? ParkRadarRadii.sheet : ParkRadarRadii.panel;
    final expanded = !isBottom || widget.expanded;

    Widget content = _SheetScope(
      expanded: expanded,
      onSettled: widget.onSettled,
      child: widget.child,
    );
    if (_canMove) {
      content = GestureDetector(
        behavior: HitTestBehavior.translucent,
        onVerticalDragStart: (_) => _dragged = 0,
        onVerticalDragUpdate: (details) => _dragged += details.delta.dy,
        onVerticalDragEnd: _onDragEnd,
        child: NotificationListener<ScrollNotification>(
          onNotification: _onScroll,
          child: content,
        ),
      );
    }

    return Container(
      decoration: BoxDecoration(
        borderRadius: borderRadius,
        gradient: LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          colors: isDark
              // surfaceContainerHigh -> surfaceContainerLow de la rampe ardoise.
              ? const [Color(0xFF1E293B), Color(0xFF131E33)]
              // Blanc -> crème de marque.
              : const [Color(0xFFFFFFFF), Color(0xFFFAF7F2)],
        ),
        border: Border.all(
          color: isDark
              ? Colors.white.withValues(alpha: 0.08)
              : const Color(0xFFE4E7EC),
        ),
        boxShadow: [
          BoxShadow(
            color: Colors.black.withValues(alpha: isDark ? 0.50 : 0.10),
            blurRadius: isDark ? 28 : 22,
            offset: const Offset(0, 10),
          ),
          BoxShadow(
            color: Colors.black.withValues(alpha: isDark ? 0.35 : 0.05),
            blurRadius: 4,
            offset: const Offset(0, 2),
          ),
        ],
      ),
      child: ClipRRect(
        borderRadius: borderRadius,
        child: Material(
          type: MaterialType.transparency,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              if (isBottom)
                _GrabHandle(
                  expanded: widget.expanded,
                  onToggle: _canMove
                      ? () => _setExpanded(!widget.expanded)
                      : null,
                )
              else
                const SizedBox(height: ParkRadarSpacing.sm),
              Flexible(child: content),
            ],
          ),
        ),
      ),
    );
  }
}

/// Poignée de la fiche : la toucher la baisse ou la relève.
class _GrabHandle extends StatelessWidget {
  const _GrabHandle({required this.expanded, required this.onToggle});

  final bool expanded;
  final VoidCallback? onToggle;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final bar = Container(
      width: ParkRadarSizes.grabHandleWidth,
      height: ParkRadarSizes.grabHandleHeight,
      decoration: BoxDecoration(
        color: theme.colorScheme.outlineVariant.withValues(
          alpha: theme.brightness == Brightness.dark ? 0.9 : 0.8,
        ),
        borderRadius: ParkRadarRadii.pill,
      ),
    );
    if (onToggle == null) {
      return Padding(
        padding: const EdgeInsets.only(top: ParkRadarSpacing.xs),
        child: bar,
      );
    }
    return Semantics(
      button: true,
      label: expanded ? 'Réduire la fiche' : 'Agrandir la fiche',
      child: GestureDetector(
        key: const Key('sheet-handle'),
        behavior: HitTestBehavior.opaque,
        onTap: onToggle,
        // Toute la largeur répond, et un peu plus haut que la barre.
        child: SizedBox(
          width: double.infinity,
          height: 22,
          child: Center(child: bar),
        ),
      ),
    );
  }
}

/// Contenu d'une fiche : titre et actions restent en vue, le reste défile.
/// Fiche baissée, seuls le titre et les actions sont montrés.
///
/// Texte très agrandi, écran bas ou clavier ouvert : un titre figé ne
/// laisserait plus de place au reste. Il défile alors avec lui.
class ParkSheetContent extends StatelessWidget {
  const ParkSheetContent({
    super.key,
    this.header,
    required this.body,
    this.footer,
  });

  final Widget? header;
  final Widget body;
  final Widget? footer;

  static const _side = EdgeInsets.symmetric(horizontal: ParkRadarSpacing.md);

  /// Hauteur de fiche à partir de laquelle un titre figé laisse voir au moins
  /// une ligne du reste.
  static const double _fixedHeaderMinHeight = 250;

  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (context, constraints) => _content(
      context,
      isHeaderFixed:
          !ParkRadarBreakpoints.usesLargeText(context) &&
          constraints.maxHeight >= _fixedHeaderMinHeight,
    ),
  );

  Widget _content(BuildContext context, {required bool isHeaderFixed}) {
    final header = this.header;
    final footer = this.footer;
    final isHeaderScrolling = header != null && !isHeaderFixed;
    final scrollable = SingleChildScrollView(
      primary: false,
      padding: EdgeInsets.fromLTRB(
        ParkRadarSpacing.md,
        header == null ? ParkRadarSpacing.sm : 0,
        ParkRadarSpacing.md,
        footer == null ? ParkRadarSpacing.md : ParkRadarSpacing.xs,
      ),
      child: isHeaderScrolling
          ? Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                header,
                _SheetFold(
                  child: Padding(
                    padding: const EdgeInsets.only(top: 10),
                    child: body,
                  ),
                ),
              ],
            )
          : body,
    );
    if (header == null && footer == null) return scrollable;
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (header != null && isHeaderFixed)
          Padding(
            padding: _side.copyWith(top: ParkRadarSpacing.xxs, bottom: 10),
            child: header,
          ),
        if (isHeaderScrolling)
          Flexible(child: scrollable)
        else
          Flexible(child: _SheetFold(child: scrollable)),
        if (footer != null)
          Padding(
            padding: _side.copyWith(
              top: ParkRadarSpacing.xs,
              bottom: ParkRadarSpacing.sm,
            ),
            child: footer,
          ),
      ],
    );
  }
}

/// Partie d'une fiche qui se replie quand on la baisse.
class _SheetFold extends StatelessWidget {
  const _SheetFold({required this.child});

  final Widget child;

  @override
  Widget build(BuildContext context) {
    final scope = _SheetScope.of(context);
    final expanded = scope?.expanded ?? true;
    return ClipRect(
      child: AnimatedAlign(
        duration: MediaQuery.disableAnimationsOf(context)
            ? Duration.zero
            : ParkRadarMotion.panel,
        curve: ParkRadarMotion.enter,
        alignment: Alignment.topCenter,
        heightFactor: expanded ? 1 : 0,
        onEnd: scope?.onSettled,
        child: ExcludeFocus(
          excluding: !expanded,
          child: ExcludeSemantics(excluding: !expanded, child: child),
        ),
      ),
    );
  }
}

/// Gouttières et largeur maximale communes aux overlays supérieurs de carte.
class ParkMapOverlayShell extends StatelessWidget {
  const ParkMapOverlayShell({
    super.key,
    required this.child,
    this.maxWidth = ParkRadarBreakpoints.searchMaxWidth,
  });

  final Widget child;
  final double maxWidth;

  @override
  Widget build(BuildContext context) {
    return LayoutBuilder(
      builder: (context, constraints) {
        final horizontal = constraints.maxWidth >= ParkRadarBreakpoints.desktop
            ? ParkRadarSpacing.lg
            // 16 dp : la pilule flotte, elle ne touche plus les bords.
            : ParkRadarSpacing.md;
        return SafeArea(
          bottom: false,
          minimum: EdgeInsets.only(
            left: horizontal,
            right: horizontal,
            top: ParkRadarSpacing.xs, // 8 dp sous la status bar, façon Waze
            bottom: ParkRadarSpacing.sm,
          ),
          child: Align(
            alignment: Alignment.topCenter,
            child: ConstrainedBox(
              constraints: BoxConstraints(maxWidth: maxWidth),
              child: child,
            ),
          ),
        );
      },
    );
  }
}
