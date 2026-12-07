import 'package:flutter/material.dart';

import '../../../../core/l10n/app_localizations.dart';
import '../../domain/services/arrival_matcher.dart';
import '../trip_l10n.dart';
import '../utils/trip_format.dart';

/// 「重新比對標記」預覽：列出「地點 ← 標記（日期、距離）」，預設全部勾選。
///
/// 回傳使用者勾選的項目（依原順序）；取消或關閉時回傳 null。
/// 此對話框不寫入任何資料，確認後由呼叫端寫入。
Future<List<ArrivalMatch>?> showRematchPreviewDialog(
  BuildContext context,
  List<ArrivalMatch> matches,
) {
  return showDialog<List<ArrivalMatch>>(
    context: context,
    builder: (_) => _RematchPreviewDialog(matches: matches),
  );
}

class _RematchPreviewDialog extends StatefulWidget {
  const _RematchPreviewDialog({required this.matches});

  final List<ArrivalMatch> matches;

  @override
  State<_RematchPreviewDialog> createState() => _RematchPreviewDialogState();
}

class _RematchPreviewDialogState extends State<_RematchPreviewDialog> {
  /// 已勾選的地點 id（一個地點最多一筆配對，可當作唯一鍵）
  late final Set<String> _checked = {
    for (final m in widget.matches) m.stop.id,
  };

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final selected =
        widget.matches.where((m) => _checked.contains(m.stop.id)).toList();

    return AlertDialog(
      title: Text(l10n.rematchTitle),
      contentPadding: const EdgeInsets.fromLTRB(8, 16, 8, 0),
      content: SizedBox(
        width: double.maxFinite,
        child: ListView(
          shrinkWrap: true,
          children: [
            for (final m in widget.matches)
              CheckboxListTile(
                key: ValueKey('rematch-${m.stop.id}'),
                value: _checked.contains(m.stop.id),
                onChanged: (v) => setState(() => v == true
                    ? _checked.add(m.stop.id)
                    : _checked.remove(m.stop.id)),
                title: Text('${m.stop.name} ← ${m.marker.title}'),
                subtitle: Text(
                  // 標記時間：只有日期時「3/15」，有時間時「3/15 14:05」
                  '${formatArrivalTime(m.marker.createdAt)}・'
                  '${l10n.rematchDistance(m.distanceMeters.round())}'
                  // 第二輪靠寬限日配上的項目加註，使用者可自行取消勾選
                  '${m.viaGrace ? l10n.rematchGraceTag : ''}',
                ),
                controlAffinity: ListTileControlAffinity.leading,
              ),
          ],
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(context),
          child: Text(l10n.cancel),
        ),
        FilledButton(
          onPressed:
              selected.isEmpty ? null : () => Navigator.pop(context, selected),
          child: Text(l10n.rematchConfirm(selected.length)),
        ),
      ],
    );
  }
}
