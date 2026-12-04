import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../../core/l10n/app_localizations.dart';
import '../../../marker/domain/entities/marker_category.dart';
import '../../../marker/presentation/models/map_picker_result.dart';
import '../../../marker/presentation/pages/map_picker_page.dart';
import '../../domain/entities/trip_entity.dart';
import '../../domain/entities/trip_stop_entity.dart';
import '../providers/trip_provider.dart';
import '../trip_l10n.dart';
import '../utils/trip_format.dart';

// ══════════════════════════════════════════════════════════════════════════════
// StopEditPage：新增 / 編輯旅程地點
// ══════════════════════════════════════════════════════════════════════════════
//
// - 新增模式（stop == null）：座標由「從地圖新增」帶入；名稱預填地圖上
//   用地點搜尋選到的名稱（沒有搜尋則空白）；
//   地圖偵測到的國家只顯示作參考，不寫入任何欄位
// - 編輯模式：可刪除（不會刪除任何標記）；改所在 Day 時排到新那一天最後
// - 座標可點擊，重新用 MapPickerPage 選點
// - 狀態只顯示、不可在此變更（在詳情頁地點列點狀態標籤變更）
// - 儲存時地點已不存在（StateError）→ 顯示「這個地點已不存在」並返回

/// 開啟地圖選點頁（沿用標記功能的 MapPickerPage，並開啟地點搜尋），取消時回傳 null
Future<MapPickerResult?> pickLocationOnMap(BuildContext context) =>
    Navigator.of(context).push<MapPickerResult>(
      MaterialPageRoute(
          builder: (_) => const MapPickerPage(enableSearch: true)),
    );

class StopEditPage extends ConsumerStatefulWidget {
  /// 新增地點
  const StopEditPage.create({
    super.key,
    required this.trip,
    required int this.initialDayIndex,
    required double this.initialLatitude,
    required double this.initialLongitude,
    this.detectedCountry,
    this.initialName,
    this.pickLocation = pickLocationOnMap,
  }) : stop = null;

  /// 編輯既有地點
  const StopEditPage.edit({
    super.key,
    required this.trip,
    required TripStopEntity this.stop,
    this.pickLocation = pickLocationOnMap,
  })  : initialDayIndex = null,
        initialLatitude = null,
        initialLongitude = null,
        detectedCountry = null,
        initialName = null;

  final TripEntity trip;
  final TripStopEntity? stop;
  final int? initialDayIndex;
  final double? initialLatitude;
  final double? initialLongitude;

  /// 地圖偵測到的國家（僅顯示參考）
  final String? detectedCountry;

  /// 新增時預填的名稱（在地圖上用地點搜尋選到的名稱）；可自行修改
  final String? initialName;

  /// 重新選點的方式；預設開啟 MapPickerPage，測試時可替換
  final Future<MapPickerResult?> Function(BuildContext context) pickLocation;

  @override
  ConsumerState<StopEditPage> createState() => _StopEditPageState();
}

class _StopEditPageState extends ConsumerState<StopEditPage> {
  final _formKey = GlobalKey<FormState>();
  late final TextEditingController _name;
  late final TextEditingController _budget;
  late final TextEditingController _note;

  late int _dayIndex;
  String? _plannedTime; // "HH:mm"
  String? _category;
  late double _latitude;
  late double _longitude;
  String? _detectedCountry;
  bool _saving = false;

  bool get _isEdit => widget.stop != null;

  @override
  void initState() {
    super.initState();
    final s = widget.stop;
    // 新增時：有搜尋選到的地點名稱就預填，否則空白
    _name = TextEditingController(text: s?.name ?? widget.initialName ?? '');
    _budget = TextEditingController(
        text: s?.budget == null ? '' : _plainNumber(s!.budget!));
    _note = TextEditingController(text: s?.note ?? '');
    _dayIndex = s?.dayIndex ?? widget.initialDayIndex!;
    _plannedTime = s?.plannedTime;
    _category = s == null ? MarkerCategory.attraction.name : s.category;
    _latitude = s?.latitude ?? widget.initialLatitude!;
    _longitude = s?.longitude ?? widget.initialLongitude!;
    _detectedCountry = widget.detectedCountry;
  }

  @override
  void dispose() {
    _name.dispose();
    _budget.dispose();
    _note.dispose();
    super.dispose();
  }

  static String _plainNumber(double v) =>
      v == v.roundToDouble() ? v.toInt().toString() : v.toString();

  /// 可選的天數：旅程天數範圍；若地點目前所在天超出（例如日期未設定），也保留該天
  int get _dayCount {
    final byDates =
        tripDayCountFromDates(widget.trip.startDate, widget.trip.endDate);
    return _dayIndex + 1 > byDates ? _dayIndex + 1 : byDates;
  }

  double? get _parsedBudget {
    final text = _budget.text.trim().replaceAll(',', '');
    return text.isEmpty ? null : double.tryParse(text);
  }

  Future<void> _pickTime() async {
    final parts = _plannedTime?.split(':');
    final initial = parts != null && parts.length == 2
        ? TimeOfDay(
            hour: int.tryParse(parts[0]) ?? 9,
            minute: int.tryParse(parts[1]) ?? 0)
        : const TimeOfDay(hour: 9, minute: 0);
    final picked = await showTimePicker(context: context, initialTime: initial);
    if (picked != null) {
      setState(() => _plannedTime =
          '${picked.hour.toString().padLeft(2, '0')}:${picked.minute.toString().padLeft(2, '0')}');
    }
  }

  Future<void> _repickLocation() async {
    final result = await widget.pickLocation(context);
    if (result == null || !mounted) return;
    setState(() {
      _latitude = result.latLng.latitude;
      _longitude = result.latLng.longitude;
      _detectedCountry = result.detectedCountry; // 仍然只是參考
      // 重新選點時用搜尋選了地點：只在名稱還空白時填入，不覆蓋已輸入的名稱
      final searched = result.placeName;
      if (searched != null && _name.text.trim().isEmpty) _name.text = searched;
    });
  }

  Future<void> _save() async {
    final l10n = AppLocalizations.of(context);
    if (!_formKey.currentState!.validate()) return;
    final notifier = ref.read(tripNotifierProvider.notifier);
    final messenger = ScaffoldMessenger.of(context);
    final navigator = Navigator.of(context);
    final note = _note.text.trim().isEmpty ? null : _note.text.trim();

    setState(() => _saving = true);
    try {
      final original = widget.stop;
      if (original == null) {
        // 新增：排在所選那一天的最後
        await notifier.addStop(
          tripId: widget.trip.id,
          dayIndex: _dayIndex,
          name: _name.text.trim(),
          latitude: _latitude,
          longitude: _longitude,
          plannedTime: _plannedTime,
          category: _category,
          budget: _parsedBudget,
          note: note,
        );
      } else {
        // 編輯：狀態、抵達紀錄、標記關聯等沿用原值；改 Day 時由 notifier 排到最後
        await notifier.updateStop(original.copyWith(
          name: _name.text.trim(),
          dayIndex: _dayIndex,
          plannedTime: _plannedTime,
          category: _category,
          budget: _parsedBudget,
          note: note,
          latitude: _latitude,
          longitude: _longitude,
        ));
      }
      navigator.pop();
    } on StateError {
      messenger.showSnackBar(SnackBar(content: Text(l10n.stopNotFound)));
      navigator.pop();
    } catch (e) {
      messenger.showSnackBar(SnackBar(content: Text('$e')));
      if (mounted) setState(() => _saving = false);
    }
  }

  Future<void> _delete() async {
    final l10n = AppLocalizations.of(context);
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(l10n.stopDelete),
        content: Text(l10n.stopDeleteConfirm),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: Text(l10n.cancel),
          ),
          FilledButton(
            style: FilledButton.styleFrom(backgroundColor: Colors.red),
            onPressed: () => Navigator.pop(ctx, true),
            child: Text(l10n.delete),
          ),
        ],
      ),
    );
    if (confirmed != true || !mounted) return;

    final navigator = Navigator.of(context);
    final messenger = ScaffoldMessenger.of(context);
    setState(() => _saving = true);
    try {
      await ref
          .read(tripNotifierProvider.notifier)
          .deleteStop(tripId: widget.trip.id, stopId: widget.stop!.id);
      navigator.pop();
    } catch (e) {
      messenger.showSnackBar(SnackBar(content: Text('$e')));
      if (mounted) setState(() => _saving = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final theme = Theme.of(context);

    return Scaffold(
      appBar: AppBar(
        title: Text(_isEdit ? l10n.stopEdit : l10n.stopNew),
        actions: [
          if (_isEdit)
            IconButton(
              tooltip: l10n.stopDelete,
              icon: const Icon(Icons.delete_outline),
              onPressed: _saving ? null : _delete,
            ),
          TextButton(
            onPressed: _saving ? null : _save,
            child: Text(l10n.save),
          ),
        ],
      ),
      body: Form(
        key: _formKey,
        child: ListView(
          padding: const EdgeInsets.fromLTRB(16, 16, 16, 32),
          children: [
            // 名稱（必填）
            TextFormField(
              controller: _name,
              autofocus: !_isEdit,
              textInputAction: TextInputAction.next,
              decoration: InputDecoration(
                labelText: l10n.stopName,
                prefixIcon: const Icon(Icons.place_outlined),
              ),
              validator: (v) => v == null || v.trim().isEmpty
                  ? l10n.stopNameRequired
                  : null,
            ),
            const SizedBox(height: 12),

            // 所在 Day（限旅程天數範圍）
            DropdownButtonFormField<int>(
              initialValue: _dayIndex,
              decoration: InputDecoration(
                labelText: l10n.stopDay,
                prefixIcon: const Icon(Icons.view_day_outlined),
              ),
              items: [
                for (var i = 0; i < _dayCount; i++)
                  DropdownMenuItem(
                    value: i,
                    child: Text(
                      '${l10n.tripDayTab(i + 1)}  '
                      '${formatTripShortDate(tripDayDate(widget.trip, i), l10n)}',
                    ),
                  ),
              ],
              onChanged: (v) {
                if (v != null) setState(() => _dayIndex = v);
              },
            ),
            const SizedBox(height: 12),

            // 預計時間（選填）
            InputDecorator(
              decoration: InputDecoration(
                labelText: l10n.stopTime,
                prefixIcon: const Icon(Icons.schedule_outlined),
                suffixIcon: _plannedTime == null
                    ? null
                    : IconButton(
                        tooltip: l10n.stopTimeNone,
                        icon: const Icon(Icons.clear),
                        onPressed: () => setState(() => _plannedTime = null),
                      ),
              ),
              child: InkWell(
                onTap: _pickTime,
                child: Text(_plannedTime ?? l10n.stopTimeNone),
              ),
            ),
            const SizedBox(height: 12),

            // 種類（沿用標記種類）
            DropdownButtonFormField<String?>(
              initialValue: _category,
              isExpanded: true,
              decoration: InputDecoration(
                labelText: l10n.stopCategory,
                prefixIcon: const Icon(Icons.category_outlined),
              ),
              items: [
                DropdownMenuItem<String?>(
                    value: null, child: Text(l10n.stopCategoryNone)),
                for (final c in MarkerCategory.values)
                  DropdownMenuItem<String?>(
                    value: c.name,
                    child: Text(c.localizedDisplay(l10n.isEn)),
                  ),
              ],
              onChanged: (v) => setState(() => _category = v),
            ),
            const SizedBox(height: 12),

            // 預算（選填，不可為負）
            TextFormField(
              controller: _budget,
              keyboardType: const TextInputType.numberWithOptions(
                  decimal: true, signed: true),
              decoration: InputDecoration(
                labelText: l10n.stopBudget,
                prefixIcon: const Icon(Icons.savings_outlined),
                suffixText: widget.trip.currency,
              ),
              validator: (v) {
                final text = (v ?? '').trim().replaceAll(',', '');
                if (text.isEmpty) return null;
                final value = double.tryParse(text);
                if (value == null || !value.isFinite) {
                  return l10n.tripBudgetInvalid;
                }
                if (value < 0) return l10n.tripBudgetNegative;
                return null;
              },
            ),
            const SizedBox(height: 12),

            // 座標（點擊重新選點）
            Card(
              margin: EdgeInsets.zero,
              child: ListTile(
                key: const ValueKey('stop-location'),
                leading: const Icon(Icons.map_outlined),
                title: Text(l10n.stopLocation),
                subtitle: Text(
                  '${_latitude.toStringAsFixed(6)}, ${_longitude.toStringAsFixed(6)}\n'
                  '${l10n.stopLocationHint}',
                ),
                isThreeLine: true,
                trailing: const Icon(Icons.chevron_right),
                onTap: _saving ? null : _repickLocation,
              ),
            ),
            if (_detectedCountry != null)
              Padding(
                padding: const EdgeInsets.only(top: 6, left: 4),
                child: Text(
                  l10n.stopDetectedCountry(_detectedCountry!),
                  style: theme.textTheme.bodySmall
                      ?.copyWith(color: theme.colorScheme.onSurfaceVariant),
                ),
              ),
            const SizedBox(height: 12),

            // 備註
            TextFormField(
              controller: _note,
              minLines: 2,
              maxLines: 5,
              decoration: InputDecoration(
                labelText: l10n.stopNote,
                prefixIcon: const Icon(Icons.notes_outlined),
                alignLabelWithHint: true,
              ),
            ),

            // 狀態：只顯示（編輯時）
            if (_isEdit) ...[
              const SizedBox(height: 16),
              Row(
                children: [
                  Icon(Icons.flag_circle_outlined,
                      size: 18, color: theme.colorScheme.onSurfaceVariant),
                  const SizedBox(width: 6),
                  Text(l10n.stopStatusLabel(widget.stop!.status)),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Text(
                      l10n.stopStatusReadOnly,
                      style: theme.textTheme.bodySmall?.copyWith(
                          color: theme.colorScheme.onSurfaceVariant),
                    ),
                  ),
                ],
              ),
            ],
          ],
        ),
      ),
    );
  }
}
