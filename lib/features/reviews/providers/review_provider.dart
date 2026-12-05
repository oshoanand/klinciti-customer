import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/network/api_client.dart';
import '../../../core/network/api_exceptions.dart';
import '../../auth/providers/auth_provider.dart';
import '../../jobs/providers/job_provider.dart';
import '../data/review_models.dart';

final dismissedReviewPromptsProvider = StateProvider<Set<String>>((ref) => {});

final jobReviewStatusProvider = FutureProvider.autoDispose
    .family<JobReviewStatus, String>((ref, jobId) async {
      final isAuthenticated = ref.watch(isAuthenticatedProvider);
      final userId = ref.watch(
        currentUserProvider.select((u) => u?['id']?.toString().trim()),
      );
      ref.watch(authSessionEpochProvider);

      final cleanId = jobId.trim();
      if (!isAuthenticated ||
          userId == null ||
          userId.isEmpty ||
          cleanId.isEmpty) {
        return Completer<JobReviewStatus>().future;
      }

      try {
        final api = ref.watch(apiClientProvider);
        final res = await api.dio.get('/reviews/job/$cleanId/status');
        final data = res.data is Map
            ? Map<String, dynamic>.from(res.data as Map)
            : const <String, dynamic>{};
        return JobReviewStatus.fromJson(data);
      } catch (e) {
        throw ApiException.fromDioException(e);
      }
    });

final reviewControllerProvider = Provider<ReviewController>(
  (ref) => ReviewController(ref),
);

class ReviewController {
  final Ref _ref;
  ReviewController(this._ref);

  Future<String> submitReview({
    required String jobId,
    required int rating,
    required List<String> tags,
    String? comment,
  }) async {
    try {
      final api = _ref.read(apiClientProvider);
      final cleanComment = comment?.trim();
      final res = await api.dio.post(
        '/reviews',
        data: {
          'jobId': jobId,
          'rating': rating,
          'tags': tags,
          if (cleanComment != null && cleanComment.isNotEmpty)
            'comment': cleanComment,
        },
      );
      _ref.invalidate(customerJobDetailProvider(jobId));
      _ref.invalidate(jobReviewStatusProvider(jobId));
      final map = res.data is Map
          ? Map<String, dynamic>.from(res.data as Map)
          : const <String, dynamic>{};
      return (map['message'] ?? 'Спасибо за вашу оценку!').toString();
    } catch (e) {
      throw ApiException.fromDioException(e);
    }
  }

  Future<String> editReview({
    required String reviewId,
    required String jobId,
    required int rating,
    required List<String> tags,
    String? comment,
  }) async {
    try {
      final api = _ref.read(apiClientProvider);
      final cleanComment = comment?.trim();
      final res = await api.dio.patch(
        '/reviews/$reviewId',
        data: {
          'rating': rating,
          'tags': tags,
          'comment': (cleanComment != null && cleanComment.isNotEmpty)
              ? cleanComment
              : null,
        },
      );
      _ref.invalidate(customerJobDetailProvider(jobId));
      _ref.invalidate(jobReviewStatusProvider(jobId));
      final map = res.data is Map
          ? Map<String, dynamic>.from(res.data as Map)
          : const <String, dynamic>{};
      return (map['message'] ?? 'Отзыв обновлен').toString();
    } catch (e) {
      throw ApiException.fromDioException(e);
    }
  }

  Future<String> softDeleteReview({
    required String reviewId,
    required String jobId,
  }) async {
    try {
      final api = _ref.read(apiClientProvider);
      final res = await api.dio.delete('/reviews/$reviewId');

      _ref.invalidate(customerJobDetailProvider(jobId));
      _ref.invalidate(jobReviewStatusProvider(jobId));

      final map = res.data is Map
          ? Map<String, dynamic>.from(res.data as Map)
          : const <String, dynamic>{};
      return (map['message'] ?? 'Отзыв удален').toString();
    } catch (e) {
      throw ApiException.fromDioException(e);
    }
  }
}
