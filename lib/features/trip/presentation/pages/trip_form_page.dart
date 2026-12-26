import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../../core/l10n/app_localizations.dart';
import '../../domain/entities/trip_entity.dart';
import '../../domain/entities/trip_status.dart';
import '../providers/trip_provider.dart';
import '../trip_l10n.dart';
import '../utils/trip_format.dart';
import '../widgets/trip_delete.dart';
import '../widgets/trip_widgets.dart';
import '../../../../core/widgets/loading/app_loading.dart';

// ══════════════════════════════════════════════════════════════════════════════
// TripFormPage：新增（/trips/new）與編輯（/trips/:id/edit）旅程
// ══════════════════════════════════════════════════════════════════════════════
//
// 驗證：
//   - 名稱必填、起訖日期必填且結束不可早於開始、預算不可為負數
//   - 編輯時若縮短日期會讓既有地點的 day_index 超出新天數 → 阻擋儲存並提示，
//     不會自動刪除或搬移任何地點
//   - 儲存時若旅程已被刪除（StateError）→ 顯示「這趟旅程已不存在」並回列表

class TripFormPage extends ConsumerWidget {
  const TripFormPage({super.key, this.tripId});

  /// null 為新增；有值為編輯
  final String? tripId;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = AppLocalizations.of(context);
    final id = tripId;

    if (id == null) return const _TripForm(original: null);

    // 編輯：先載入原本的旅程
    return ref.watch(tripDetailProvider(id)).when(
          loading: () => Scaffold(
            appBar: AppBar(title: Text(l10n.tripEdit)),
            body: const TripLoadingSkeleton(itemCount: 1),
          ),
          error: (e, _) => Scaffold(
            appBar: AppBar(title: Text(l10n.tripEdit)),
            body: TripErrorView(
              error: e,
              l10n: l10n,
              onRetry: () => ref.invalidate(tripDetailProvider(id)),
            ),
          ),
          data: (trip) => trip == null
              ? Scaffold(
                  appBar: AppBar(title: Text(l10n.tripEdit)),
                  body: TripNotFoundView(
                      l10n: l10n, onBack: () => context.go('/trips')),
                )
              : _TripForm(key: ValueKey(trip.id), original: trip),
        );
  }
}

class _TripForm extends ConsumerStatefulWidget {
  const _TripForm({super.key, required this.original});

  final TripEntity? original;

  @override
  ConsumerState<_TripForm> createState() => _TripFormState();
}

class _TripFormState extends ConsumerState<_TripForm> {
  final _formKey = GlobalKey<FormState>();
  late final TextEditingController _name;
  late final TextEditingController _budget;
  late final TextEditingController _note;

  String? _country;
  DateTimeRange? _range;
  late String _currency;
  late TripStatus _status;
  bool _saving = false;

  /// 刪除進行中：避免重複點擊，也暫停儲存
  bool _deleting = false;

  bool get _isEdit => widget.original != null;

  @override
  void initState() {
    super.initState();
    final t = widget.original;
    _name = TextEditingController(text: t?.name ?? '');
    _budget = TextEditingController(
        text: t?.budget == null ? '' : _plainNumber(t!.budget!));
    _note = TextEditingController(text: t?.note ?? '');
    _country = t?.country;
    // 日期未設定（1970-01-01）時不預填，讓使用者重新選擇
    _range = t == null || isUnsetDate(t.startDate) || isUnsetDate(t.endDate)
        ? null
        : DateTimeRange(start: t.startDate, end: t.endDate);
    _currency = t?.currency ?? 'TWD';
    _status = t?.status ?? TripStatus.planning;
  }

  @override
  void dispose() {
    _name.dispose();
    _budget.dispose();
    _note.dispose();
    super.dispose();
  }

  /// 12000.0 → "12000"；12.5 → "12.5"
  static String _plainNumber(double v) =>
      v == v.roundToDouble() ? v.toInt().toString() : v.toString();

  Future<void> _pickRange() async {
    final now = DateTime.now();
    final picked = await showDateRangePicker(
      context: context,
      firstDate: DateTime(2000),
      lastDate: DateTime(2100),
      initialDateRange: _range ??
          DateTimeRange(
              start: DateUtils.dateOnly(now),
              end: DateUtils.dateOnly(now).add(const Duration(days: 2))),
    );
    if (picked != null) setState(() => _range = picked);
  }

  /// 選填的預算：空白 → null；非數字或負數由 validator 擋下
  double? get _parsedBudget {
    final text = _budget.text.trim().replaceAll(',', '');
    return text.isEmpty ? null : double.tryParse(text);
  }

  Future<void> _save() async {
    final l10n = AppLocalizations.of(context);
    if (!_formKey.currentState!.validate()) return;
    final range = _range!;
    final notifier = ref.read(tripNotifierProvider.notifier);
    final messenger = ScaffoldMessenger.of(context);
    final original = widget.original;

    setState(() => _saving = true);
    try {
      // 編輯時先檢查縮短日期：不可讓既有地點落在新天數之外（只檢查，不搬移、不刪除）
      if (original != null) {
        final newDays = tripDayCountFromDates(range.start, range.end);
        final stops = await ref.read(tripStopsProvider(original.id).future);
        final beyond = stopsBeyondDayCount(stops, newDays);
        if (beyond.isNotEmpty) {
          if (!mounted) return;
          setState(() => _saving = false); // 顯示提示時不要讓儲存鈕持續轉圈
          await _showShrinkBlocked(beyond, l10n);
          return;
        }
      }

      if (original == null) {
        await notifier.createTrip(
          name: _name.text.trim(),
          startDate: DateUtils.dateOnly(range.start),
          endDate: DateUtils.dateOnly(range.end),
          country: _country,
          budget: _parsedBudget,
          currency: _currency,
          status: _status,
          note: _note.text.trim().isEmpty ? null : _note.text.trim(),
        );
      } else {
        await notifier.updateTrip(original.copyWith(
          name: _name.text.trim(),
          startDate: DateUtils.dateOnly(range.start),
          endDate: DateUtils.dateOnly(range.end),
          country: _country,
          budget: _parsedBudget,
          currency: _currency,
          status: _status,
          note: _note.text.trim().isEmpty ? null : _note.text.trim(),
        ));
      }
      if (mounted) context.pop();
    } on StateError {
      // 編輯途中旅程已被刪除
      messenger.showSnackBar(SnackBar(content: Text(l10n.tripNotFound)));
      if (mounted) context.go('/trips');
    } catch (e) {
      messenger.showSnackBar(SnackBar(content: Text('$e')));
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  Future<void> _showShrinkBlocked(
      Map<int, int> beyond, AppLocalizations l10n) =>
      showDialog<void>(
        context: context,
        builder: (ctx) => AlertDialog(
          icon: const Icon(Icons.warning_amber_outlined,
              size: 40, color: Colors.orange),
          content: Text([
            for (final MapEntry(key: day, value: count) in beyond.entries)
              l10n.tripShrinkBlocked(day + 1, count),
          ].join('\n')),
          actions: [
            FilledButton(
              onPressed: () => Navigator.pop(ctx),
              child: Text(l10n.gotIt),
            ),
          ],
        ),
      );

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final currencies = [
      ...tripCurrencies,
      if (!tripCurrencies.contains(_currency)) _currency,
    ];

    return Scaffold(
      appBar: AppBar(
        title: Text(_isEdit ? l10n.tripEdit : l10n.tripNew),
        actions: [
          TextButton(
            onPressed: _saving || _deleting ? null : _save,
            child: _saving
                ? const SizedBox(
                    width: 18,
                    height: 18,
                    child: AppSpinner(strokeWidth: 2))
                : Text(l10n.save),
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
              textInputAction: TextInputAction.next,
              decoration: InputDecoration(
                labelText: l10n.tripName,
                prefixIcon: const Icon(Icons.luggage_outlined),
              ),
              validator: (v) => v == null || v.trim().isEmpty
                  ? l10n.tripNameRequired
                  : null,
            ),
            const SizedBox(height: 12),

            // 國家（選填）
            TripCountryDropdown(
              value: _country,
              l10n: l10n,
              onChanged: (v) => setState(() => _country = v),
            ),
            const SizedBox(height: 12),

            // 起訖日期（必填）
            FormField<DateTimeRange>(
              validator: (_) {
                final r = _range;
                if (r == null) return l10n.tripDatesRequired;
                if (r.end.isBefore(r.start)) return l10n.tripDatesInvalid;
                return null;
              },
              builder: (field) => InkWell(
                onTap: () async {
                  await _pickRange();
                  field.didChange(_range);
                },
                child: InputDecorator(
                  decoration: InputDecoration(
                    labelText: l10n.tripDates,
                    prefixIcon: const Icon(Icons.date_range_outlined),
                    errorText: field.errorText,
                  ),
                  child: Text(
                    _range == null
                        ? l10n.tripDatesRequired
                        : '${formatTripRange(_range!.start, _range!.end, l10n)}'
                            '  （${l10n.tripDayCount(tripDayCountFromDates(_range!.start, _range!.end))}）',
                  ),
                ),
              ),
            ),
            const SizedBox(height: 12),

            // 預算（選填）+ 幣別
            Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Expanded(
                  flex: 3,
                  child: TextFormField(
                    controller: _budget,
                    keyboardType: const TextInputType.numberWithOptions(
                        decimal: true, signed: true),
                    decoration: InputDecoration(
                      labelText: l10n.tripBudget,
                      prefixIcon: const Icon(Icons.savings_outlined),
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
                ),
                const SizedBox(width: 12),
                Expanded(
                  flex: 2,
                  child: DropdownButtonFormField<String>(
                    initialValue: _currency,
                    isExpanded: true,
                    decoration: InputDecoration(labelText: l10n.tripCurrency),
                    items: [
                      for (final c in currencies)
                        DropdownMenuItem(value: c, child: Text(c)),
                    ],
                    onChanged: (v) {
                      if (v != null) setState(() => _currency = v);
                    },
                  ),
                ),
              ],
            ),
            const SizedBox(height: 16),

            // 狀態
            Text(l10n.tripStatus, style: Theme.of(context).textTheme.labelLarge),
            const SizedBox(height: 8),
            SegmentedButton<TripStatus>(
              segments: [
                for (final s in TripStatus.values)
                  ButtonSegment(value: s, label: Text(l10n.tripStatusLabel(s))),
              ],
              selected: {_status},
              onSelectionChanged: (v) => setState(() => _status = v.single),
            ),
            const SizedBox(height: 16),

            // 備註
            TextFormField(
              controller: _note,
              minLines: 2,
              maxLines: 5,
              decoration: InputDecoration(
                labelText: l10n.tripNote,
                prefixIcon: const Icon(Icons.notes_outlined),
                alignLabelWithHint: true,
              ),
            ),

            // 編輯模式：底部紅色「刪除旅程」
            if (_isEdit) ...[
              const SizedBox(height: 24),
              Center(
                child: TextButton.icon(
                  key: const ValueKey('trip-form-delete'),
                  onPressed: _saving || _deleting ? null : _delete,
                  style: TextButton.styleFrom(foregroundColor: Colors.red),
                  icon: _deleting
                      ? const SizedBox(
                          width: 16,
                          height: 16,
                          child: AppSpinner(strokeWidth: 2))
                      : const Icon(Icons.delete_outline),
                  label: Text(l10n.tripDelete),
                ),
              ),
            ],
          ],
        ),
      ),
    );
  }

  Future<void> _delete() async {
    final trip = widget.original;
    if (trip == null || _deleting) return;
    final l10n = AppLocalizations.of(context);
    final messenger = ScaffoldMessenger.of(context);
    if (!await confirmTripDelete(context, trip, l10n) || !mounted) return;

    setState(() => _deleting = true);
    final result = await runTripDelete(ref, trip.id);
    if (!mounted) return;
    if (result.$1 == TripDeleteOutcome.failed) {
      setState(() => _deleting = false); // 失敗留在本頁，可再試
    }
    finishTripDeleteAndLeave(context, messenger, l10n, result);
  }
}
