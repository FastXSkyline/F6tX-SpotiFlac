import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:liquid_glass_easy/liquid_glass_easy.dart';
import 'package:spotiflac/l10n/l10n.dart';
import 'package:spotiflac/providers/music_player_provider.dart';
import 'package:spotiflac/providers/runtime_profile_provider.dart';
import 'package:spotiflac/theme/spotiflac_theme.dart';
import 'package:spotiflac/widgets/mini_player.dart';
import 'package:spotiflac/widgets/spotiflac_chrome.dart';

/// Deliberate vertical drags minimize the chrome until the page returns to its
/// top. Horizontal rows, programmatic scrolling and bounce must not minimize it.
class SpotiFLACChromeController extends ValueNotifier<bool> {
  SpotiFLACChromeController() : super(false);

  double _distance = 0;

  void expand() {
    _distance = 0;
    value = false;
  }

  bool handleScroll(ScrollNotification notification) {
    // Library's active list sits inside a PageView and NestedScrollView. Its
    // drag notifications have a greater depth than the outer header's scroll.
    if (notification.metrics.axis != Axis.vertical) {
      return false;
    }
    if (notification is ScrollStartNotification ||
        notification is ScrollEndNotification) {
      _distance = 0;
    }
    if (notification is! ScrollUpdateNotification) return false;
    final metrics = notification.metrics;
    if (metrics.pixels <= metrics.minScrollExtent + 12) {
      // The Library list can reach its start while its outer header is still
      // collapsed. Restore the tabs only when both scroll positions return.
      final outer = notification.context
          ?.findAncestorStateOfType<NestedScrollViewState>()
          ?.outerController;
      if (outer != null &&
          outer.positions.any((p) => p.pixels > p.minScrollExtent + 12)) {
        return false;
      }
      expand();
      return false;
    }
    if (metrics.outOfRange || notification.dragDetails == null) return false;
    final delta = notification.scrollDelta ?? 0;
    if (delta == 0) return false;
    if (_distance.sign != delta.sign) _distance = 0;
    _distance += delta;
    if (_distance >= 28) {
      value = true;
      _distance = 0;
    }
    return false;
  }
}

/// A single mini-player survives the transition, preserving its artwork Hero,
/// playback controls and track swipe gestures as the tabs fold away.
class SpotiFLACBottomBar extends ConsumerStatefulWidget {
  const SpotiFLACBottomBar({
    super.key,
    required this.collapsed,
    required this.destinations,
    required this.selectedIndex,
    required this.onSelected,
    required this.onHome,
    required this.onSearch,
    required this.blurEnabled,
  });

  final bool collapsed;
  final List<NavigationDestination> destinations;
  final int selectedIndex;
  final ValueChanged<int> onSelected;
  final VoidCallback onHome;
  final VoidCallback onSearch;
  final bool blurEnabled;

  @override
  ConsumerState<SpotiFLACBottomBar> createState() => _SpotiFLACBottomBarState();
}

class _SpotiFLACBottomBarState extends ConsumerState<SpotiFLACBottomBar>
    with SingleTickerProviderStateMixin {
  late final _controller = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 380),
    value: widget.collapsed ? 1 : 0,
  );
  late final _collapse = CurvedAnimation(
    parent: _controller,
    curve: Curves.easeInOutCubic,
  );
  late final _tabOpacity = ReverseAnimation(_collapse);

  void _updateCollapse() {
    final target = widget.collapsed ? 1.0 : 0.0;
    if (MediaQuery.disableAnimationsOf(context)) {
      _controller.value = target;
    } else {
      _controller.animateTo(target);
    }
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _updateCollapse();
  }

  @override
  void didUpdateWidget(SpotiFLACBottomBar oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.collapsed != widget.collapsed) _updateCollapse();
  }

  @override
  void dispose() {
    _collapse.dispose();
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final collapsed = widget.collapsed;
    final destinations = widget.destinations;
    final selectedIndex = widget.selectedIndex;
    final onSelected = widget.onSelected;
    final onHome = widget.onHome;
    final onSearch = widget.onSearch;
    final blurEnabled = widget.blurEnabled;
    final hasPlayer = ref.watch(
      currentMediaItemProvider.select((item) => item.value != null),
    );
    final liquidGlass = ref.watch(spotiflacLiquidGlassProvider);
    // Animated glass tabs already reserve 8px above their visible capsule.
    final glassTabs = SpotiFLACTabBar.usesLiquidGlass(
      context,
      blurEnabled: blurEnabled,
      liquidGlass: liquidGlass,
      contrastBlocked: ref.watch(
        spotiflacGlassContrastBlockedProvider(
          MediaQuery.highContrastOf(context),
        ),
      ),
    );
    final tabGap = glassTabs ? 0.0 : 8.0;
    // These contents do not depend on animation progress. Retain their widget
    // instances so folding only updates geometry and foreground opacity. A
    // backdrop inside a fading layer loses access to the page behind the bar.
    Widget sideSurface() => ScaleTransition(
      scale: _collapse,
      child: RepaintBoundary(
        child: SpotiFLACGlass.navigation(
          blurEnabled: blurEnabled,
          strongTint: true,
          tintOpacity: SpotiFLACTheme.navigationOpacity(context),
          radius: 26,
          child: const SizedBox.expand(),
        ),
      ),
    );
    final leadingSurface = sideSurface();
    final searchSurface = sideSurface();
    final searchSelected = selectedIndex == destinations.length - 1;
    final leadingIndex = searchSelected ? 0 : selectedIndex;
    final scheme = Theme.of(context).colorScheme;
    final inactiveIconColor = scheme.onSurface;
    final player = MiniPlayer(compact: collapsed, bottomPadding: 0);

    // Spotify-inspired iOS navigation: a flat dark system bar, persistent
    // mini-player and simple icon/label destinations instead of the floating
    // SpotiFLAC glass capsule.
    if (context.isVitrineStyle) {
      return Material(
        color: const Color(0xff121212),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            if (hasPlayer)
              Padding(
                padding: const EdgeInsets.fromLTRB(8, 4, 8, 4),
                child: MiniPlayer(compact: true, bottomPadding: 0),
              ),
            Container(
              height: 62,
              decoration: const BoxDecoration(
                color: Color(0xff121212),
                border: Border(
                  top: BorderSide(color: Color(0xff282828), width: 0.6),
                ),
              ),
              child: Row(
                children: [
                  for (var index = 0; index < destinations.length; index++)
                    Expanded(
                      child: _VitrineTabButton(
                        icon: index == 0
                            ? Icons.home_rounded
                            : index == 1
                            ? Icons.library_music_rounded
                            : index == destinations.length - 1
                            ? Icons.search_rounded
                            : Icons.extension_rounded,
                        label: destinations[index].label,
                        selected: selectedIndex == index,
                        onTap: index == destinations.length - 1
                            ? onSearch
                            : () => onSelected(index),
                      ),
                    ),
                ],
              ),
            ),
          ],
        ),
      );
    }

    Widget tabs({required bool hideMovingIcons}) => TickerMode(
      enabled: !collapsed,
      child: RepaintBoundary(
        child: SpotiFLACTabBar(
          destinations: destinations,
          selectedIndex: selectedIndex,
          onSelected: (index) =>
              index == destinations.length - 1 ? onSearch() : onSelected(index),
          blurEnabled: blurEnabled,
          liquidGlass: liquidGlass,
          contentOpacity: _tabOpacity,
          hiddenIconIndices: hideMovingIcons
              ? {leadingIndex, destinations.length - 1}
              : const {},
        ),
      ),
    );
    // At rest the glass bar must paint its own active icon: its selected layer
    // follows a dragged pill before the destination is committed. Hand them
    // to the moving overlays only while folding, at the same coordinates.
    final fullTabs = tabs(hideMovingIcons: false);
    final foldingTabs = tabs(hideMovingIcons: true);
    return LayoutBuilder(
      builder: (context, constraints) {
        // Match the tab's actual label height, including accessibility scaling.
        // Both icons stay mounted above the fading capsule for the whole trip.
        final labelStyle = Theme.of(context).textTheme.labelSmall!.copyWith(
          fontSize: glassTabs ? 11 : null,
          fontWeight: FontWeight.w600,
        );
        final labelPainter = TextPainter(
          text: TextSpan(text: destinations.first.label, style: labelStyle),
          textDirection: Directionality.of(context),
          textScaler: MediaQuery.textScalerOf(context),
          maxLines: 1,
        )..layout();
        final labelHeight = labelPainter.height;
        labelPainter.dispose();
        final fullIconBottom = glassTabs
            ? 8 + math.max(64, 37 + labelHeight) / 2 + (labelHeight + 2) / 2
            : math.max(64.0, 49 + labelHeight) - 23.5;
        final tabInset = glassTabs ? 6.0 : 5.0;
        double fullIconStart(int index) =>
            tabInset +
            (constraints.maxWidth - tabInset * 2) /
                destinations.length *
                (index + 0.5);
        return AnimatedBuilder(
          animation: _collapse,
          builder: (context, _) {
            final amount = _collapse.value;
            Widget movingIcon({
              required bool leading,
              required Widget surface,
            }) {
              final index = leading ? leadingIndex : destinations.length - 1;
              final origin = fullIconStart(index);
              final offset =
                  ((leading ? origin : constraints.maxWidth - origin) - 26) *
                  (1 - amount);
              const size = 52.0;
              return PositionedDirectional(
                start: leading ? offset : null,
                end: leading ? null : offset,
                bottom: fullIconBottom * (1 - amount) + 34 * amount - 26,
                width: size,
                height: size,
                child: IgnorePointer(
                  ignoring: amount < 0.5,
                  child: ExcludeSemantics(
                    excluding: amount < 0.5,
                    child: Stack(
                      alignment: Alignment.center,
                      children: [
                        Positioned.fill(
                          child: Offstage(
                            offstage: amount == 0,
                            child: surface,
                          ),
                        ),
                        Material(
                          color: Colors.transparent,
                          child: IconButton(
                            key: ValueKey(
                              leading
                                  ? 'spotiflac-compact-leading'
                                  : 'spotiflac-compact-search',
                            ),
                            tooltip: leading
                                ? destinations[leadingIndex].label
                                : context.l10n.spotiflacSearch,
                            iconSize: 25,
                            constraints: BoxConstraints.tightFor(
                              width: size,
                              height: size,
                            ),
                            color: index == selectedIndex
                                ? scheme.primary
                                : inactiveIconColor,
                            icon: Opacity(
                              opacity: amount == 0 ? 0 : 1,
                              child: destinations[index].icon,
                            ),
                            onPressed: leading
                                ? leadingIndex == 0
                                      ? onHome
                                      : () => onSelected(leadingIndex)
                                : onSearch,
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              );
            }

            return Stack(
              clipBehavior: Clip.none,
              children: [
                // Only the non-overlapping player and tab surfaces share a
                // backdrop. Moving side capsules stay outside this group: they
                // cross the tab bar while folding and need separate samples.
                LiquidGlassBatch(
                  child: BackdropGroup(
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        if (hasPlayer || amount > 0)
                          Align(
                            alignment: Alignment.bottomCenter,
                            // With no track, introducing the row at full height would
                            // make the bar jump taller on the first animation frame.
                            heightFactor: hasPlayer ? 1 : amount,
                            child: Padding(
                              padding: EdgeInsets.only(
                                bottom: hasPlayer
                                    ? tabGap + (8 - tabGap) * amount
                                    : 8,
                              ),
                              child: Row(
                                children: [
                                  SizedBox(
                                    width: 60 * amount,
                                    height: hasPlayer ? 48 + 4 * amount : 52,
                                  ),
                                  Expanded(child: player),
                                  SizedBox(
                                    width: 60 * amount,
                                    height: hasPlayer ? 48 + 4 * amount : 52,
                                  ),
                                ],
                              ),
                            ),
                          ),
                        Offstage(
                          // Retain tab state, but drop its backdrop layers only
                          // after the last visible frame of the fold.
                          offstage: amount == 1,
                          child: ClipRect(
                            clipBehavior: amount == 0
                                ? Clip.none
                                : Clip.hardEdge,
                            child: Align(
                              alignment: Alignment.bottomCenter,
                              heightFactor: 1 - amount,
                              child: IgnorePointer(
                                ignoring: amount > 0.5,
                                child: ExcludeSemantics(
                                  excluding: amount > 0.5,
                                  child: amount == 0 ? fullTabs : foldingTabs,
                                ),
                              ),
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
                movingIcon(leading: true, surface: leadingSurface),
                movingIcon(leading: false, surface: searchSurface),
              ],
            );
          },
        );
      },
    );
  }
}


class _VitrineTabButton extends StatelessWidget {
  const _VitrineTabButton({
    required this.icon,
    required this.label,
    required this.selected,
    required this.onTap,
  });

  final IconData icon;
  final String label;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final color = selected ? Colors.white : const Color(0xffb3b3b3);
    return Semantics(
      button: true,
      selected: selected,
      label: label,
      child: InkWell(
        onTap: onTap,
        child: SizedBox.expand(
          child: Column(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              Icon(icon, size: 24, color: color),
              const SizedBox(height: 3),
              Text(
                label,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                  color: color,
                  fontSize: 10,
                  fontWeight: selected ? FontWeight.w600 : FontWeight.w400,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
