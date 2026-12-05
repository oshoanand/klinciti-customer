import 'dart:async';
import 'dart:io';

import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../auth/providers/auth_provider.dart';
import '../../reviews/providers/review_provider.dart';
import '../data/job_model.dart';
import '../data/job_repository.dart';

export '../data/job_model.dart';

const List<String> kCustomerJobListStatuses = [
  'ALL',
  'PENDING',
  'ACCEPTED',
  'ONGOING',
  'PAYMENT_PENDING',
  'PAID',
  'COMPLETED',
  'DISPUTED',
  'CANCELLED',
  'REFUSED',
];

/// Shared cache invalidation helper for job, payment, and notification updates
void invalidateCustomerJobProviders(Ref ref, [String? jobId]) {
  ref.invalidate(customerJobStatsProvider);
  if (jobId != null && jobId.trim().isNotEmpty) {
    final cleanId = jobId.trim();
    ref.invalidate(customerJobDetailProvider(cleanId));
    ref.invalidate(jobReviewStatusProvider(cleanId));
  }

  for (final status in kCustomerJobListStatuses) {
    ref.invalidate(customerJobsListProvider(status));
  }
}

// ==========================================
// 1. READ PROVIDERS (AUTH & SESSION SCOPED)
// ==========================================

/// Aggregated customer job counts per status
final customerJobStatsProvider = FutureProvider.autoDispose<CustomerJobStats>((
  ref,
) {
  final isAuthenticated = ref.watch(isAuthenticatedProvider);
  final userId = ref.watch(
    currentUserProvider.select((u) => u?['id']?.toString().trim()),
  );
  ref.watch(authSessionEpochProvider);

  // Avoid firing unauthenticated 401 requests while GoRouter redirects on logout
  if (!isAuthenticated || userId == null || userId.isEmpty) {
    return Completer<CustomerJobStats>().future;
  }

  return ref.watch(jobRepositoryProvider).fetchJobStats();
});

/// Paginated list provider per status tab
final customerJobsListProvider = AsyncNotifierProvider.family
    .autoDispose<CustomerJobsListNotifier, PaginatedJobsState, String>(() {
      return CustomerJobsListNotifier();
    });

class CustomerJobsListNotifier
    extends AutoDisposeFamilyAsyncNotifier<PaginatedJobsState, String> {
  static const int _pageSize = 20;

  int _generation = 0;
  String? _activeUserId;

  @override
  Future<PaginatedJobsState> build(String arg) async {
    final gen = ++_generation;

    final isAuthenticated = ref.watch(isAuthenticatedProvider);
    final userId = ref.watch(
      currentUserProvider.select((u) => u?['id']?.toString().trim()),
    );
    ref.watch(authSessionEpochProvider);

    ref.onDispose(() {
      _generation++;
    });

    if (!isAuthenticated || userId == null || userId.isEmpty) {
      _activeUserId = null;
      return Completer<PaginatedJobsState>().future;
    }

    _activeUserId = userId;
    final repo = ref.watch(jobRepositoryProvider);
    final result = await repo.fetchJobsByStatus(
      status: arg,
      page: 1,
      limit: _pageSize,
    );

    if (gen != _generation) {
      return Completer<PaginatedJobsState>().future;
    }
    return result;
  }

  Future<void> refresh({bool showLoading = true}) async {
    if (_activeUserId == null || _activeUserId!.isEmpty) return;

    final gen = _generation;
    if (showLoading) {
      state = const AsyncValue.loading();
    }

    final nextState = await AsyncValue.guard(
      () => ref
          .read(jobRepositoryProvider)
          .fetchJobsByStatus(status: arg, page: 1, limit: _pageSize),
    );

    if (gen != _generation) return;
    state = nextState;
  }

  Future<void> loadMore() async {
    final current = state.valueOrNull;
    if (current == null ||
        !current.hasMore ||
        current.isLoadingMore ||
        _activeUserId == null) {
      return;
    }

    final gen = _generation;
    state = AsyncValue.data(current.copyWith(isLoadingMore: true));

    try {
      final nextPage = current.page + 1;
      final nextResult = await ref
          .read(jobRepositoryProvider)
          .fetchJobsByStatus(status: arg, page: nextPage, limit: _pageSize);

      if (gen != _generation) return;

      final latest = state.valueOrNull ?? current;
      final existingIds = latest.items.map((j) => j.id).toSet();
      final uniqueNew = nextResult.items
          .where((j) => !existingIds.contains(j.id))
          .toList();

      state = AsyncValue.data(
        latest.copyWith(
          items: [...latest.items, ...uniqueNew],
          page: nextPage,
          total: nextResult.total,
          hasMore: nextResult.hasMore,
          isLoadingMore: false,
        ),
      );
    } catch (_) {
      if (gen != _generation) return;
      final latest = state.valueOrNull ?? current;
      state = AsyncValue.data(latest.copyWith(isLoadingMore: false));
    }
  }
}

/// Full details of a single job
final customerJobDetailProvider = FutureProvider.family
    .autoDispose<CustomerJobModel, String>((ref, jobId) {
      final isAuthenticated = ref.watch(isAuthenticatedProvider);
      final userId = ref.watch(
        currentUserProvider.select((u) => u?['id']?.toString().trim()),
      );
      ref.watch(authSessionEpochProvider);

      if (!isAuthenticated || userId == null || userId.isEmpty) {
        return Completer<CustomerJobModel>().future;
      }

      return ref.watch(jobRepositoryProvider).fetchJobDetail(jobId);
    });

// ==========================================
// 2. MUTATION NOTIFIER (Create, Edit, Cancel, Dispute, Safe Deal Payment)
// ==========================================

final customerJobMutationProvider =
    StateNotifierProvider.autoDispose<CustomerJobMutationNotifier, bool>((ref) {
      ref.watch(authSessionEpochProvider);
      return CustomerJobMutationNotifier(ref);
    });

class CustomerJobMutationNotifier extends StateNotifier<bool> {
  final Ref _ref;

  CustomerJobMutationNotifier(this._ref) : super(false);

  void _invalidateJobProviders([String? jobId]) {
    if (!mounted) return;
    invalidateCustomerJobProviders(_ref, jobId);
  }

  /// Call after returning from T-Bank WebView so payment status & review CTA unlock immediately
  void refreshJobAfterPayment(String jobId) {
    _invalidateJobProviders(jobId);
  }

  Future<String> cancelJob(String jobId) async {
    if (state) {
      throw StateError('Операция уже выполняется');
    }

    state = true;
    try {
      final message = await _ref.read(jobRepositoryProvider).cancelJob(jobId);
      _invalidateJobProviders(jobId);
      return message;
    } finally {
      if (mounted) state = false;
    }
  }

  Future<String> disputeJob({
    required String jobId,
    required String reason,
  }) async {
    if (state) {
      throw StateError('Операция уже выполняется');
    }

    state = true;
    try {
      final message = await _ref
          .read(jobRepositoryProvider)
          .disputeJob(jobId: jobId, reason: reason);
      _invalidateJobProviders(jobId);
      return message;
    } finally {
      if (mounted) state = false;
    }
  }

  /// Creates a new job and refreshes dashboard stats and PENDING job lists
  Future<CustomerJobModel> createJob({
    required String categoryId,
    required List<String> subcategoryIds,
    required String description,
    required String address,
    required String timing,
    String? budget,
    String? city,
    String paymentMethod = 'CARD',
    required List<File> localPhotos,
  }) async {
    if (state) {
      throw StateError('Заявка уже отправляется');
    }

    final cleanBudget = budget?.trim();
    final cleanCity = city?.trim();

    state = true;
    try {
      final created = await _ref
          .read(jobRepositoryProvider)
          .createJob(
            categoryId: categoryId,
            subcategoryIds: subcategoryIds,
            description: description,
            address: address,
            timing: timing,
            budget: (cleanBudget == null || cleanBudget.isEmpty)
                ? null
                : cleanBudget,
            city: (cleanCity == null || cleanCity.isEmpty) ? null : cleanCity,
            paymentMethod: paymentMethod,
            localPhotos: localPhotos,
          );

      if (mounted) {
        _ref.invalidate(customerJobStatsProvider);
        _ref.invalidate(customerJobsListProvider('PENDING'));
        _ref.invalidate(customerJobsListProvider('ALL'));
      }

      return created;
    } finally {
      if (mounted) state = false;
    }
  }

  /// Updates an existing PENDING job and refreshes lists and stats
  Future<CustomerJobModel> updateJob({
    required String jobId,
    required String categoryId,
    required List<String> subcategoryIds,
    required String description,
    required String address,
    required String timing,
    String? budget,
    String? city,
    String? paymentMethod,
    required List<String> existingPhotos,
    required List<File> newPhotos,
  }) async {
    if (state) {
      throw StateError('Изменения уже сохраняются');
    }

    final cleanBudget = budget?.trim();
    final cleanCity = city?.trim();

    state = true;
    try {
      final updated = await _ref
          .read(jobRepositoryProvider)
          .updateJob(
            jobId: jobId,
            categoryId: categoryId,
            subcategoryIds: subcategoryIds,
            description: description,
            address: address,
            timing: timing,
            budget: (cleanBudget == null || cleanBudget.isEmpty)
                ? null
                : cleanBudget,
            city: (cleanCity == null || cleanCity.isEmpty) ? null : cleanCity,
            paymentMethod: paymentMethod,
            existingPhotos: existingPhotos,
            newPhotos: newPhotos,
          );

      if (mounted) {
        _ref.invalidate(customerJobStatsProvider);
        _ref.invalidate(customerJobsListProvider('PENDING'));
        _ref.invalidate(customerJobsListProvider('ALL'));
        _ref.invalidate(customerJobDetailProvider(jobId));
      }

      return updated;
    } finally {
      if (mounted) state = false;
    }
  }

  /// Initiates Safe Deal card payment (with optional linked savedCardId)
  Future<String> initiateSafeDealPayment(
    String jobId, {
    String? savedCardId,
  }) async {
    if (state) {
      throw StateError('Оплата уже инициируется');
    }

    state = true;
    try {
      return await _ref
          .read(jobRepositoryProvider)
          .initiateSafeDealPayment(jobId, savedCardId: savedCardId);
    } finally {
      if (mounted) state = false;
    }
  }
}
