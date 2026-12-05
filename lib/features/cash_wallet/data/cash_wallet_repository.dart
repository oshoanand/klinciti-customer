import 'package:dio/dio.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/network/api_client.dart';
import '../../../core/network/api_exceptions.dart';
import 'cash_wallet_models.dart';

final cashWalletRepositoryProvider = Provider<CashWalletRepository>((ref) {
  return CashWalletRepository(ref.watch(apiClientProvider).dio);
});

final workerLedgerProvider = FutureProvider.autoDispose
    .family<WorkerLedgerResponse, String>((ref, workerId) {
      return ref.watch(cashWalletRepositoryProvider).getWorkerLedger(workerId);
    });

final adminCashOverviewProvider = FutureProvider.autoDispose<AdminCashOverview>(
  (ref) {
    return ref.watch(cashWalletRepositoryProvider).getAdminCashOverview();
  },
);

class CashConfirmationResponse {
  final String paymentStatus;
  final String message;

  const CashConfirmationResponse({
    required this.paymentStatus,
    required this.message,
  });
}

class CashWalletRepository {
  final Dio _dio;
  CashWalletRepository(this._dio);

  Map<String, dynamic> _asMap(dynamic raw) {
    if (raw is Map<String, dynamic>) return raw;
    if (raw is Map) return Map<String, dynamic>.from(raw);
    return <String, dynamic>{};
  }

  // CUSTOMER: POST /api/jobs/:jobId/customer-confirm-cash
  Future<CashConfirmationResponse> customerConfirmCash({
    required String jobId,
    required bool confirmed,
    String? disputeReason,
  }) async {
    try {
      final cleanReason = disputeReason?.trim();
      if (!confirmed && (cleanReason == null || cleanReason.length < 5)) {
        throw ApiException('Укажите причину спора (минимум 5 символов)');
      }

      final res = await _dio.post(
        '/jobs/$jobId/customer-confirm-cash',
        data: {
          'confirmed': confirmed,
          if (cleanReason != null && cleanReason.isNotEmpty)
            'disputeReason': cleanReason,
        },
      );

      final data = _asMap(res.data);
      final fallbackStatus = confirmed ? 'CASH_CONFIRMED' : 'DISPUTED';
      final fallbackMessage = confirmed
          ? 'Оплата наличными подтверждена! Теперь вы можете оставить отзыв.'
          : 'Обращение отправлено администратору.';

      return CashConfirmationResponse(
        paymentStatus:
            (data['paymentStatus'] ?? data['status'] ?? fallbackStatus)
                .toString()
                .trim()
                .toUpperCase(),
        message: (data['message']?.toString().trim().isNotEmpty ?? false)
            ? data['message'].toString().trim()
            : fallbackMessage,
      );
    } catch (e) {
      if (e is ApiException) rethrow;
      throw ApiException.fromDioException(e);
    }
  }

  // WORKER: POST /api/jobs/:jobId/worker-confirm-cash
  Future<WorkerWalletModel?> workerConfirmCash(String jobId) async {
    try {
      final res = await _dio.post(
        '/jobs/$jobId/worker-confirm-cash',
        data: const <String, dynamic>{},
      );
      final data = _asMap(res.data);
      final walletJson = data['wallet'];
      if (walletJson is Map) {
        return WorkerWalletModel.fromJson(
          Map<String, dynamic>.from(walletJson),
        );
      }
      return null;
    } catch (e) {
      if (e is ApiException) rethrow;
      throw ApiException.fromDioException(e);
    }
  }

  // WORKER: GET /api/workers/:workerId/ledger
  Future<WorkerLedgerResponse> getWorkerLedger(String workerId) async {
    try {
      final res = await _dio.get('/workers/$workerId/ledger');
      return WorkerLedgerResponse.fromJson(_asMap(res.data));
    } catch (e) {
      if (e is ApiException) rethrow;
      throw ApiException.fromDioException(e);
    }
  }

  // ADMIN
  Future<AdminCashOverview> getAdminCashOverview() async {
    try {
      final res = await _dio.get('/admin/cash/overview');
      return AdminCashOverview.fromJson(_asMap(res.data));
    } catch (e) {
      if (e is ApiException) rethrow;
      throw ApiException.fromDioException(e);
    }
  }

  Future<void> settleWorkerDebt({
    required String workerId,
    required double amountRub,
    required String reference,
    String? note,
  }) async {
    try {
      await _dio.post(
        '/admin/workers/$workerId/settle-debt',
        data: {
          'amountRub': amountRub,
          'reference': reference.trim(),
          if (note != null && note.trim().isNotEmpty) 'note': note.trim(),
        },
      );
    } catch (e) {
      if (e is ApiException) rethrow;
      throw ApiException.fromDioException(e);
    }
  }

  Future<void> updateWorkerCashPolicy({
    required String workerId,
    double? debtLimitRub,
    bool? manualCashBan,
  }) async {
    try {
      await _dio.patch(
        '/admin/workers/$workerId/cash-policy',
        data: {
          if (debtLimitRub != null) 'debtLimitRub': debtLimitRub,
          if (manualCashBan != null) 'manualCashBan': manualCashBan,
        },
      );
    } catch (e) {
      if (e is ApiException) rethrow;
      throw ApiException.fromDioException(e);
    }
  }

  Future<void> resolveCashDispute({
    required String jobId,
    required String resolution, // 'CONFIRM_PAID' | 'REVERSE_COMMISSION'
    required String note,
  }) async {
    try {
      await _dio.post(
        '/admin/jobs/$jobId/resolve-cash-dispute',
        data: {'resolution': resolution, 'note': note.trim()},
      );
    } catch (e) {
      if (e is ApiException) rethrow;
      throw ApiException.fromDioException(e);
    }
  }
}

String extractApiError(Object err) {
  if (err is ApiException && err.message.trim().isNotEmpty) {
    return err.message;
  }
  if (err is DioException) {
    final data = err.response?.data;
    if (data is Map) {
      final msg = data['error'] ?? data['message'] ?? data['details'];
      if (msg != null && msg.toString().trim().isNotEmpty) {
        return msg.toString();
      }
    }
    return ApiException.fromDioException(err).message;
  }
  return 'Не удалось выполнить операцию. Попробуйте еще раз.';
}
