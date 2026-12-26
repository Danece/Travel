import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:screenshot/screenshot.dart';
import 'package:share_plus/share_plus.dart';

import '../../../../core/l10n/app_localizations.dart';
import '../../../../core/widgets/thick/thick.dart';
import '../../../../core/services/share_service.dart';
import '../../domain/entities/trip_status.dart';
import '../../domain/services/trip_share_data.dart';
import '../../domain/services/trip_share_paging.dart';
import '../pdf/trip_pdf_builder.dart';
import '../pdf/trip_pdf_fonts.dart';
import '../providers/trip_provider.dart';
import '../providers/trip_share_provider.dart';
import '../trip_l10n.dart';
import '../utils/trip_share_text.dart';
import '../widgets/trip_share_card.dart';
import '../widgets/trip_widgets.dart';
import '../../../../core/widgets/loading/app_loading.dart';

// ══════════════════════════════════════════════════════════════════════════════
// TripSharePage：旅程分享預覽（/trips/:id/share）
// ══════════════════════════════════════════════════════════════════════════════
//
// - 模式：行程規劃版 / 旅後回顧版（旅程尚未完成時回顧版仍可選，但提示尚未結束）
// - 開關：顯示花費（預設關閉）、顯示到達狀態（預設開啟；圖片只在回顧版顯示狀態）
// - 預覽：實際的分享卡片（TripShareCardWidget），可左右滑動切換；
//   超過 6 張時提示「行程較長，將產生 N 張圖片」
// - 動作：
//   「分享圖片」：全部卡片渲染成 PNG，一次用 share_plus 分享（travel_trip_1.png 起）
//   「儲存到相簿」：逐張用 gal 存入
//   「分享 PDF」：A4 直式 PDF（TripPdfBuilder），以 share_plus 送出 travel_trip.pdf
//   「分享文字」：次要選項，送出批次 1 的純文字版面
// - 旅程沒有停靠點時，三個動作都停用並提示
// 只讀取資料，不寫入任何資料。

/// 純文字的送出方式；測試時可替換
typedef TripShareSender = Future<void> Function(String text, String subject);

/// 多張圖片的分享方式；測試時可替換
typedef TripShareImagesSender = Future<void> Function(
    List<Uint8List> images, String subject);

/// 單張圖片存入相簿，回傳是否成功；測試時可替換
typedef TripShareImageSaver = Future<bool> Function(
    Uint8List bytes, String name);

/// 把一張卡片渲染成 PNG；測試時可替換（測試環境無法真的截圖）
typedef TripShareCardRenderer = Future<Uint8List> Function(Widget card);

/// 產生 PDF 位元組；測試時可替換
typedef TripSharePdfMaker = Future<Uint8List> Function(
  TripShareData data,
  AppLocalizations l10n, {
  required TripShareMode mode,
  required bool showArrival,
  required bool showExpenses,
});

/// 送出 PDF；測試時可替換
typedef TripSharePdfSender = Future<void> Function(
    Uint8List pdf, String subject);

Future<void> _systemShareText(String text, String subject) =>
    SharePlus.instance.share(ShareParams(text: text, subject: subject));

Future<void> _systemShareImages(List<Uint8List> images, String subject) =>
    ShareService.shareImages(images, title: subject);

/// 第一次產 PDF 時才載入字型（之後沿用快取）
Future<Uint8List> _makePdf(
  TripShareData data,
  AppLocalizations l10n, {
  required TripShareMode mode,
  required bool showArrival,
  required bool showExpenses,
}) async {
  final fonts = await TripPdfFonts.load();
  final result = await TripPdfBuilder(fonts).build(data, l10n,
      mode: mode, showArrival: showArrival, showExpenses: showExpenses);
  return result.bytes;
}

Future<void> _systemSharePdf(Uint8List pdf, String subject) =>
    SharePlus.instance.share(ShareParams(
      files: [
        XFile.fromData(pdf,
            mimeType: 'application/pdf', name: 'travel_trip.pdf'),
      ],
      text: subject,
    ));

Future<bool> _galSave(Uint8List bytes, String name) =>
    ShareService.saveToGallery(bytes, name: name);

/// 沿用標記分享卡的 screenshot 套件與 3 倍像素比。
/// 預覽用的是可滑動的 PageView 式切換，未顯示的卡片不會被繪製，
/// 因此改用同套件的 captureFromLongWidget 在畫面外逐張渲染（高度依內容）。
/// 卡片本身已固定寬度、配色、字級縮放，不依賴外部 Theme / Localizations。
Future<Uint8List> _screenshotCard(Widget card) =>
    ScreenshotController().captureFromLongWidget(
      card,
      pixelRatio: 3.0,
      delay: const Duration(milliseconds: 80),
    );

class TripSharePage extends ConsumerStatefulWidget {
  const TripSharePage({
    super.key,
    required this.tripId,
    this.send = _systemShareText,
    this.shareImages = _systemShareImages,
    this.saveImage = _galSave,
    this.renderCard = _screenshotCard,
    this.makePdf = _makePdf,
    this.sharePdf = _systemSharePdf,
  });

  final String tripId;
  final TripShareSender send;
  final TripShareImagesSender shareImages;
  final TripShareImageSaver saveImage;
  final TripShareCardRenderer renderCard;
  final TripSharePdfMaker makePdf;
  final TripSharePdfSender sharePdf;

  @override
  ConsumerState<TripSharePage> createState() => _TripSharePageState();
}

class _TripSharePageState extends ConsumerState<TripSharePage> {
  /// null 表示尚未手動選擇：依旅程狀態決定（已完成 → 回顧版，其餘 → 規劃版）
  TripShareMode? _mode;
  bool _showExpenses = false;
  bool _showArrival = true;

  /// 預覽目前顯示第幾張（0 起算）
  int _cardIndex = 0;

  /// 正在執行的動作（null 表示閒置）；執行期間所有動作停用
  _ShareAction? _running;
  bool get _busy => _running != null;

  /// 最近一次讀到的資料（重新讀取期間沿用）
  TripShareData? _lastData;

  TripShareMode _effectiveMode(TripShareData data) =>
      _mode ??
      (data.tripStatus == TripStatus.done
          ? TripShareMode.recap
          : TripShareMode.plan);

  /// 依目前選項建立所有卡片
  List<TripShareCardWidget> _cards(TripShareData data,
      List<TripShareCardPage> pages, AppLocalizations l10n) {
    final mode = _effectiveMode(data);
    return [
      for (final p in pages)
        TripShareCardWidget(
          key: ValueKey('share-card-${p.index}'),
          data: data,
          page: p,
          l10n: l10n,
          mode: mode,
          showArrival: _showArrival,
          showExpenses: _showExpenses,
        ),
    ];
  }

  /// 執行動作期間鎖住按鈕；失敗時寫 log 並顯示友善訊息
  Future<void> _run(_ShareAction kind, Future<void> Function() action) async {
    final l10n = AppLocalizations.of(context);
    final messenger = ScaffoldMessenger.of(context);
    setState(() => _running = kind);
    try {
      await action();
    } catch (e, st) {
      debugPrint('旅程分享失敗（${kind.name}）：$e\n$st');
      messenger.showSnackBar(SnackBar(
        content: Text(kind == _ShareAction.pdf
            ? l10n.sharePdfFailed
            : '${l10n.shareFailed}：$e'),
      ));
    } finally {
      if (mounted) setState(() => _running = null);
    }
  }

  Future<List<Uint8List>> _renderAll(List<TripShareCardWidget> cards) async => [
        for (final c in cards) await widget.renderCard(c),
      ];

  Future<void> _shareImages(List<TripShareCardWidget> cards, String subject) =>
      _run(_ShareAction.images, () async {
        final images = await _renderAll(cards);
        await widget.shareImages(images, subject);
      });

  Future<void> _sharePdf(TripShareData data, AppLocalizations l10n) =>
      _run(_ShareAction.pdf, () async {
        final pdf = await widget.makePdf(data, l10n,
            mode: _effectiveMode(data),
            showArrival: _showArrival,
            showExpenses: _showExpenses);
        await widget.sharePdf(pdf, data.tripName);
      });

  Future<void> _saveImages(List<TripShareCardWidget> cards) =>
      _run(_ShareAction.save, () async {
        final l10n = AppLocalizations.of(context);
        final messenger = ScaffoldMessenger.of(context);
        final images = await _renderAll(cards);
        // 時間戳避免和之前存過的同名；同一批依序 _1、_2…
        final stamp = DateTime.now().millisecondsSinceEpoch;
        var saved = 0;
        for (final (i, bytes) in images.indexed) {
          if (await widget.saveImage(bytes, 'travel_trip_${stamp}_${i + 1}')) {
            saved++;
          }
        }
        messenger.showSnackBar(SnackBar(
          content: Text(saved == images.length
              ? l10n.shareSaved(saved)
              : l10n.shareSaveFailed),
        ));
      });

  Future<void> _shareText(List<TripShareLine> lines, String subject) =>
      _run(_ShareAction.text, () => widget.send(tripShareText(lines), subject));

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

  Widget _content(
      BuildContext context, AppLocalizations l10n, TripShareData data) {
    final mode = _effectiveMode(data);
    final pages = paginateTripShare(data);
    final cards = _cards(data, pages, l10n);
    // 張數變少時（例如切換選項）把目前位置夾回範圍內
    final index = _cardIndex.clamp(0, cards.length - 1);
    final scheme = Theme.of(context).colorScheme;
    final canShare = data.hasStops && !_busy;

    return Column(
      children: [
        Expanded(
          child: ListView(
            padding: const EdgeInsets.fromLTRB(16, 12, 16, 16),
            children: [
              // ── 模式 ──────────────────────────────────────────────────
              ThickSegmented<TripShareMode>(
                key: const ValueKey('share-mode'),
                segments: [
                  ThickSegment(
                      value: TripShareMode.plan, label: l10n.shareModePlan),
                  ThickSegment(
                      value: TripShareMode.recap, label: l10n.shareModeRecap),
                ],
                selected: mode,
                onChanged: (m) => setState(() => _mode = m),
              ),
              // 回顧版但旅程尚未完成：仍可選，提示內容可能不完整
              if (mode == TripShareMode.recap &&
                  data.tripStatus != TripStatus.done)
                _Hint(
                  key: const ValueKey('share-recap-warning'),
                  text: l10n.shareRecapNotEnded,
                  color: scheme.tertiary,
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
                // 規劃版圖片不畫到達狀態（只影響「分享文字」），說明一下
                subtitle: mode == TripShareMode.plan
                    ? Text(l10n.shareArrivalRecapOnly)
                    : null,
                value: _showArrival,
                onChanged: (v) => setState(() => _showArrival = v),
              ),
              const SizedBox(height: 8),

              // ── 預覽 ──────────────────────────────────────────────────
              Text(l10n.sharePreview,
                  style: Theme.of(context)
                      .textTheme
                      .titleSmall
                      ?.copyWith(fontWeight: FontWeight.w700)),
              if (cards.length > kTripShareLongTripCards)
                _Hint(
                  key: const ValueKey('share-long-trip'),
                  text: l10n.shareLongTrip(cards.length),
                  color: scheme.tertiary,
                ),
              const SizedBox(height: 8),
              _CardCarousel(
                cards: cards,
                index: index,
                onChanged: (i) => setState(() => _cardIndex = i),
              ),
            ],
          ),
        ),

        // ── 動作：沒有停靠點時停用並提示 ───────────────────────────────
        SafeArea(
          top: false,
          child: Padding(
            padding: const EdgeInsets.fromLTRB(16, 8, 16, 8),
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
                // 執行中：顯示進度與目前在做什麼
                if (_running != null)
                  Padding(
                    key: const ValueKey('share-progress'),
                    padding: const EdgeInsets.only(bottom: 8),
                    child: Row(
                      children: [
                        const SizedBox(
                            width: 16,
                            height: 16,
                            child: AppSpinner(strokeWidth: 2)),
                        const SizedBox(width: 10),
                        Expanded(
                          child: Text(
                            _running == _ShareAction.pdf
                                ? l10n.sharePdfGenerating
                                : l10n.shareWorking,
                            style: TextStyle(color: scheme.onSurfaceVariant),
                          ),
                        ),
                      ],
                    ),
                  ),
                // 2 × 2 排列，四顆按鈕同一種樣式（次要厚度按鈕、同高）：上排圖片 / PDF，下排儲存與純文字
                Row(
                  children: [
                    Expanded(
                      child: ThickButton(
                        key: const ValueKey('share-button'),
                        variant: ThickButtonVariant.secondary,
                        minHeight: 48,
                        padding: const EdgeInsets.symmetric(horizontal: 10),
                        onPressed: canShare
                            ? () => _shareImages(cards, data.tripName)
                            : null,
                        child: _ButtonLabel(icon: Icons.image_outlined, label: l10n.shareImages),
                      ),
                    ),
                    const SizedBox(width: 10),
                    Expanded(
                      child: ThickButton(
                        key: const ValueKey('share-pdf-button'),
                        variant: ThickButtonVariant.secondary,
                        minHeight: 48,
                        padding: const EdgeInsets.symmetric(horizontal: 10),
                        onPressed: canShare ? () => _sharePdf(data, l10n) : null,
                        child: _ButtonLabel(icon: Icons.picture_as_pdf_outlined, label: l10n.sharePdf),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 8),
                Row(
                  children: [
                    Expanded(
                      child: ThickButton(
                        key: const ValueKey('share-save-button'),
                        variant: ThickButtonVariant.secondary,
                        minHeight: 48,
                        padding: const EdgeInsets.symmetric(horizontal: 10),
                        onPressed: canShare ? () => _saveImages(cards) : null,
                        child: _ButtonLabel(icon: Icons.download_outlined, label: l10n.shareSaveImages),
                      ),
                    ),
                    const SizedBox(width: 10),
                    Expanded(
                      child: ThickButton(
                        key: const ValueKey('share-text-button'),
                        variant: ThickButtonVariant.secondary,
                        minHeight: 48,
                        padding: const EdgeInsets.symmetric(horizontal: 10),
                        onPressed: canShare
                            ? () => _shareText(
                                buildTripShareLines(data, l10n,
                                    mode: mode,
                                    showArrival: _showArrival,
                                    showExpenses: _showExpenses),
                                data.tripName)
                            : null,
                        child: _ButtonLabel(
                            icon: Icons.notes_outlined,
                            label: l10n.shareAsText),
                      ),
                    ),
                  ],
                ),
              ],
            ),
          ),
        ),
      ],
    );
  }
}

/// 按鈕內容：圖示＋文字（文字過長時縮小，不換行）
class _ButtonLabel extends StatelessWidget {
  const _ButtonLabel({required this.icon, required this.label});

  final IconData icon;
  final String label;

  @override
  Widget build(BuildContext context) => FittedBox(
        fit: BoxFit.scaleDown,
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(icon, size: 19),
            const SizedBox(width: 6),
            Text(label),
          ],
        ),
      );
}

/// 一行小提示（圖示 + 文字）
class _Hint extends StatelessWidget {
  const _Hint({super.key, required this.text, required this.color});

  final String text;
  final Color color;

  @override
  Widget build(BuildContext context) => Padding(
        padding: const EdgeInsets.only(top: 8),
        child: Row(
          children: [
            Icon(Icons.info_outline, size: 18, color: color),
            const SizedBox(width: 6),
            Expanded(child: Text(text, style: TextStyle(color: color))),
          ],
        ),
      );
}

/// 卡片預覽：一次顯示一張，左右滑動（或點兩側箭頭、下方圓點）切換。
///
/// 卡片高度依內容而定，放在可捲動的頁面中，因此不用固定高度的 PageView，
/// 改以水平拖曳手勢切換；寬度不足 360dp 時等比縮小。
class _CardCarousel extends StatelessWidget {
  const _CardCarousel({
    required this.cards,
    required this.index,
    required this.onChanged,
  });

  final List<Widget> cards;
  final int index;
  final ValueChanged<int> onChanged;

  void _go(int i) {
    if (i >= 0 && i < cards.length && i != index) onChanged(i);
  }

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final multi = cards.length > 1;

    return Column(
      key: const ValueKey('share-preview'),
      children: [
        GestureDetector(
          behavior: HitTestBehavior.opaque,
          // 向左滑 → 下一張；向右滑 → 上一張
          onHorizontalDragEnd: (d) {
            final v = d.primaryVelocity ?? 0;
            if (v < -100) _go(index + 1);
            if (v > 100) _go(index - 1);
          },
          child: Container(
            padding: const EdgeInsets.all(12),
            decoration: BoxDecoration(
              color: const Color(0xFFE7ECEB), // 固定淺灰底，襯出白色卡片
              borderRadius: BorderRadius.circular(16),
            ),
            child: FittedBox(
              fit: BoxFit.scaleDown,
              child: AnimatedSwitcher(
                duration: const Duration(milliseconds: 200),
                child: cards[index],
              ),
            ),
          ),
        ),
        if (multi)
          Padding(
            padding: const EdgeInsets.only(top: 6),
            child: Row(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                IconButton(
                  key: const ValueKey('share-prev'),
                  onPressed: index > 0 ? () => _go(index - 1) : null,
                  icon: const Icon(Icons.chevron_left),
                ),
                // 張數多時圓點會放不下，改顯示「3 / 12」
                if (cards.length > 8)
                  Text('${index + 1} / ${cards.length}',
                      key: const ValueKey('share-page-label'))
                else
                  for (var i = 0; i < cards.length; i++)
                    GestureDetector(
                      onTap: () => _go(i),
                      child: Container(
                        width: i == index ? 16 : 7,
                        height: 7,
                        margin: const EdgeInsets.symmetric(horizontal: 3),
                        decoration: BoxDecoration(
                          color: i == index
                              ? scheme.primary
                              : scheme.outlineVariant,
                          borderRadius: BorderRadius.circular(4),
                        ),
                      ),
                    ),
                IconButton(
                  key: const ValueKey('share-next'),
                  onPressed:
                      index < cards.length - 1 ? () => _go(index + 1) : null,
                  icon: const Icon(Icons.chevron_right),
                ),
              ],
            ),
          ),
      ],
    );
  }
}

/// 分享頁的動作種類（用來顯示進度與錯誤訊息）
enum _ShareAction { images, save, pdf, text }
