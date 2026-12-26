import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../../core/l10n/app_localizations.dart';
import '../../../../core/theme/app_tokens.dart';
import '../../../../core/theme/thick_shape.dart';
import '../../../map/domain/map_marker_style.dart';
import '../../../map/presentation/providers/map_marker_style_provider.dart';
import '../../../map/presentation/widgets/overlay/overlay_markers.dart';

// ══════════════════════════════════════════════════════════════════════════════
// 設定頁：地圖標記樣式（三張並排選項卡）
// ══════════════════════════════════════════════════════════════════════════════
//
// 每張卡顯示該樣式的預覽；選取者外框變主色並顯示勾勾。
// 點卡片＝選取＋播放該樣式的落下／展開預覽動畫（減少動態效果時不播）。

class MapMarkerStyleSelector extends ConsumerWidget {
  const MapMarkerStyleSelector({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = AppLocalizations.of(context);
    final current = ref.watch(mapMarkerStyleProvider).valueOrNull ??
        MapMarkerStyle.standard;
    String label(MapMarkerStyle s) => switch (s) {
          MapMarkerStyle.standard => l10n.mapMarkerStyleStandard,
          MapMarkerStyle.pin => l10n.mapMarkerStylePin,
          MapMarkerStyle.scroll => l10n.mapMarkerStyleScroll,
        };

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          children: [
            for (final (i, s) in MapMarkerStyle.values.indexed) ...[
              if (i > 0) const SizedBox(width: 10),
              Expanded(
                child: _StyleCard(
                  key: Key('marker-style-${s.storageKey}'),
                  style: s,
                  label: label(s),
                  selected: s == current,
                  onTap: () => ref.read(mapMarkerStyleProvider.notifier).set(s),
                ),
              ),
            ],
          ],
        ),
        const SizedBox(height: 8),
        Text(
          l10n.mapMarkerStyleHint,
          style: TextStyle(fontSize: 12, color: TmPalette.of(context).muted),
        ),
      ],
    );
  }
}

class _StyleCard extends StatefulWidget {
  const _StyleCard({
    super.key,
    required this.style,
    required this.label,
    required this.selected,
    required this.onTap,
  });

  final MapMarkerStyle style;
  final String label;
  final bool selected;
  final VoidCallback onTap;

  @override
  State<_StyleCard> createState() => _StyleCardState();
}

class _StyleCardState extends State<_StyleCard>
    with SingleTickerProviderStateMixin {
  late final AnimationController _ctrl;

  @override
  void initState() {
    super.initState();
    // 預覽動畫：一開始停在「已完成」
    _ctrl = AnimationController(
      vsync: this,
      duration: widget.style == MapMarkerStyle.scroll
          ? const Duration(milliseconds: 900)
          : const Duration(milliseconds: 700),
      value: 1,
    );
  }

  @override
  void dispose() {
    _ctrl.dispose();
    super.dispose();
  }

  void _tap() {
    widget.onTap();
    if (!MediaQuery.disableAnimationsOf(context)) _ctrl.forward(from: 0);
  }

  @override
  Widget build(BuildContext context) {
    final p = TmPalette.of(context);
    final sel = widget.selected;
    return Semantics(
      button: true,
      selected: sel,
      label: widget.label,
      excludeSemantics: true,
      child: Material(
        color: sel ? p.chipSelected : p.field,
        shape: ThickShape(
          side: BorderSide(
              color: sel ? p.primary : p.border, width: sel ? 2 : 1.5),
          radius: TmRadius.field,
          bottomWidth: TmThickness.fieldBottom,
          bottomColor: sel ? p.primary : p.borderStrong,
        ),
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          onTap: _tap,
          child: Padding(
            padding: const EdgeInsets.fromLTRB(6, 8, 6, 10),
            child: Column(
              children: [
                SizedBox(
                  height: 84,
                  child: Stack(
                    clipBehavior: Clip.none,
                    children: [
                      Positioned.fill(
                        child: AnimatedBuilder(
                          animation: _ctrl,
                          builder: (_, __) => _preview(_ctrl.value),
                        ),
                      ),
                      if (sel)
                        Positioned(
                          top: -2,
                          right: -2,
                          child: Container(
                            width: 22,
                            height: 22,
                            decoration: BoxDecoration(
                              color: p.primary,
                              shape: BoxShape.circle,
                            ),
                            child: const Icon(Icons.check_rounded,
                                size: 16, color: Colors.white),
                          ),
                        ),
                    ],
                  ),
                ),
                const SizedBox(height: 4),
                Text(
                  widget.label,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontSize: 13,
                    fontWeight: sel ? FontWeight.w700 : FontWeight.w500,
                    color: sel ? p.primaryDark : null,
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  /// 各樣式的預覽（t＝預覽動畫進度 0–1）
  Widget _preview(double t) {
    switch (widget.style) {
      case MapMarkerStyle.standard:
        // 原本的紅色地圖針：輕彈一下
        final bounce = t >= 1 ? 0.0 : -10 * (1 - t) * (1 - t);
        return Center(
          child: Transform.translate(
            offset: Offset(0, bounce),
            child: const Icon(Icons.location_on_rounded,
                size: 46, color: Color(0xFFE53935)),
          ),
        );
      case MapMarkerStyle.pin:
        // 圖釘由上方落下並彈跳（縮小版）
        final drop = t < 0.6
            ? -60 * (1 - Curves.easeIn.transform(t / 0.6))
            : t < 0.8
                ? -6 * Curves.easeOut.transform((t - 0.6) / 0.2)
                : -6 * (1 - Curves.easeIn.transform((t - 0.8) / 0.2));
        return Center(
          child: Transform.translate(
            offset: Offset(0, drop),
            child: Opacity(
              opacity: (t / 0.15).clamp(0.0, 1.0),
              child: Image.asset(kPinAsset, width: 40, height: 51),
            ),
          ),
        );
      case MapMarkerStyle.scroll:
        // 卷軸由中間向兩側展開
        final sx = Curves.easeOutBack.transform(t.clamp(0.0, 1.0));
        return Center(
          child: Transform(
            alignment: Alignment.center,
            transform: Matrix4.diagonal3Values(sx, 1, 1),
            child: Stack(
              alignment: Alignment.center,
              children: [
                Image.asset(kScrollAsset, width: 92, height: 34),
                const Text(
                  '淺草寺',
                  style: TextStyle(
                    fontFamilyFallback: kSerifFontFallback,
                    fontSize: 11,
                    fontWeight: FontWeight.w900,
                    color: Color(0xFF3A2412),
                  ),
                ),
              ],
            ),
          ),
        );
    }
  }
}
