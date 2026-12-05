import '../../../core/theme/app_look.dart';
import 'dart:async';

import 'package:flutter/material.dart';
import 'package:material_symbols_icons/symbols.dart';

import '../../../core/database/database_service.dart';
import '../../../core/entries_changes.dart';
import '../../../core/search_text.dart';
import '../../../core/widgets/empty_state.dart';
import '../../../core/widgets/skeleton.dart';
import '../../insights/models/insights_calc.dart';
import '../models/entry_format.dart';
import '../models/entry_selection.dart';
import '../models/mood.dart';
import '../widgets/entry_tile.dart';

/// FR-15: entries by date, with keyword search and date-range and mood filters.
class HistoryScreen extends StatefulWidget {
  const HistoryScreen({super.key, required this.onSignedOut});

  final VoidCallback onSignedOut;

  @override
  State<HistoryScreen> createState() => _HistoryScreenState();
}

class _HistoryScreenState extends State<HistoryScreen> {
  final _search = TextEditingController();
  Timer? _debounce;
  List<Map<String, dynamic>> _rows = [];
  bool _loaded = false;
  int? _mood;
  DateTimeRange? _range;
  int _loadId = 0;
  final _selection = EntrySelection();

  bool get _filtering =>
      _search.text.trim().isNotEmpty || _mood != null || _range != null;

  @override
  void initState() {
    super.initState();
    entriesChanged.addListener(_load);
    _load();
  }

  Future<void> _load() async {
    final id = ++_loadId;
    try {
      final rows = await DatabaseService.searchEntries(
        query: _search.text,
        mood: _mood,
        from: _range?.start,
        to: _range?.end,
      );
      if (!mounted || id != _loadId) return;
      setState(() {
        _rows = rows;
        _loaded = true;
        _selection.keepOnly(rows.map((r) => r['id'] as int));
      });
    } catch (_) {
      if (mounted && id == _loadId) setState(() => _loaded = true);
    }
  }

  void _onSearchChanged(String _) {
    setState(() {});
    _debounce?.cancel();
    _debounce = Timer(const Duration(milliseconds: 300), _load);
  }

  Future<void> _pickRange() async {
    final now = DateTime.now();
    final picked = await showDateRangePicker(
      context: context,
      firstDate: DateTime(2020),
      lastDate: DateTime(now.year, now.month, now.day),
      initialDateRange: _range,
    );
    if (picked == null) return;
    setState(() => _range = picked);
    _load();
  }

  /// Date and mood live in one sheet so the page keeps just a search box.
  Future<void> _openFilters() async {
    await showModalBottomSheet<void>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setSheet) => SafeArea(
          child: Padding(
            padding: const EdgeInsets.fromLTRB(20, 0, 20, 20),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text('Filter entries', style: Theme.of(ctx).textTheme.titleLarge),
                const SizedBox(height: 16),
                Text('Date', style: Theme.of(ctx).textTheme.titleSmall),
                const SizedBox(height: 8),
                ActionChip(
                  avatar: const Icon(Symbols.date_range_rounded, size: 18),
                  label: Text(_range == null
                      ? 'Any date'
                      : '${formatShortDate(_range!.start)} - ${formatShortDate(_range!.end)}'),
                  onPressed: () async {
                    await _pickRange();
                    setSheet(() {});
                  },
                ),
                const SizedBox(height: 16),
                Text('Mood', style: Theme.of(ctx).textTheme.titleSmall),
                const SizedBox(height: 8),
                Wrap(
                  spacing: 8,
                  runSpacing: 4,
                  children: [
                    for (final m in Mood.all)
                      FilterChip(
                        label: Text('${m.emoji} ${m.label}'),
                        selected: _mood == m.value,
                        onSelected: (on) {
                          setState(() => _mood = on ? m.value : null);
                          setSheet(() {});
                          _load();
                        },
                      ),
                  ],
                ),
                const SizedBox(height: 16),
                Row(
                  children: [
                    TextButton(
                      onPressed: _filtering
                          ? () {
                              _clear();
                              setSheet(() {});
                            }
                          : null,
                      child: const Text('Clear all'),
                    ),
                    const Spacer(),
                    FilledButton(
                      onPressed: () => Navigator.of(ctx).pop(),
                      child: const Text('Done'),
                    ),
                  ],
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  void _clear() {
    _search.clear();
    setState(() {
      _mood = null;
      _range = null;
    });
    _load();
  }

  /// Removes an entry from the list at once and offers Undo. It is deleted from
  /// the encrypted database only after the snackbar closes without Undo.
  void _removeWithUndo(Map<String, dynamic> row) {
    final id = row['id'] as int;
    setState(() => _rows = _rows.where((r) => r['id'] != id).toList());

    final messenger = ScaffoldMessenger.of(context);
    messenger.clearSnackBars();
    messenger
        .showSnackBar(
          SnackBar(
            content: const Text('Entry deleted'),
            duration: const Duration(seconds: 5),
            action: SnackBarAction(label: 'Undo', onPressed: () {}),
          ),
        )
        .closed
        .then((reason) async {
      if (reason == SnackBarClosedReason.action) {
        if (mounted) _load();
        return;
      }
      try {
        await DatabaseService.deleteJournalEntry(id);
      } catch (_) {}
      entriesChanged.value++;
    });
  }

  List<int> get _visibleIds => _rows.map((r) => r['id'] as int).toList();

  /// Batch delete: the ticked entries leave the list at once and Undo brings them
  /// all back. They are deleted from the encrypted database only after the
  /// snackbar closes without Undo (same rule as a single swipe).
  void _deleteSelected() {
    final ids = _selection.ids.toList();
    if (ids.isEmpty) return;
    setState(() {
      _rows = _rows.where((r) => !ids.contains(r['id'])).toList();
      _selection.clear();
    });

    final messenger = ScaffoldMessenger.of(context);
    messenger.clearSnackBars();
    messenger
        .showSnackBar(
          SnackBar(
            content: Text(ids.length == 1 ? '1 entry deleted' : '${ids.length} entries deleted'),
            duration: const Duration(seconds: 6),
            action: SnackBarAction(label: 'Undo', onPressed: () {}),
          ),
        )
        .closed
        .then((reason) async {
      if (reason == SnackBarClosedReason.action) {
        if (mounted) _load();
        return;
      }
      try {
        await DatabaseService.deleteJournalEntries(ids);
      } catch (_) {}
      entriesChanged.value++;
    });
  }

  @override
  void dispose() {
    entriesChanged.removeListener(_load);
    _debounce?.cancel();
    _search.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final text = Theme.of(context).textTheme;
    final now = DateTime.now();

    OutlineInputBorder pillBorder(Color c, double w) => OutlineInputBorder(
          borderRadius: BorderRadius.circular(999),
          borderSide: BorderSide(color: c, width: w),
        );

    // Entries newest first, with a heading when the day changes.
    final items = <Object>[];
    DateTime? lastDay;
    for (final row in _rows) {
      final t = DateTime.tryParse('${row['created_at']}');
      final day = t == null ? null : dateOnly(t);
      if (day != null && day != lastDay) {
        // A month heading when the month changes (and at the very top).
        if (lastDay == null || lastDay.month != day.month || lastDay.year != day.year) {
          items.add(_MonthHeading(day));
        }
        items.add(day);
        lastDay = day;
      }
      items.add(row);
    }

    final selecting = _selection.isActive;
    final words = splitSearchWords(_search.text);

    return PopScope(
      canPop: !selecting,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop) setState(_selection.clear);
      },
      child: Scaffold(
      appBar: selecting
          ? AppBar(
              leading: IconButton(
                tooltip: 'Cancel selection',
                icon: const Icon(Symbols.close_rounded),
                onPressed: () => setState(_selection.clear),
              ),
              title: Text('${_selection.count} selected'),
              actions: [
                IconButton(
                  tooltip: _selection.allSelected(_visibleIds)
                      ? 'Deselect all'
                      : 'Select all',
                  icon: Icon(_selection.allSelected(_visibleIds)
                      ? Symbols.deselect_rounded
                      : Symbols.select_all_rounded),
                  onPressed: () => setState(() {
                    if (_selection.allSelected(_visibleIds)) {
                      _selection.clear();
                    } else {
                      _selection.selectAll(_visibleIds);
                    }
                  }),
                ),
                IconButton(
                  tooltip: 'Delete selected',
                  icon: const Icon(Symbols.delete_rounded),
                  onPressed: _deleteSelected,
                ),
              ],
            )
          : AppBar(title: const Text('History')),
      body: Column(
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 4, 8, 0),
            child: Row(children: [
              Expanded(child: TextField(
              controller: _search,
              onChanged: _onSearchChanged,
              textInputAction: TextInputAction.search,
              decoration: InputDecoration(
                hintText: 'Search words, feelings or patterns',
                contentPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
                border: pillBorder(scheme.outline, 1),
                enabledBorder: pillBorder(scheme.outline, 1),
                focusedBorder: pillBorder(scheme.primary, 2),
                prefixIcon: const Icon(Symbols.search_rounded),
                suffixIcon: _search.text.isEmpty
                    ? null
                    : IconButton(
                        tooltip: 'Clear search',
                        icon: const Icon(Symbols.close_rounded),
                        onPressed: () {
                          _search.clear();
                          setState(() {});
                          _load();
                        },
                      ),
              ),
            )),
              IconButton(
                tooltip: 'Filter by date or mood',
                icon: Badge(
                  isLabelVisible: _mood != null || _range != null,
                  smallSize: 8,
                  child: const Icon(Symbols.tune_rounded),
                ),
                onPressed: _openFilters,
              ),
            ]),
          ),
          if (_mood != null || _range != null)
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 8, 16, 0),
              child: Align(
                alignment: Alignment.centerLeft,
                child: Wrap(
                  spacing: 8,
                  runSpacing: 4,
                  children: [
                    if (_range != null)
                      InputChip(
                        avatar: const Icon(Symbols.date_range_rounded, size: 18),
                        label: Text(
                            '${formatShortDate(_range!.start)} - ${formatShortDate(_range!.end)}'),
                        onDeleted: () {
                          setState(() => _range = null);
                          _load();
                        },
                      ),
                    if (_mood != null)
                      InputChip(
                        label: Text('${Mood.byValue(_mood).emoji} ${Mood.byValue(_mood).label}'),
                        onDeleted: () {
                          setState(() => _mood = null);
                          _load();
                        },
                      ),
                  ],
                ),
              ),
            ),
          const SizedBox(height: 4),
          if (_filtering && _loaded && _rows.isNotEmpty)
            Padding(
              padding: const EdgeInsets.fromLTRB(20, 0, 20, 4),
              child: Align(
                alignment: Alignment.centerLeft,
                child: Text(
                  _rows.length == 1 ? '1 entry found' : '${_rows.length} entries found',
                  style: TextStyle(fontSize: 12, color: scheme.onSurfaceVariant),
                ),
              ),
            ),
          Expanded(
            child: !_loaded
                ? const SkeletonList()
                : _rows.isEmpty
                    ? (_filtering
                        ? EmptyState(
                            icon: Symbols.search_rounded,
                            title: 'Nothing matches',
                            message: 'No entries match these filters. '
                                'Try another word or clear the filters.',
                            actionLabel: 'Clear filters',
                            onAction: _clear,
                          )
                        : const EmptyState(
                            icon: Symbols.edit_note_rounded,
                            title: 'No entries yet',
                            message: 'Tap the + button to write your first one. '
                                'It stays on this phone.',
                          ))
                    : ListView.builder(
                        padding: const EdgeInsets.fromLTRB(16, 4, 16, 24),
                        itemCount: items.length,
                        itemBuilder: (_, i) {
                          final item = items[i];
                          if (item is _MonthHeading) {
                            return Padding(
                              padding: EdgeInsets.fromLTRB(4, i == 0 ? 4 : 20, 4, 2),
                              child: Semantics(
                                header: true,
                                child: Text(
                                  '${_monthNames[item.month.month - 1]} ${item.month.year}',
                                  style: text.titleMedium,
                                ),
                              ),
                            );
                          }
                          if (item is DateTime) {
                            return Padding(
                              padding: const EdgeInsets.fromLTRB(4, 12, 4, 6),
                              child: Semantics(
                                header: true,
                                child: Text(
                                  dayHeading(item, now),
                                  style: text.titleSmall
                                      ?.copyWith(color: scheme.onSurfaceVariant),
                                ),
                              ),
                            );
                          }
                          final row = item as Map<String, dynamic>;
                          final rowId = row['id'] as int;
                          final tile = EntryTile(
                            row: row,
                            showDate: false,
                            highlight: words,
                            onSignedOut: widget.onSignedOut,
                            selecting: selecting,
                            selected: _selection.contains(rowId),
                            onToggleSelect: () => setState(() => _selection.toggle(rowId)),
                            onLongPress: () => setState(() => _selection.toggle(rowId)),
                          );
                          if (selecting) {
                            return Padding(
                              padding: const EdgeInsets.only(bottom: 8),
                              child: tile,
                            );
                          }
                          return Padding(
                            padding: const EdgeInsets.only(bottom: 8),
                            child: Dismissible(
                              key: ValueKey('entry-${row['id']}'),
                              direction: DismissDirection.endToStart,
                              background: Container(
                                alignment: Alignment.centerRight,
                                padding: const EdgeInsets.only(right: 24),
                                decoration: BoxDecoration(
                                  color: scheme.error,
                                  borderRadius: BorderRadius.circular(AppLook.of(context).cardRadius),
                                ),
                                child: Row(
                                  mainAxisSize: MainAxisSize.min,
                                  children: [
                                    Text('Delete',
                                        style: TextStyle(
                                          color: scheme.onError,
                                          fontWeight: FontWeight.w700,
                                        )),
                                    const SizedBox(width: 8),
                                    Icon(Symbols.delete_rounded, color: scheme.onError),
                                  ],
                                ),
                              ),
                              onDismissed: (_) => _removeWithUndo(row),
                              child: tile,
                            ),
                          );
                        },
                      ),
          ),
        ],
      ),
      ),
    );
  }
}

class _MonthHeading {
  const _MonthHeading(this.month);
  final DateTime month;
}

const _monthNames = [
  'January', 'February', 'March', 'April', 'May', 'June', 'July', 'August',
  'September', 'October', 'November', 'December',
];
