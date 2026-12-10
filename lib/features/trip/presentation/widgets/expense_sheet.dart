import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:intl/intl.dart';

import '../../../../core/l10n/app_localizations.dart';
import '../../domain/entities/expense_category.dart';
import '../../domain/entities/trip_entity.dart';
import '../../domain/entities/trip_expense_entity.dart';
import '../../domain/entities/trip_stop_entity.dart';
import '../../domain/services/expense_summary.dart';
import '../../domain/services/trip_money.dart';
import '../providers/trip_provider.dart';
import '../trip_l10n.dart';
import '../utils/trip_format.dart';
import 'trip_picker_sheet.dart';

// ══════════════════════════════════════════════════════════════════════════════
// 記帳表單（底部彈窗）
// ══════════════════════════════════════════════════════════════════════════════
//
// 單手快速輸入：金額（數字鍵盤、自動聚焦）→ 分類（一鍵 Chip）→ 儲存。
// 備註、關聯地點、時間為選填 / 有預設值：
//   - 關聯地點預設為「今天最近一個已到達的地點」，沒有則不關聯
//   - 時間預設為現在，可修改
// 寫入透過 TripNotifier（成功後設定備份旗標）；
// 花費已不存在（StateError）時關閉並回報 missing，由呼叫端顯示提示，不閃退。

/// 分類圖示
IconData expenseCategoryIcon(ExpenseCategory c) => switch (c) {
      ExpenseCategory.food => Icons.restaurant,
      ExpenseCategory.transport => Icons.directions_transit,
      ExpenseCategory.ticket => Icons.confirmation_number_outlined,
      ExpenseCategory.shopping => Icons.shopping_bag_outlined,
      ExpenseCategory.other => Icons.more_horiz,
    };

enum ExpenseSheetOutcome { added, updated, deleted, missing }

class ExpenseSheetResult {
  const ExpenseSheetResult(this.outcome, {this.amount, this.trip});

  final ExpenseSheetOutcome outcome;

  /// 新增時的金額（顯示「已記錄 ¥1,200」用）
  final double? amount;

  /// 實際寫入的旅程（表單內切換過行程時與開啟時不同）
  final TripEntity? trip;
}

/// 開啟記帳表單；[expense] 有值時為編輯模式（可刪除）。
/// [tripChoices] 不為空時（首頁「記一筆」）表單頂端顯示目前行程標籤；
/// 有 2 個以上可選時可點標籤切換行程（已輸入的金額、分類、備註、時間保留）。
/// 回傳結果供呼叫端顯示 SnackBar；使用者關閉時回傳 null。
Future<ExpenseSheetResult?> showExpenseSheet(
  BuildContext context, {
  required TripEntity trip,
  required List<TripStopEntity> stops,
  TripExpenseEntity? expense,
  List<TripEntity> tripChoices = const [],
  DateTime Function() clock = DateTime.now,
}) {
  return showModalBottomSheet<ExpenseSheetResult>(
    context: context,
    isScrollControlled: true, // 鍵盤彈出時表單跟著上移
    useSafeArea: true,
    showDragHandle: true,
    builder: (_) => ExpenseSheet(
        trip: trip,
        stops: stops,
        expense: expense,
        tripChoices: tripChoices,
        clock: clock),
  );
}

/// 依表單結果顯示 SnackBar（留在原頁）；
/// 表單內切換過行程時，金額以實際寫入的旅程幣別顯示
void showExpenseResultSnackBar(
  ScaffoldMessengerState messenger,
  AppLocalizations l10n,
  ExpenseSheetResult? result,
  String currency,
) {
  if (result == null) return;
  final text = switch (result.outcome) {
    ExpenseSheetOutcome.added => l10n.expenseSaved(
        formatTripMoney(result.amount ?? 0, result.trip?.currency ?? currency)),
    ExpenseSheetOutcome.updated => l10n.expenseUpdated,
    ExpenseSheetOutcome.deleted => l10n.expenseDeleted,
    ExpenseSheetOutcome.missing => l10n.expenseNotFound,
  };
  messenger
    ..hideCurrentSnackBar()
    ..showSnackBar(SnackBar(content: Text(text)));
}

class ExpenseSheet extends ConsumerStatefulWidget {
  const ExpenseSheet({
    super.key,
    required this.trip,
    required this.stops,
    this.expense,
    this.tripChoices = const [],
    this.clock = DateTime.now,
  });

  final TripEntity trip;
  final List<TripStopEntity> stops;
  final TripExpenseEntity? expense;

  /// 可切換的行程（首頁「記一筆」的進行中行程）；空清單表示不顯示行程標籤
  final List<TripEntity> tripChoices;
  final DateTime Function() clock;

  @override
  ConsumerState<ExpenseSheet> createState() => _ExpenseSheetState();
}

class _ExpenseSheetState extends ConsumerState<ExpenseSheet> {
  final _formKey = GlobalKey<FormState>();
  late final TextEditingController _amount;
  late final TextEditingController _note;
  late ExpenseCategory _category;
  String? _stopId;
  late DateTime _spentAt;
  bool _busy = false;
  String? _error;

  /// 目前要寫入的旅程與其地點（表單內可切換）
  late TripEntity _trip;
  late List<TripStopEntity> _stops;

  bool get _isEdit => widget.expense != null;
  String get _currency => _trip.currency;
  bool get _showTripLabel => !_isEdit && widget.tripChoices.isNotEmpty;
  bool get _canSwitchTrip => _showTripLabel && widget.tripChoices.length > 1;
  static final _timeFormat = DateFormat('yyyy/MM/dd HH:mm');

  @override
  void initState() {
    super.initState();
    _trip = widget.trip;
    _stops = widget.stops;
    final e = widget.expense;
    final now = widget.clock();
    _amount = TextEditingController(
        text: e == null ? '' : _plainAmount(e.amount, _currency));
    _note = TextEditingController(text: e?.note ?? '');
    _category =
        e == null ? ExpenseCategory.food : ExpenseCategory.fromDb(e.category);
    _spentAt = e?.spentAt ?? now;
    // 編輯：沿用原本的關聯（地點已不在清單中則不關聯）；新增：今天最近一個已到達的地點
    _stopId = e != null
        ? (widget.stops.any((s) => s.id == e.stopId) ? e.stopId : null)
        : defaultExpenseStop(widget.stops, now)?.id;
  }

  /// 編輯時填入的金額文字：依幣別位數、不加千分位、省略多餘的 0
  static String _plainAmount(double amount, String currency) {
    final d = currencyDecimals(currency);
    final fixed = roundMoney(amount, currency).toStringAsFixed(d);
    return d == 0 ? fixed : fixed.replaceFirst(RegExp(r'\.?0+$'), '');
  }

  @override
  void dispose() {
    _amount.dispose();
    _note.dispose();
    super.dispose();
  }

  /// 切換行程：只換旅程與其地點清單（關聯地點改為新旅程的預設值）；
  /// 已輸入的金額、分類、備註、時間都保留
  Future<void> _switchTrip() async {
    final picked = await showTripPickerSheet(context,
        trips: widget.tripChoices,
        highlightedId: _trip.id,
        clock: widget.clock);
    if (picked == null || picked.id == _trip.id || !mounted) return;
    // 地點讀取失敗時以空清單繼續記帳（與首頁捷徑相同）
    final stops = await ref
        .read(tripStopsProvider(picked.id).future)
        .catchError((_) => const <TripStopEntity>[]);
    if (!mounted) return;
    setState(() {
      _trip = picked;
      _stops = stops;
      _stopId = defaultExpenseStop(stops, widget.clock())?.id;
      _error = null;
    });
  }

  Future<void> _pickTime() async {
    final date = await showDatePicker(
      context: context,
      initialDate: _spentAt,
      firstDate: DateTime(2000),
      lastDate: DateTime(2100),
    );
    if (date == null || !mounted) return;
    final time = await showTimePicker(
        context: context, initialTime: TimeOfDay.fromDateTime(_spentAt));
    if (!mounted) return;
    final t = time ?? TimeOfDay.fromDateTime(_spentAt);
    setState(() =>
        _spentAt = DateTime(date.year, date.month, date.day, t.hour, t.minute));
  }

  Future<void> _save() async {
    if (_busy || !_formKey.currentState!.validate()) return;
    final (amount, _) = parseExpenseAmount(_amount.text, _currency);
    final note = _note.text.trim().isEmpty ? null : _note.text.trim();
    final notifier = ref.read(tripNotifierProvider.notifier);
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      if (_isEdit) {
        await notifier.updateExpense(widget.expense!.copyWith(
          amount: amount!,
          category: _category.name,
          note: note,
          stopId: _stopId,
          spentAt: _spentAt,
        ));
        _close(const ExpenseSheetResult(ExpenseSheetOutcome.updated));
      } else {
        // 寫入目前選取的旅程（trip_expenses 欄位與原本相同）
        await notifier.addExpense(
          tripId: _trip.id,
          amount: amount!,
          spentAt: _spentAt,
          stopId: _stopId,
          category: _category.name,
          note: note,
        );
        _close(ExpenseSheetResult(ExpenseSheetOutcome.added,
            amount: amount, trip: _trip));
      }
    } on StateError {
      // 編輯途中這筆花費已被刪除
      _close(const ExpenseSheetResult(ExpenseSheetOutcome.missing));
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _busy = false;
        _error = '${AppLocalizations.of(context).expenseSaveFailed}：$e';
      });
    }
  }

  Future<void> _delete() async {
    final l10n = AppLocalizations.of(context);
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        content: Text(l10n.expenseDeleteConfirm),
        actions: [
          TextButton(
              onPressed: () => Navigator.pop(ctx, false),
              child: Text(l10n.cancel)),
          TextButton(
            onPressed: () => Navigator.pop(ctx, true),
            style: TextButton.styleFrom(foregroundColor: Colors.red),
            child: Text(l10n.expenseDelete),
          ),
        ],
      ),
    );
    if (ok != true || !mounted) return;
    setState(() => _busy = true);
    try {
      await ref
          .read(tripNotifierProvider.notifier)
          .deleteExpense(tripId: widget.trip.id, expenseId: widget.expense!.id);
      _close(const ExpenseSheetResult(ExpenseSheetOutcome.deleted));
    } on StateError {
      _close(const ExpenseSheetResult(ExpenseSheetOutcome.missing));
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _busy = false;
        _error = '${l10n.expenseSaveFailed}：$e';
      });
    }
  }

  void _close(ExpenseSheetResult result) {
    if (mounted) Navigator.of(context).pop(result);
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final theme = Theme.of(context);
    final decimals = currencyDecimals(_currency);

    return Padding(
      // 鍵盤彈出時把表單往上推
      padding:
          EdgeInsets.only(bottom: MediaQuery.of(context).viewInsets.bottom),
      child: SingleChildScrollView(
        padding: const EdgeInsets.fromLTRB(20, 0, 20, 20),
        child: Form(
          key: _formKey,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Row(
                children: [
                  Expanded(
                    child: Text(_isEdit ? l10n.expenseEdit : l10n.expenseAdd,
                        style: theme.textTheme.titleLarge),
                  ),
                  if (_isEdit)
                    IconButton(
                      key: const ValueKey('expense-delete'),
                      tooltip: l10n.expenseDelete,
                      onPressed: _busy ? null : _delete,
                      icon: const Icon(Icons.delete_outline, color: Colors.red),
                    ),
                ],
              ),
              // ── 目前行程標籤（首頁「記一筆」；可切換時點擊開啟行程選擇面板）──
              if (_showTripLabel)
                Align(
                  alignment: Alignment.centerLeft,
                  child: Padding(
                    padding: const EdgeInsets.only(top: 4),
                    child: ActionChip(
                      key: const ValueKey('expense-trip-chip'),
                      avatar: const Icon(Icons.luggage_outlined, size: 18),
                      label: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Flexible(
                            child: Text(_trip.name,
                                maxLines: 1, overflow: TextOverflow.ellipsis),
                          ),
                          if (_canSwitchTrip) ...[
                            const SizedBox(width: 4),
                            const Icon(Icons.swap_horiz, size: 18),
                          ],
                        ],
                      ),
                      tooltip: _canSwitchTrip ? l10n.expenseSwitchTrip : null,
                      onPressed: _canSwitchTrip && !_busy ? _switchTrip : null,
                    ),
                  ),
                ),
              const SizedBox(height: 12),

              // ── 金額（數字鍵盤、自動聚焦）────────────────────────────────
              TextFormField(
                key: const ValueKey('expense-amount'),
                controller: _amount,
                autofocus: true,
                style: theme.textTheme.headlineSmall,
                keyboardType:
                    TextInputType.numberWithOptions(decimal: decimals > 0),
                inputFormatters: [
                  FilteringTextInputFormatter.allow(RegExp(r'[0-9.,]')),
                ],
                textInputAction: TextInputAction.done,
                decoration: InputDecoration(
                  labelText: l10n.expenseAmount,
                  suffixText: _currency,
                  border: const OutlineInputBorder(),
                ),
                validator: (v) {
                  final (_, error) = parseExpenseAmount(v ?? '', _currency);
                  return error == null
                      ? null
                      : l10n.expenseAmountError(error, decimals);
                },
                onFieldSubmitted: (_) => _save(),
              ),
              const SizedBox(height: 14),

              // ── 分類（一鍵選取）──────────────────────────────────────────
              Wrap(
                spacing: 8,
                runSpacing: 6,
                children: [
                  for (final c in ExpenseCategory.values)
                    ChoiceChip(
                      key: ValueKey('expense-cat-${c.name}'),
                      avatar: Icon(expenseCategoryIcon(c), size: 18),
                      label: Text(l10n.expenseCategoryName(c)),
                      selected: _category == c,
                      showCheckmark: false,
                      onSelected: (_) => setState(() => _category = c),
                    ),
                ],
              ),
              const SizedBox(height: 14),

              // ── 備註 ────────────────────────────────────────────────────
              TextField(
                key: const ValueKey('expense-note'),
                controller: _note,
                decoration: InputDecoration(
                  labelText: l10n.expenseNote,
                  border: const OutlineInputBorder(),
                  isDense: true,
                ),
              ),
              const SizedBox(height: 14),

              // ── 關聯地點 ────────────────────────────────────────────────
              // 切換行程後地點清單不同：以旅程 id 重建選單，套用新的預設值
              KeyedSubtree(
                key: ValueKey('expense-stop-of-${_trip.id}'),
                child: DropdownButtonFormField<String?>(
                  key: const ValueKey('expense-stop'),
                  initialValue: _stopId,
                  isExpanded: true,
                  decoration: InputDecoration(
                    labelText: l10n.expenseStop,
                    border: const OutlineInputBorder(),
                    isDense: true,
                  ),
                  items: [
                    DropdownMenuItem<String?>(
                        value: null, child: Text(l10n.expenseStopNone)),
                    for (final s in _stops)
                      DropdownMenuItem<String?>(
                        value: s.id,
                        child: Text(
                            '${l10n.tripDayTab(s.dayIndex + 1)}・${s.name}',
                            overflow: TextOverflow.ellipsis),
                      ),
                  ],
                  onChanged: (v) => setState(() => _stopId = v),
                ),
              ),
              const SizedBox(height: 8),

              // ── 時間 ────────────────────────────────────────────────────
              ListTile(
                key: const ValueKey('expense-time'),
                contentPadding: EdgeInsets.zero,
                leading: const Icon(Icons.schedule),
                title: Text(l10n.expenseTime),
                trailing: Text(_timeFormat.format(_spentAt)),
                onTap: _busy ? null : _pickTime,
              ),

              if (_error != null)
                Padding(
                  padding: const EdgeInsets.only(bottom: 8),
                  child: Text(_error!,
                      style: TextStyle(color: theme.colorScheme.error)),
                ),

              FilledButton.icon(
                key: const ValueKey('expense-save'),
                onPressed: _busy ? null : _save,
                icon: _busy
                    ? const SizedBox(
                        width: 18,
                        height: 18,
                        child: CircularProgressIndicator(strokeWidth: 2))
                    : const Icon(Icons.check),
                label: Text(l10n.expenseSave),
                style: FilledButton.styleFrom(
                    minimumSize: const Size.fromHeight(48)),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
