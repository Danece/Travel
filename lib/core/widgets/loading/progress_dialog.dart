import 'package:flutter/foundation.dart' show ValueListenable;
import 'package:flutter/material.dart';

import '../../theme/app_tokens.dart';
import '../../theme/thick_shape.dart';
import '../thick/thick_button.dart';
import 'app_loading.dart';

// ══════════════════════════════════════════════════════════════════════════════
// 長時間作業的進度對話框（備份、還原）
// ══════════════════════════════════════════════════════════════════════════════
//
// 全螢幕半透明遮罩 + 置中卡片，不可點外面或按返回鍵關閉：
//   環形進度（百分比）→ 標題 →「請勿關閉 App」→ 步驟清單 → 取消（次按鈕）
// 步驟：已完成＝實心勾、進行中＝小轉圈、未開始＝虛線圈。
// 內容由 [ValueListenable<OperationProgress>] 驅動，作業端只要更新 value。

/// 對話框目前的狀態
@immutable
class OperationProgress {
  const OperationProgress({
    required this.step,
    this.detail,
    this.overall,
    this.cancellable = true,
    this.cancelling = false,
  });

  /// 進行中的步驟（0 起算）
  final int step;

  /// 進行中步驟的補充文字（例如「照片 25 / 40」）
  final String? detail;

  /// 整體完成比例 0–1；null 為不定進度
  final double? overall;

  /// 取消鍵是否可按
  final bool cancellable;

  /// 已按下取消、等待作業停下
  final bool cancelling;

  OperationProgress copyWith({
    int? step,
    String? detail,
    double? overall,
    bool? cancellable,
    bool? cancelling,
  }) =>
      OperationProgress(
        step: step ?? this.step,
        detail: detail ?? this.detail,
        overall: overall ?? this.overall,
        cancellable: cancellable ?? this.cancellable,
        cancelling: cancelling ?? this.cancelling,
      );
}

/// 顯示進度對話框；回傳的 Future 在呼叫端 `Navigator.pop` 後完成。
/// [onCancel] 為 null 時不顯示取消鍵。
Future<void> showOperationProgressDialog(
  BuildContext context, {
  required String title,
  required String subtitle,
  required List<String> steps,
  required ValueNotifier<OperationProgress> progress,
  String? cancelLabel,
  String? cancellingLabel,
  VoidCallback? onCancel,
}) =>
    showDialog<void>(
      context: context,
      barrierDismissible: false,
      barrierColor: const Color(0x80002822), // rgba(0,40,34,.5)
      builder: (_) => PopScope(
        canPop: false,
        child: OperationProgressDialog(
          title: title,
          subtitle: subtitle,
          steps: steps,
          progress: progress,
          cancelLabel: cancelLabel,
          cancellingLabel: cancellingLabel,
          onCancel: onCancel,
        ),
      ),
    );

class OperationProgressDialog extends StatelessWidget {
  const OperationProgressDialog({
    super.key,
    required this.title,
    required this.subtitle,
    required this.steps,
    required this.progress,
    this.cancelLabel,
    this.cancellingLabel,
    this.onCancel,
  });

  final String title;
  final String subtitle;
  final List<String> steps;
  final ValueListenable<OperationProgress> progress;
  final String? cancelLabel;
  final String? cancellingLabel;
  final VoidCallback? onCancel;

  @override
  Widget build(BuildContext context) {
    final p = TmPalette.of(context);
    return Dialog(
      key: const Key('operation-progress-dialog'),
      insetPadding: const EdgeInsets.symmetric(horizontal: 28),
      backgroundColor: p.background,
      child: ValueListenableBuilder<OperationProgress>(
        valueListenable: progress,
        builder: (context, s, _) {
          final percent = s.overall == null ? null : (s.overall! * 100).round();
          return Padding(
            padding: const EdgeInsets.fromLTRB(22, 24, 22, 22),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                AppProgressRing(
                  key: const Key('progress-ring'),
                  value: s.overall,
                  child: percent == null
                      ? null
                      : Text(
                          '$percent%',
                          style: TextStyle(
                            fontSize: 24,
                            fontWeight: FontWeight.w900,
                            color: p.primaryDark,
                          ),
                        ),
                ),
                const SizedBox(height: 14),
                Text(
                  title,
                  textAlign: TextAlign.center,
                  style: const TextStyle(
                      fontSize: 18, fontWeight: FontWeight.w700),
                ),
                const SizedBox(height: 2),
                Text(
                  subtitle,
                  textAlign: TextAlign.center,
                  style: TextStyle(fontSize: 12.5, color: p.muted),
                ),
                const SizedBox(height: 14),
                _StepList(steps: steps, current: s.step, detail: s.detail),
                if (onCancel != null) ...[
                  const SizedBox(height: 16),
                  SizedBox(
                    width: double.infinity,
                    child: ThickButton(
                      key: const Key('progress-cancel'),
                      variant: ThickButtonVariant.secondary,
                      minHeight: 46,
                      onPressed:
                          s.cancellable && !s.cancelling ? onCancel : null,
                      child: Text(s.cancelling
                          ? (cancellingLabel ?? '…')
                          : (cancelLabel ?? '')),
                    ),
                  ),
                ],
              ],
            ),
          );
        },
      ),
    );
  }
}

class _StepList extends StatelessWidget {
  const _StepList({
    required this.steps,
    required this.current,
    required this.detail,
  });

  final List<String> steps;
  final int current;
  final String? detail;

  @override
  Widget build(BuildContext context) {
    final p = TmPalette.of(context);
    return Container(
      padding: const EdgeInsets.fromLTRB(14, 6, 14, 9),
      decoration: ShapeDecoration(
        color: p.field,
        shape: ThickShape(
          side: BorderSide(color: p.border, width: TmThickness.side),
          radius: TmRadius.field,
          bottomWidth: TmThickness.fieldBottom,
          bottomColor: p.borderStrong,
        ),
      ),
      child: Column(
        children: [
          for (var i = 0; i < steps.length; i++)
            SizedBox(
              height: 40,
              child: Row(
                key: Key('progress-step-$i'),
                children: [
                  _StepMark(state: i < current
                      ? _StepState.done
                      : i == current
                          ? _StepState.active
                          : _StepState.pending),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Text(
                      i == current && detail != null
                          ? '${steps[i]}　$detail'
                          : steps[i],
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        fontSize: 14.5,
                        fontWeight:
                            i == current ? FontWeight.w700 : FontWeight.w400,
                        color: i > current
                            ? p.muted
                            : Theme.of(context).colorScheme.onSurface,
                      ),
                    ),
                  ),
                ],
              ),
            ),
        ],
      ),
    );
  }
}

enum _StepState { done, active, pending }

class _StepMark extends StatelessWidget {
  const _StepMark({required this.state});
  final _StepState state;

  @override
  Widget build(BuildContext context) {
    final p = TmPalette.of(context);
    return SizedBox(
      width: 26,
      height: 26,
      child: switch (state) {
        // 已完成：實心勾（主色圓、深色外框與底邊）
        _StepState.done => DecoratedBox(
            decoration: ShapeDecoration(
              color: p.primary,
              shape: ThickShape(
                side: BorderSide(color: p.primaryDark, width: TmThickness.side),
                radius: 13,
                bottomWidth: 3,
              ),
            ),
            child: const Icon(Icons.check_rounded,
                size: 16, color: Colors.white),
          ),
        // 進行中：小轉圈
        _StepState.active => const AppSpinner(size: 26, strokeWidth: 3),
        // 未開始：虛線圈
        _StepState.pending => CustomPaint(
            painter: _DashedCirclePainter(color: p.borderStrong),
          ),
      },
    );
  }
}

class _DashedCirclePainter extends CustomPainter {
  _DashedCirclePainter({required this.color});
  final Color color;

  @override
  void paint(Canvas canvas, Size size) {
    const dashes = 12;
    final rect = (Offset.zero & size).deflate(1.5);
    final paint = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = 2
      ..color = color;
    const sweep = 2 * 3.141592653589793 / dashes;
    for (var i = 0; i < dashes; i++) {
      canvas.drawArc(rect, i * sweep, sweep * 0.55, false, paint);
    }
  }

  @override
  bool shouldRepaint(_DashedCirclePainter old) => old.color != color;
}
