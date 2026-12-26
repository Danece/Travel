import 'package:flutter/material.dart';

import '../../../../core/l10n/app_localizations.dart';
import '../../../../core/services/place_search_service.dart';
import '../../../../core/widgets/loading/app_loading.dart';

// ══════════════════════════════════════════════════════════════════════════════
// 地圖選點頁的地點搜尋欄
// ══════════════════════════════════════════════════════════════════════════════
//
// 輸入地點名稱 → 按鍵盤的「搜尋」→ 下方列出結果 → 點選一筆，交給呼叫端移動地圖。
// 只在按下搜尋時查詢一次（不逐字查詢），節省 Google Places 的計費次數。
// 超過每日 / 每月次數上限時顯示對應提示，不送出請求。
// 搜尋函式由外部注入，測試時可替換。

typedef PlaceSearchFn = Future<List<PlaceSearchResult>> Function(String query);

class PlaceSearchBar extends StatefulWidget {
  const PlaceSearchBar({
    super.key,
    required this.search,
    required this.onSelected,
  });

  final PlaceSearchFn search;
  final ValueChanged<PlaceSearchResult> onSelected;

  @override
  State<PlaceSearchBar> createState() => _PlaceSearchBarState();
}

enum _SearchState { idle, loading, results, empty, failed }

class _PlaceSearchBarState extends State<PlaceSearchBar> {
  final _controller = TextEditingController();
  final _focus = FocusNode();

  _SearchState _state = _SearchState.idle;
  List<PlaceSearchResult> _results = const [];

  /// 超過次數上限時的原因（failed 狀態下顯示上限提示而非網路錯誤）
  PlaceSearchQuotaExceeded? _quotaError;

  /// 每次搜尋遞增；較早的搜尋晚回來時忽略
  int _token = 0;

  @override
  void dispose() {
    _controller.dispose();
    _focus.dispose();
    super.dispose();
  }

  Future<void> _submit(String text) async {
    final query = text.trim();
    if (query.isEmpty) return;
    final token = ++_token;
    setState(() => _state = _SearchState.loading);
    try {
      final results = await widget.search(query);
      if (!mounted || token != _token) return;
      setState(() {
        _results = results;
        _state = results.isEmpty ? _SearchState.empty : _SearchState.results;
      });
    } catch (e) {
      if (!mounted || token != _token) return;
      setState(() {
        _quotaError = e is PlaceSearchQuotaExceeded ? e : null;
        _state = _SearchState.failed;
      });
    }
  }

  void _select(PlaceSearchResult place) {
    _focus.unfocus();
    _controller.text = place.name;
    ++_token;
    setState(() {
      _state = _SearchState.idle; // 收起結果清單，露出地圖
      _results = const [];
    });
    widget.onSelected(place);
  }

  void _clear() {
    _controller.clear();
    ++_token;
    setState(() {
      _state = _SearchState.idle;
      _results = const [];
    });
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final scheme = Theme.of(context).colorScheme;

    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        // ── 輸入框 ──────────────────────────────────────────────────────────
        Material(
          elevation: 4,
          shadowColor: Colors.black26,
          color: scheme.surface,
          borderRadius: BorderRadius.circular(14),
          child: ValueListenableBuilder<TextEditingValue>(
            valueListenable: _controller,
            builder: (_, value, __) => TextField(
              key: const ValueKey('place-search-field'),
              controller: _controller,
              focusNode: _focus,
              textInputAction: TextInputAction.search,
              onSubmitted: _submit,
              decoration: InputDecoration(
                hintText: l10n.placeSearchHint,
                border: InputBorder.none,
                contentPadding: const EdgeInsets.symmetric(vertical: 14),
                prefixIcon: const Icon(Icons.search),
                suffixIcon: _state == _SearchState.loading
                    ? const Padding(
                        padding: EdgeInsets.all(14),
                        child: SizedBox(
                          width: 18,
                          height: 18,
                          child: AppSpinner(strokeWidth: 2),
                        ),
                      )
                    : value.text.isEmpty
                        ? null
                        : IconButton(
                            tooltip: l10n.placeSearchClear,
                            icon: const Icon(Icons.close),
                            onPressed: _clear,
                          ),
              ),
            ),
          ),
        ),

        // ── 結果 / 訊息 ─────────────────────────────────────────────────────
        if (_state == _SearchState.results ||
            _state == _SearchState.empty ||
            _state == _SearchState.failed) ...[
          const SizedBox(height: 8),
          Material(
            elevation: 4,
            shadowColor: Colors.black26,
            color: scheme.surface,
            borderRadius: BorderRadius.circular(14),
            clipBehavior: Clip.antiAlias,
            child: _state == _SearchState.results
                ? ConstrainedBox(
                    // 最多約 4.5 筆高，其餘捲動；不擋住整張地圖
                    constraints: const BoxConstraints(maxHeight: 300),
                    child: ListView.separated(
                      shrinkWrap: true,
                      padding: EdgeInsets.zero,
                      itemCount: _results.length,
                      separatorBuilder: (_, __) =>
                          const Divider(height: 1, indent: 56),
                      itemBuilder: (_, i) {
                        final p = _results[i];
                        return ListTile(
                          leading: Icon(Icons.place_outlined,
                              color: scheme.primary),
                          title: Text(p.name,
                              maxLines: 1, overflow: TextOverflow.ellipsis),
                          subtitle: Text(p.address,
                              maxLines: 2, overflow: TextOverflow.ellipsis),
                          onTap: () => _select(p),
                        );
                      },
                    ),
                  )
                : Padding(
                    padding: const EdgeInsets.all(16),
                    child: Row(
                      children: [
                        Icon(
                          _state != _SearchState.failed
                              ? Icons.search_off_rounded
                              : _quotaError != null
                                  ? Icons.hourglass_empty_rounded
                                  : Icons.wifi_off_rounded,
                          color: scheme.onSurfaceVariant,
                        ),
                        const SizedBox(width: 12),
                        Expanded(
                          child: Text(
                            _state != _SearchState.failed
                                ? l10n.placeSearchNoResult
                                : _quotaError != null
                                    ? l10n.placeSearchQuota(_quotaError!)
                                    : l10n.placeSearchFailed,
                            style: TextStyle(color: scheme.onSurfaceVariant),
                          ),
                        ),
                      ],
                    ),
                  ),
          ),
        ],
      ],
    );
  }
}
