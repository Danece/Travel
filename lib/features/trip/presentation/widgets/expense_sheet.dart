import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:intl/intl.dart';

import '../../../../core/l10n/app_localizations.dart';
import '../../../../core/widgets/action_menu.dart';
import '../../../../core/widgets/delete_confirm_dialog.dart';
import '../../domain/entities/expense_category.dart';
import '../../domain/entities/trip_entity.dart';
import '../../domain/entities/trip_expense_entity.dart';
import '../../domain/entities/trip_stop_entity.dart';
import '../../domain/services/expense_summary.dart';
import '../../domain/services/trip_money.dart';
import '../providers/trip_provider.dart';
import '../trip_l10n.dart';
import '../utils/trip_format.dart';
import '../../../../core/widgets/loading/app_loading.dart';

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
  const ExpenseSheetResult(this.outcome, {this.amount});

  final ExpenseSheetOutcome outcome;

  /// 新增時的金額（顯示「已記錄 ¥1,200」用）
  final double? amount;
}

/// 開啟記帳表單；[expense] 有值時為編輯模式（可刪除）。
/// 旅程固定為 [trip]（由旅程卡片或旅程詳情進入，不在表單內切換）。
/// 回傳結果供呼叫端顯示 SnackBar；使用者關閉時回傳 null。
Future<ExpenseSheetResult?> showExpenseSheet(
  BuildContext context, {
  required TripEntity trip,
  required List<TripStopEntity> stops,
  TripExpenseEntity? expense,
  DateTime Function() clock = DateTime.now,
}) {
  return showModalBottomSheet<ExpenseSheetResult>(
    context: context,
    isScrollControlled: true, // 鍵盤彈出時表單跟著上移
    useSafeArea: true,
    showDragHandle: true,
    builder: (_) => ExpenseSheet(
        trip: trip, stops: stops, expense: expense, clock: clock),
  );
}

/// 依表單結果顯示 SnackBar（留在原頁）；金額以 [currency]（旅程幣別）顯示
void showExpenseResultSnackBar(
  ScaffoldMessengerState messenger,
  AppLocalizations l10n,
  ExpenseSheetResult? result,
  String currency,
) {
  if (result == null) return;
  final text = switch (result.outcome) {
    ExpenseSheetOutcome.added => l10n.expenseSaved(
        formatTripMoney(result.amount ?? 0, currency)),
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
    this.clock = DateTime.now,
  });

  final TripEntity trip;
  final List<TripStopEntity> stops;
  final TripExpenseEntity? expense;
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

  /// 要寫入的旅程與其地點（固定為開啟時的旅程）
  TripEntity get _trip => widget.trip;
  List<TripStopEntity> get _stops => widget.stops;

  bool get _isEdit => widget.expense != null;
  String get _currency => _trip.currency;
  static final _timeFormat = DateFormat('yyyy/MM/dd HH:mm');

  @override
  void initState() {
    super.initState();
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
            amount: amount));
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

  /// 標題列「⋮」→ 刪除：共用對話框確認後刪除（刪除行為與原本相同）
  Future<void> _delete() async {
    final l10n = AppLocalizations.of(context);
    final ok = await confirmDelete(context, target: DeleteTarget.expense);
    if (!ok || !mounted) return;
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
                  // 編輯時：標題列共用「⋮」，只有刪除
                  if (_isEdit)
                    ActionMenuButton(
                      key: const ValueKey('expense-sheet-menu'),
                      enabled: !_busy,
                      onDelete: _delete,
                      deleteLabel: l10n.expenseDelete,
                    ),
                ],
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
              // 以旅程 id 作為選單的 key（地點清單屬於這個旅程）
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
                        child: AppSpinner(strokeWidth: 2))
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
