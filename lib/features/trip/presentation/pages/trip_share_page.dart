import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:share_plus/share_plus.dart';

import '../../../../core/l10n/app_localizations.dart';
import '../../domain/entities/trip_status.dart';
import '../../domain/services/trip_share_data.dart';
import '../providers/trip_provider.dart';
import '../providers/trip_share_provider.dart';
import '../trip_l10n.dart';
import '../utils/trip_share_text.dart';
import '../widgets/trip_widgets.dart';

// ══════════════════════════════════════════════════════════════════════════════
// TripSharePage：旅程分享預覽（/trips/:id/share）
// ══════════════════════════════════════════════════════════════════════════════
//
// - 模式：行程規劃版 / 旅後回顧版（旅程尚未完成時回顧版仍可選，但提示尚未結束）
// - 開關：顯示花費（預設關閉）、顯示到達狀態（預設開啟）
// - 預覽：簡單文字版面，依天列出停靠點；圖片 / PDF 版面於之後的批次製作
// - 「分享」目前送出與預覽相同的純文字；旅程沒有停靠點時停用並提示
// 只讀取資料，不寫入任何資料。

/// 分享文字的送出方式；測試時可替換
typedef TripShareSender = Future<void> Function(String text, String subject);

Future<void> _systemShare(String text, String subject) =>
    SharePlus.instance.share(ShareParams(text: text, subject: subject));

class TripSharePage extends ConsumerStatefulWidget {
  const TripSharePage({
    super.key,
    required this.tripId,
    this.send = _systemShare,
  });

  final String tripId;
  final TripShareSender send;

  @override
  ConsumerState<TripSharePage> createState() => _TripSharePageState();
}

class _TripSharePageState extends ConsumerState<TripSharePage> {
  /// null 表示尚未手動選擇：依旅程狀態決定（已完成 → 回顧版，其餘 → 規劃版）
  TripShareMode? _mode;
  bool _showExpenses = false;
  bool _showArrival = true;

  /// 最近一次讀到的資料（重新讀取期間沿用）
  TripShareData? _lastData;

  TripShareMode _effectiveMode(TripShareData data) =>
      _mode ??
      (data.tripStatus == TripStatus.done
          ? TripShareMode.recap
          : TripShareMode.plan);

  Future<void> _share(List<TripShareLine> lines, String tripName) async {
    final l10n = AppLocalizations.of(context);
    final messenger = ScaffoldMessenger.of(context);
    try {
      await widget.send(tripShareText(lines), tripName);
    } catch (e) {
      messenger.showSnackBar(
          SnackBar(content: Text('${l10n.shareFailed}：$e')));
    }
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final async = ref.watch(tripShareDataProvider((
      tripId: widget.tripId,
      includeExpenses: _showExpenses,
      isEn: l10n.isEn,
    )));

    return Scaffold(
      appBar: AppBar(title: Text(l10n.shareTitle)),
      body: async.when(
        // 切換「顯示花費」會換一組參數重新讀取：讀取中先沿用上一份資料，避免整頁閃爍
        loading: () => _lastData == null
            ? const TripLoadingSkeleton(itemCount: 2)
            : _content(context, l10n, _lastData!),
        error: (e, _) => TripErrorView(
          error: e,
          l10n: l10n,
          onRetry: () => ref.invalidate(tripDetailProvider(widget.tripId)),
        ),
        data: (data) {
          if (data == null) {
            return TripNotFoundView(
                l10n: l10n, onBack: () => Navigator.of(context).maybePop());
          }
          _lastData = data;
          return _content(context, l10n, data);
        },
      ),
    );
  }

  Widget _content(BuildContext context, AppLocalizations l10n, TripShareData data) {
    final mode = _effectiveMode(data);
    final lines = buildTripShareLines(data, l10n,
        mode: mode, showArrival: _showArrival, showExpenses: _showExpenses);
    final scheme = Theme.of(context).colorScheme;

    return Column(
      children: [
        Expanded(
          child: ListView(
            padding: const EdgeInsets.fromLTRB(16, 12, 16, 16),
            children: [
              // ── 模式 ──────────────────────────────────────────────────
              SegmentedButton<TripShareMode>(
                key: const ValueKey('share-mode'),
                segments: [
                  ButtonSegment(
                      value: TripShareMode.plan,
                      icon: const Icon(Icons.map_outlined),
                      label: Text(l10n.shareModePlan)),
                  ButtonSegment(
                      value: TripShareMode.recap,
                      icon: const Icon(Icons.auto_stories_outlined),
                      label: Text(l10n.shareModeRecap)),
                ],
                selected: {mode},
                onSelectionChanged: (s) => setState(() => _mode = s.first),
              ),
              // 回顧版但旅程尚未完成：仍可選，提示內容可能不完整
              if (mode == TripShareMode.recap &&
                  data.tripStatus != TripStatus.done)
                Padding(
                  padding: const EdgeInsets.only(top: 8),
                  child: Row(
                    key: const ValueKey('share-recap-warning'),
                    children: [
                      Icon(Icons.info_outline, size: 18, color: scheme.tertiary),
                      const SizedBox(width: 6),
                      Expanded(
                        child: Text(l10n.shareRecapNotEnded,
                            style: TextStyle(color: scheme.tertiary)),
                      ),
                    ],
                  ),
                ),
              const SizedBox(height: 4),

              // ── 開關 ──────────────────────────────────────────────────
              SwitchListTile(
                key: const ValueKey('share-show-expenses'),
                contentPadding: EdgeInsets.zero,
                secondary: const Icon(Icons.receipt_long_outlined),
                title: Text(l10n.shareShowExpenses),
                value: _showExpenses,
                onChanged: (v) => setState(() => _showExpenses = v),
              ),
              SwitchListTile(
                key: const ValueKey('share-show-arrival'),
                contentPadding: EdgeInsets.zero,
                secondary: const Icon(Icons.where_to_vote_outlined),
                title: Text(l10n.shareShowArrival),
                value: _showArrival,
                onChanged: (v) => setState(() => _showArrival = v),
              ),
              const SizedBox(height: 8),

              // ── 預覽 ──────────────────────────────────────────────────
              Text(l10n.sharePreview,
                  style: Theme.of(context).textTheme.titleSmall),
              const SizedBox(height: 8),
              _PreviewCard(lines: lines),
            ],
          ),
        ),

        // ── 分享按鈕：沒有停靠點時停用並提示 ───────────────────────────
        SafeArea(
          top: false,
          child: Padding(
            padding: const EdgeInsets.fromLTRB(16, 8, 16, 12),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                if (!data.hasStops)
                  Padding(
                    padding: const EdgeInsets.only(bottom: 8),
                    child: Text(
                      l10n.shareNoStops,
                      key: const ValueKey('share-no-stops'),
                      textAlign: TextAlign.center,
                      style: TextStyle(color: scheme.onSurfaceVariant),
                    ),
                  ),
                FilledButton.icon(
                  key: const ValueKey('share-button'),
                  onPressed: data.hasStops
                      ? () => _share(lines, data.tripName)
                      : null,
                  icon: const Icon(Icons.ios_share),
                  label: Text(l10n.shareButton),
                  style: FilledButton.styleFrom(
                      minimumSize: const Size.fromHeight(48)),
                ),
              ],
            ),
          ),
        ),
      ],
    );
  }
}

/// 文字版面預覽：固定淺色底，接近之後分享出去的樣子
class _PreviewCard extends StatelessWidget {
  const _PreviewCard({required this.lines});

  final List<TripShareLine> lines;

  @override
  Widget build(BuildContext context) {
    const ink = Color(0xFF1F2937);
    const muted = Color(0xFF6B7280);
    const accent = Color(0xFF00796B); // 與分享卡品牌色一致（Teal 700）

    Widget line(TripShareLine l) {
      switch (l.kind) {
        case TripShareLineKind.title:
          return Text(l.text,
              style: const TextStyle(
                  fontSize: 20, fontWeight: FontWeight.w700, color: ink));
        case TripShareLineKind.subtitle:
          return Text(l.text, style: const TextStyle(color: muted));
        case TripShareLineKind.summary:
          return Padding(
            padding: const EdgeInsets.only(top: 6),
            child: Text(l.text,
                style: const TextStyle(
                    color: accent, fontWeight: FontWeight.w600)),
          );
        case TripShareLineKind.day:
        case TripShareLineKind.section:
          return Padding(
            padding: const EdgeInsets.only(top: 14, bottom: 2),
            child: Text(l.text,
                style: const TextStyle(
                    fontWeight: FontWeight.w700, color: accent)),
          );
        case TripShareLineKind.empty:
          return Text(l.text, style: const TextStyle(color: muted));
        case TripShareLineKind.stop:
        case TripShareLineKind.item:
          return Padding(
            padding: const EdgeInsets.only(left: 8, top: 2),
            child: Text(l.text, style: const TextStyle(color: ink)),
          );
      }
    }

    return Container(
      key: const ValueKey('share-preview'),
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: const Color(0xFFFAFAF7),
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: const Color(0xFFE5E7EB)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [for (final l in lines) line(l)],
      ),
    );
  }
}
