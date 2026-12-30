import 'dart:async';

import 'package:flutter_riverpod/legacy.dart';

import '../../domain/repositories/transaction_repository.dart';
import 'ledger_state.dart';

class LedgerNotifier extends StateNotifier<LedgerState> {
  factory LedgerNotifier(
    TransactionRepository repository, {
    DateTime Function()? clock,
  }) {
    final effectiveClock = clock ?? DateTime.now;
    return LedgerNotifier._(repository, effectiveClock);
  }

  LedgerNotifier._(this._repository, this._clock)
    : super(LedgerState.initial(_clock())) {
    _subscription = _repository.changes.listen((_) {
      unawaited(refresh(showLoading: false));
    });
    unawaited(refresh());
  }

  final TransactionRepository _repository;
  final DateTime Function() _clock;
  late final StreamSubscription<int> _subscription;
  int _generation = 0;
  int? _rollingDays;

  Future<void> showPreviousMonth() {
    _rollingDays = null;
    final month = state.activeMonth;
    state = state.copyWith(
      activeMonth: DateTime(month.year, month.month - 1),
      customStart: null,
      customEnd: null,
    );
    return refresh();
  }

  Future<void> showNextMonth() {
    if (!state.canGoNext) return Future<void>.value();
    _rollingDays = null;
    final month = state.activeMonth;
    final next = DateTime(month.year, month.month + 1);
    state = state.copyWith(
      activeMonth: next.isAfter(state.latestMonth) ? state.latestMonth : next,
      customStart: null,
      customEnd: null,
    );
    return refresh();
  }

  Future<void> delete(int id) async {
    await _repository.delete(id);
    await refresh(showLoading: false);
  }

  Future<void> setFilter(LedgerTypeFilter filter) async {
    if (state.filter == filter && state.status == LedgerLoadStatus.ready) {
      return;
    }
    state = state.copyWith(filter: filter, error: null);
    await refresh();
  }

  Future<void> setCategory(int? categoryId) async {
    if (state.categoryId == categoryId) return;
    state = state.copyWith(categoryId: categoryId, error: null);
    await refresh();
  }

  Future<void> showToday() {
    _rollingDays = 1;
    return refresh();
  }

  Future<void> showLastSevenDays() {
    _rollingDays = 7;
    return refresh();
  }

  Future<void> setDateRange(DateTime start, DateTime inclusiveEnd) {
    final normalizedStart = DateTime(start.year, start.month, start.day);
    final normalizedEnd = DateTime(
      inclusiveEnd.year,
      inclusiveEnd.month,
      inclusiveEnd.day + 1,
    );
    if (!normalizedStart.isBefore(normalizedEnd)) {
      throw ArgumentError('start must not be after end');
    }
    _rollingDays = null;
    state = state.copyWith(
      customStart: normalizedStart,
      customEnd: normalizedEnd,
      error: null,
    );
    return refresh();
  }

  Future<void> clearDateRange() {
    if (!state.hasCustomDateRange) return Future<void>.value();
    _rollingDays = null;
    state = state.copyWith(customStart: null, customEnd: null, error: null);
    return refresh();
  }

  Future<void> clearAdvancedFilters() async {
    if (!state.hasCustomDateRange && state.categoryId == null) return;
    _rollingDays = null;
    state = state.copyWith(
      categoryId: null,
      customStart: null,
      customEnd: null,
      error: null,
    );
    await refresh();
  }

  Future<void> refresh({bool showLoading = true}) async {
    final now = _clock();
    final latest = DateTime(now.year, now.month);
    final days = _rollingDays;
    if (days != null) {
      state = state.copyWith(
        customStart: DateTime(now.year, now.month, now.day - days + 1),
        customEnd: DateTime(now.year, now.month, now.day + 1),
      );
    }
    if (latest != state.latestMonth) {
      final followToday = state.activeMonth == state.latestMonth;
      state = state.copyWith(
        latestMonth: latest,
        activeMonth: followToday ? latest : state.activeMonth,
      );
    }
    final generation = ++_generation;
    final filter = state.filter;
    final start = state.queryStart;
    final end = state.queryEnd;
    if (showLoading || state.status == LedgerLoadStatus.initial) {
      state = state.copyWith(status: LedgerLoadStatus.loading, error: null);
    }
    try {
      final transactions = await _repository.getLedgerTransactions(
        type: filter.transactionType,
        categoryId: state.categoryId,
        start: start,
        end: end,
      );
      if (!mounted || generation != _generation) return;
      state = state.copyWith(
        status: LedgerLoadStatus.ready,
        transactions: transactions,
        error: null,
      );
    } catch (error) {
      if (!mounted || generation != _generation) return;
      state = state.copyWith(status: LedgerLoadStatus.failure, error: error);
    }
  }

  @override
  void dispose() {
    unawaited(_subscription.cancel());
    super.dispose();
  }
}
