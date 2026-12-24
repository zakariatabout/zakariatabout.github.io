import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/foundation.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';

import '../design_system/design_system.dart';
import '../l10n/l10n.dart';

enum ParkMapPanelPlacement { bottom, side }

/// Crans où s'arrête une fiche au bas d'un téléphone.
enum ParkSheetExtent {
  /// Le titre et les actions : la carte d'abord.
  low,

  /// La carte et la fiche, moitié-moitié.
  half,

  /// Une longue liste qu'on parcourt : il ne reste qu'un bord de carte.
  tall,
}

/// Surface adaptative pour le contenu détaillé d'une carte.
///
/// Sur téléphone, c'est une fiche au bas de la carte. Elle suit le doigt d'un
/// cran à l'autre : faire défiler une longue liste l'agrandit d'abord, la
/// tirer vers le bas la rend à la carte. Sur grand écran ou téléphone en
/// paysage, c'est un panneau latéral de 420 px.
class ParkResponsiveMapPanel extends StatefulWidget {
  const ParkResponsiveMapPanel({
    super.key,
    required this.child,
    this.sideAlignment = Alignment.centerLeft,
    this.aboveSheet,
    this.extent = ParkSheetExtent.half,
    this.onExtentChanged,
    this.canLower = true,
    this.onSettled,
    this.onResized,
    this.sheetKey,
  });

  /// Contenu de la fiche, en général un [ParkSheetContent].
  final Widget child;

  /// Clé posée sur la fiche elle-même, pour mesurer ce qu'elle recouvre.
  final Key? sheetKey;
  final Alignment sideAlignment;

  /// Sans effet en présentation latérale, où rien n'est caché.
  final ParkSheetExtent extent;

  /// Appelé quand un geste mène la fiche à un autre cran. Null : elle ne bouge
  /// pas, et sa poignée n'est qu'un repère visuel.
  final ValueChanged<ParkSheetExtent>? onExtentChanged;

  /// Faux si tout doit rester sous les yeux : elle peut grandir, pas se
  /// baisser.
  final bool canLower;

  /// Appelé quand la fiche s'arrête à un autre cran.
  final VoidCallback? onSettled;

  /// Appelé quand son contenu l'a fait grandir ou rétrécir sur place.
  final VoidCallback? onResized;

  /// Élément flottant rendu au-dessus de la feuille basse, aligné à gauche
  /// (ex. attribution cartographique). Ignoré en présentation latérale.
  final Widget? aboveSheet;

  /// Part de l'écran que la fiche, à mi-écran, ne dépasse jamais.
  static const double halfFraction = 0.58;

  @override
  State<ParkResponsiveMapPanel> createState() => ParkResponsiveMapPanelState();
}

class ParkResponsiveMapPanelState extends State<ParkResponsiveMapPanel>
    with SingleTickerProviderStateMixin {
  /// Part de l'écran à ne pas dépasser, à mi-écran puis agrandie.
  static const double _halfFraction = ParkResponsiveMapPanel.halfFraction;
  static const double _tallFraction = 0.76;

  /// Course et vitesse du doigt au-delà desquelles la fiche change de cran.
  static const double _dragThreshold = 28;
  static const double _flingVelocity = 400;

  final _frameKey = GlobalKey();

  /// De 0 (baissée) à 1 (mi-écran) puis 2 (agrandie).
  late final AnimationController _position;

  /// Contenus affichés : l'ancien reste le temps d'un fondu, le dernier est le
  /// bon.
  final List<_ParkSheetContentState> _contents = [];

  double _screenHeight = 0;
  bool _isSide = false;

  /// Cran de son dernier arrêt.
  late ParkSheetExtent _restedAt;

  // Le geste en cours.
  double _dragged = 0;
  double _foldRoom = 0;
  double _ceiling = 1;

  bool get _canMove => widget.onExtentChanged != null && !_isSide;

  /// Ce qui sépare encore la fiche de son cran, en pixels vers le haut.
  /// Agrandie, elle ne prend que ce qu'il faut à son contenu : sa hauteur
  /// finale n'est sûre qu'une fois arrêtée.
  double get remainingTravel {
    if (_isSide) return 0;
    final excess = _position.value > 1 && widget.extent != ParkSheetExtent.tall
        ? math.max(0.0, _heightOf(_frameKey) - _halfHeight)
        : 0.0;
    final target = widget.extent == ParkSheetExtent.low ? 0.0 : 1.0;
    final folds = target - math.min(1, _position.value);
    return folds * (_contents.lastOrNull?._foldRoom ?? 0) - excess;
  }

  double get _halfHeight => _screenHeight * _halfFraction;

  double get _stretchRoom => _screenHeight * (_tallFraction - _halfFraction);

  /// Ce que la fiche prend de plus qu'à mi-écran.
  double get _extraHeight =>
      _isSide ? 0 : math.max(0, _position.value - 1) * _stretchRoom;

  @override
  void initState() {
    super.initState();
    _restedAt = widget.extent;
    _position = AnimationController(
      vsync: this,
      upperBound: ParkSheetExtent.tall.index.toDouble(),
      value: widget.extent.index.toDouble(),
    );
  }

  @override
  void didUpdateWidget(ParkResponsiveMapPanel oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.extent != oldWidget.extent) _moveTo(widget.extent);
  }

  @override
  void dispose() {
    _resizing?.cancel();
    _position.dispose();
    super.dispose();
  }

  void _moveTo(ParkSheetExtent extent) {
    final target = extent.index.toDouble();
    if (MediaQuery.disableAnimationsOf(context)) {
      _position.value = target;
      _onRest();
      return;
    }
    _position
        .animateTo(
          target,
          duration: ParkRadarMotion.panel,
          curve: ParkRadarMotion.enter,
        )
        .then((_) => _onRest());
  }

  /// Sa hauteur finale ne se mesure qu'une fois cette image composée.
  void _onRest() => WidgetsBinding.instance.addPostFrameCallback((_) {
    if (!mounted || widget.extent == _restedAt) return;
    _restedAt = widget.extent;
    widget.onSettled?.call();
  });

  Timer? _resizing;

  /// Sa hauteur vient de changer. Entre deux crans, c'est elle qui bouge, pas
  /// son contenu.
  bool _onSizeChanged(SizeChangedLayoutNotification _) {
    _resizing?.cancel();
    _resizing = Timer(const Duration(milliseconds: 120), () {
      final isStill =
          !_position.isAnimating && _position.value == widget.extent.index;
      if (isStill) widget.onResized?.call();
    });
    return true;
  }

  /// Le doigt se pose : mesure ce que la fiche peut perdre et gagner.
  void _grab() {
    if (!_canMove) return;
    _position.stop();
    _dragged = 0;
    final content = _contents.lastOrNull;
    final hidden = content?._hiddenHeight ?? 0;
    _foldRoom = content?._foldRoom ?? 0;
    final folded = (1 - math.min(1, _position.value)) * _foldRoom;
    final whole = _heightOf(_frameKey) + folded + hidden;
    _ceiling = _stretchRoom <= 0
        ? 1
        : 1 + clampDouble((whole - _halfHeight) / _stretchRoom, 0, 1);
    // Une fiche courte n'occupe pas tout son cran : le doigt n'a pas à
    // parcourir un vide avant qu'elle bouge.
    if (_position.value > _ceiling) _position.value = _ceiling;
  }

  /// Suit le doigt de [dy] pixels, et rend ce qu'elle n'a pas pu prendre.
  double _follow(double dy) {
    if (!_canMove) return dy;
    final left = _followToStop(dy);
    // Un même geste peut passer d'un cran à l'autre.
    final rest = left == dy ? left : _followToStop(left);
    _dragged += dy - rest;
    return rest.abs() < precisionErrorTolerance ? 0 : rest;
  }

  double _followToStop(double dy) {
    final from = _position.value;
    final isStretching = from > 1 || (from == 1 && dy < 0);
    final room = isStretching ? _stretchRoom : _foldRoom;
    if (room <= 0 || (!isStretching && !widget.canLower)) return dy;
    final to = isStretching
        ? clampDouble(from - dy / room, 1, math.max(1, _ceiling))
        : clampDouble(from - dy / room, 0, 1);
    _position.value = to;
    return dy - (from - to) * room;
  }

  /// Le doigt se lève : la fiche va au cran vers lequel il allait. Vrai si
  /// elle a pris le geste.
  bool _release(double velocity) {
    if (!_canMove) return false;
    final position = _position.value;
    final isFling = velocity.abs() > _flingVelocity;
    final direction = isFling
        ? velocity
        : _dragged.abs() > _dragThreshold
        ? _dragged
        : 0.0;
    final stop = direction > 0
        ? position.floor()
        : direction < 0
        ? position.ceil()
        : position.round();
    _settle(ParkSheetExtent.values[stop]);
    return position != position.roundToDouble();
  }

  void _settle(ParkSheetExtent extent) {
    if (extent == widget.extent) {
      _moveTo(extent);
    } else {
      widget.onExtentChanged!(extent);
    }
  }

  void _toggle() {
    _grab();
    _settle(
      _position.value != 1
          ? ParkSheetExtent.half
          : widget.canLower
          ? ParkSheetExtent.low
          : ParkSheetExtent.tall,
    );
  }

  /// La liste tirée a disparu sous le doigt : la fiche ne reste pas entre
  /// deux crans.
  void _drop() {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted && !_position.isAnimating) _release(0);
    });
  }

  /// La molette parcourt la liste : autant la montrer.
  void _makeRoom() {
    if (_canMove &&
        widget.extent == ParkSheetExtent.half &&
        (_contents.lastOrNull?._hiddenHeight ?? 0) > 0) {
      _settle(ParkSheetExtent.tall);
    }
  }

  @override
  Widget build(BuildContext context) {
    return LayoutBuilder(
      builder: (context, constraints) {
        final size = constraints.biggest;
        _screenHeight = size.height;
        _isSide = ParkRadarBreakpoints.usesSidePanel(size);
        final isLow = !_isSide && widget.extent == ParkSheetExtent.low;
        final content = _SheetScope(
          sheet: this,
          isLow: isLow,
          child: widget.child,
        );

        if (_isSide) {
          return Align(
            key: const ValueKey('park-map-panel-side'),
            alignment: widget.sideAlignment,
            child: SafeArea(
              minimum: const EdgeInsets.all(ParkRadarSpacing.lg),
              child: SizedBox(
                width: ParkRadarBreakpoints.panelWidth(size.width),
                child: ParkMapPanelSurface(
                  key: widget.sheetKey,
                  placement: ParkMapPanelPlacement.side,
                  child: content,
                ),
              ),
            ),
          );
        }

        final canMove = _canMove;
        final panel = ParkMapPanelSurface(
          key: widget.sheetKey,
          handle: _GrabHandle(
            isRaising:
                isLow ||
                (!widget.canLower && widget.extent == ParkSheetExtent.half),
            onToggle: canMove ? _toggle : null,
          ),
          child: content,
        );
        final aboveSheet = widget.aboveSheet;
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
            child: AnimatedBuilder(
              animation: _position,
              builder: (context, child) => ConstrainedBox(
                key: _frameKey,
                constraints: BoxConstraints(
                  maxWidth: 640,
                  maxHeight: size.height * _halfFraction + _extraHeight,
                ),
                child: child,
              ),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  if (aboveSheet != null) ...[
                    Align(alignment: Alignment.centerLeft, child: aboveSheet),
                    const SizedBox(height: ParkRadarSpacing.xxs),
                  ],
                  Flexible(
                    child: GestureDetector(
                      // La poignée est un bouton : rien de plus à annoncer.
                      excludeFromSemantics: true,
                      onVerticalDragStart: canMove ? (_) => _grab() : null,
                      onVerticalDragUpdate: canMove
                          ? (details) => _follow(details.delta.dy)
                          : null,
                      onVerticalDragEnd: canMove
                          ? (details) => _release(details.primaryVelocity ?? 0)
                          : null,
                      child: NotificationListener(
                        onNotification: _onSizeChanged,
                        child: SizeChangedLayoutNotifier(child: panel),
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ),
        );
      },
    );
  }
}

double _heightOf(GlobalKey key) {
  final box = key.currentContext?.findRenderObject();
  return box is RenderBox && box.hasSize ? box.size.height : 0;
}

/// Donne à [ParkSheetContent] la fiche qui le porte.
class _SheetScope extends InheritedWidget {
  const _SheetScope({
    required this.sheet,
    required this.isLow,
    required super.child,
  });

  final ParkResponsiveMapPanelState sheet;
  final bool isLow;

  static _SheetScope? of(BuildContext context) =>
      context.dependOnInheritedWidgetOfExactType<_SheetScope>();

  @override
  bool updateShouldNotify(_SheetScope oldWidget) => isLow != oldWidget.isLow;
}

/// Liste d'une fiche : la fiche prend d'abord ses gestes.
class _SheetScrollController extends ScrollController {
  _SheetScrollController(this.sheet);

  final ParkResponsiveMapPanelState sheet;

  @override
  ScrollPosition createScrollPosition(
    ScrollPhysics physics,
    ScrollContext context,
    ScrollPosition? oldPosition,
  ) => _SheetScrollPosition(
    sheet: sheet,
    physics: physics,
    context: context,
    oldPosition: oldPosition,
  );
}

class _SheetScrollPosition extends ScrollPositionWithSingleContext {
  _SheetScrollPosition({
    required this.sheet,
    required super.physics,
    required super.context,
    super.oldPosition,
  });

  final ParkResponsiveMapPanelState sheet;

  @override
  Drag drag(DragStartDetails details, VoidCallback dragCancelCallback) {
    sheet._grab();
    return super.drag(details, dragCancelCallback);
  }

  @override
  void applyUserOffset(double delta) {
    // Tirée vers le bas, la liste revient d'abord à son début.
    final own = delta <= 0
        ? 0.0
        : clampDouble(pixels - minScrollExtent, 0, delta);
    if (own > 0) super.applyUserOffset(own);
    final rest = sheet._follow(delta - own);
    if (rest != 0 && maxScrollExtent > minScrollExtent) {
      super.applyUserOffset(rest);
    }
  }

  @override
  void goBallistic(double velocity) {
    // Appelé aussi quand la fiche change de taille : seul compte le doigt.
    final isTaken = activity is DragScrollActivity && sheet._release(-velocity);
    super.goBallistic(isTaken ? 0 : velocity);
  }

  @override
  void pointerScroll(double delta) {
    if (delta > 0) sheet._makeRoom();
    super.pointerScroll(delta);
  }

  @override
  void dispose() {
    if (activity is DragScrollActivity) sheet._drop();
    super.dispose();
  }
}

/// Surface thémée d'une fiche posée sur la carte, avec sa poignée.
class ParkMapPanelSurface extends StatelessWidget {
  const ParkMapPanelSurface({
    super.key,
    required this.child,
    this.placement = ParkMapPanelPlacement.bottom,
    this.handle,
  });

  final Widget child;
  final ParkMapPanelPlacement placement;
  final Widget? handle;

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final borderRadius = placement == ParkMapPanelPlacement.bottom
        ? ParkRadarRadii.sheet
        : ParkRadarRadii.panel;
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
              handle ?? const SizedBox(height: ParkRadarSpacing.sm),
              Flexible(child: child),
            ],
          ),
        ),
      ),
    );
  }
}

/// Poignée de la fiche : la toucher la baisse ou la relève.
class _GrabHandle extends StatelessWidget {
  const _GrabHandle({required this.isRaising, required this.onToggle});

  final bool isRaising;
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
      label: isRaising ? tr('Agrandir la fiche') : tr('Réduire la fiche'),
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
class ParkSheetContent extends StatefulWidget {
  const ParkSheetContent({
    super.key,
    this.header,
    required this.body,
    this.footer,
  });

  final Widget? header;
  final Widget body;
  final Widget? footer;

  @override
  State<ParkSheetContent> createState() => _ParkSheetContentState();
}

class _ParkSheetContentState extends State<ParkSheetContent> {
  static const _side = EdgeInsets.symmetric(horizontal: ParkRadarSpacing.md);

  /// Hauteur de fiche à partir de laquelle un titre figé laisse voir au moins
  /// une ligne du reste, en taille de texte normale.
  static const double _fixedHeaderMinHeight = 250;

  final _foldKey = GlobalKey();
  ParkResponsiveMapPanelState? _sheet;
  ScrollController? _scroll;
  bool _isHeaderScrolling = false;

  /// Hauteur qu'il faut à la fiche pour garder ce titre-ci en vue.
  double _tightHeight = 0;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final sheet = _SheetScope.of(context)?.sheet;
    if (sheet == _sheet) return;
    _leaveSheet();
    _sheet = sheet;
    if (sheet == null) return;
    _scroll = _SheetScrollController(sheet);
    sheet._contents.add(this);
  }

  void _leaveSheet() {
    _sheet?._contents.remove(this);
    _scroll?.dispose();
    _scroll = null;
  }

  @override
  void dispose() {
    _leaveSheet();
    super.dispose();
  }

  /// Ce que la liste ne montre pas, faute de place.
  double get _hiddenHeight {
    final scroll = _scroll;
    if (scroll == null || !scroll.hasClients) return 0;
    final position = scroll.position;
    return position.hasContentDimensions ? position.maxScrollExtent : 0;
  }

  /// Ce que la fiche perd en se baissant.
  double get _foldRoom {
    final height = _heightOf(_foldKey);
    return _isHeaderScrolling ? height - _hiddenHeight : height;
  }

  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (context, constraints) {
      // La même réponse à tous les crans : la fiche n'est pas recomposée sous
      // le doigt.
      final height = constraints.maxHeight - (_sheet?._extraHeight ?? 0);
      final textScale = MediaQuery.textScalerOf(context).scale(1);
      final isHeaderFixed =
          !ParkRadarBreakpoints.usesLargeText(context) &&
          height >= _fixedHeaderMinHeight * math.max(1, textScale) &&
          height >= _tightHeight;
      return _content(context, isHeaderFixed: isHeaderFixed);
    },
  );

  /// Le titre et les actions ne laissent rien au reste : le titre défilera
  /// avec lui tant que la fiche ne fait pas [height].
  void _loosen(double height) =>
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted && height > _tightHeight) {
          setState(() => _tightHeight = height);
        }
      });

  Widget _content(BuildContext context, {required bool isHeaderFixed}) {
    final header = widget.header;
    final footer = widget.footer;
    final body = widget.body;
    _isHeaderScrolling = header != null && !isHeaderFixed;
    final scrollable = SingleChildScrollView(
      controller: _scroll,
      primary: false,
      // Toujours à l'écoute du doigt : la liste entière devient visible en
      // pleine course, et la fiche doit continuer à suivre.
      physics: const AlwaysScrollableScrollPhysics(),
      padding: EdgeInsets.fromLTRB(
        ParkRadarSpacing.md,
        header == null ? ParkRadarSpacing.sm : 0,
        ParkRadarSpacing.md,
        footer == null ? ParkRadarSpacing.md : ParkRadarSpacing.xs,
      ),
      child: _isHeaderScrolling
          ? Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                header!,
                _fold(
                  Padding(padding: const EdgeInsets.only(top: 10), child: body),
                ),
              ],
            )
          : body,
    );
    if (header == null && footer == null) return scrollable;
    return _SheetColumn(
      onTight: _loosen,
      header: header != null && isHeaderFixed
          ? Padding(
              padding: _side.copyWith(top: ParkRadarSpacing.xxs, bottom: 10),
              child: header,
            )
          : null,
      body: _isHeaderScrolling ? scrollable : _fold(scrollable),
      footer: footer == null
          ? null
          : Padding(
              padding: _side.copyWith(
                top: ParkRadarSpacing.xs,
                bottom: ParkRadarSpacing.sm,
              ),
              child: footer,
            ),
    );
  }

  /// Partie qui se replie quand la fiche se baisse.
  Widget _fold(Widget child) {
    final sheet = _sheet;
    if (sheet == null) return child;
    final isLow = _SheetScope.of(context)!.isLow;
    return ClipRect(
      child: AnimatedBuilder(
        animation: sheet._position,
        builder: (context, child) => Align(
          alignment: Alignment.topCenter,
          heightFactor: sheet._isSide ? 1 : math.min(1, sheet._position.value),
          child: child,
        ),
        child: ExcludeFocus(
          key: _foldKey,
          excluding: isLow,
          child: ExcludeSemantics(excluding: isLow, child: child),
        ),
      ),
    );
  }
}

enum _SheetPart { header, body, footer }

/// Titre, contenu et actions l'un sous l'autre, aussi hauts qu'il le faut.
///
/// Les actions gardent le bas de la fiche. Si le titre ne laisse plus une
/// ligne au contenu, [onTight] donne la hauteur qu'il aurait fallu.
class _SheetColumn
    extends SlottedMultiChildRenderObjectWidget<_SheetPart, RenderBox> {
  const _SheetColumn({
    required this.onTight,
    this.header,
    required this.body,
    this.footer,
  });

  final ValueChanged<double> onTight;
  final Widget? header;
  final Widget body;
  final Widget? footer;

  @override
  Iterable<_SheetPart> get slots => _SheetPart.values;

  @override
  Widget? childForSlot(_SheetPart slot) => switch (slot) {
    _SheetPart.header => header,
    _SheetPart.body => body,
    _SheetPart.footer => footer,
  };

  @override
  _RenderSheetColumn createRenderObject(BuildContext context) =>
      _RenderSheetColumn(onTight);

  @override
  void updateRenderObject(
    BuildContext context,
    _RenderSheetColumn renderObject,
  ) => renderObject.onTight = onTight;
}

class _RenderSheetColumn extends RenderBox
    with SlottedContainerRenderObjectMixin<_SheetPart, RenderBox> {
  _RenderSheetColumn(this.onTight);

  /// Ce qu'un titre figé laisse au moins au contenu.
  static const double _bodyMinHeight = 48;

  ValueChanged<double> onTight;

  static Offset _offsetOf(RenderBox child) =>
      (child.parentData! as BoxParentData).offset;

  @override
  void performLayout() {
    final width = constraints.maxWidth;
    double place(RenderBox? child, double maxHeight) {
      child?.layout(
        BoxConstraints(
          minWidth: width,
          maxWidth: width,
          maxHeight: math.max(0, maxHeight),
        ),
        parentUsesSize: true,
      );
      return child?.size.height ?? 0;
    }

    final header = childForSlot(_SheetPart.header);
    final body = childForSlot(_SheetPart.body);
    final footer = childForSlot(_SheetPart.footer);
    final room = constraints.maxHeight;
    final fixed = place(footer, room) + place(header, double.infinity);
    if (header != null && room - fixed < _bodyMinHeight) {
      // Fiche baissée, le contenu est replié : il ne demande rien.
      final wanted = place(body, _bodyMinHeight);
      if (fixed + wanted > room) onTight(fixed + _bodyMinHeight);
    }
    final height = fixed + place(body, room - fixed);
    size = constraints.constrain(Size(width, height));
    var y = 0.0;
    for (final child in [header, body]) {
      if (child == null) continue;
      (child.parentData! as BoxParentData).offset = Offset(0, y);
      y += child.size.height;
    }
    if (footer != null) {
      (footer.parentData! as BoxParentData).offset = Offset(
        0,
        size.height - footer.size.height,
      );
    }
  }

  @override
  void paint(PaintingContext context, Offset offset) {
    for (final child in children) {
      context.paintChild(child, offset + _offsetOf(child));
    }
  }

  @override
  bool hitTestChildren(BoxHitTestResult result, {required Offset position}) {
    for (final child in children) {
      final isHit = result.addWithPaintOffset(
        offset: _offsetOf(child),
        position: position,
        hitTest: (result, transformed) =>
            child.hitTest(result, position: transformed),
      );
      if (isHit) return true;
    }
    return false;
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
