import 'package:dio/dio.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/network/api_client.dart';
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

class CashWalletRepository {
  final Dio _dio;
  CashWalletRepository(this._dio);

  // CUSTOMER
  Future<String> customerConfirmCash({
    required String jobId,
    required bool confirmed,
    String? disputeReason,
  }) async {
    final res = await _dio.post(
      '/jobs/$jobId/customer-confirm-cash',
      data: {
        'confirmed': confirmed,
        if (disputeReason != null && disputeReason.trim().isNotEmpty)
          'disputeReason': disputeReason.trim(),
      },
    );
    return (res.data['status'] ?? 'CASH_CONFIRMED').toString();
  }

  // WORKER
  Future<WorkerWalletModel?> workerConfirmCash(String jobId) async {
    final res = await _dio.post('/jobs/$jobId/worker-confirm-cash');
    final walletJson = res.data['wallet'];
    if (walletJson is Map) {
      return WorkerWalletModel.fromJson(Map<String, dynamic>.from(walletJson));
    }
    return null;
  }

  Future<WorkerLedgerResponse> getWorkerLedger(String workerId) async {
    final res = await _dio.get('/workers/$workerId/ledger');
    return WorkerLedgerResponse.fromJson(Map<String, dynamic>.from(res.data));
  }

  // ADMIN
  Future<AdminCashOverview> getAdminCashOverview() async {
    final res = await _dio.get('/admin/cash/overview');
    return AdminCashOverview.fromJson(Map<String, dynamic>.from(res.data));
  }

  Future<void> settleWorkerDebt({
    required String workerId,
    required double amountRub,
    required String reference,
    String? note,
  }) async {
    await _dio.post(
      '/admin/workers/$workerId/settle-debt',
      data: {
        'amountRub': amountRub,
        'reference': reference.trim(),
        if (note != null && note.trim().isNotEmpty) 'note': note.trim(),
      },
    );
  }

  Future<void> updateWorkerCashPolicy({
    required String workerId,
    double? debtLimitRub,
    bool? manualCashBan,
  }) async {
    await _dio.patch(
      '/admin/workers/$workerId/cash-policy',
      data: {
        if (debtLimitRub != null) 'debtLimitRub': debtLimitRub,
        if (manualCashBan != null) 'manualCashBan': manualCashBan,
      },
    );
  }

  Future<void> resolveCashDispute({
    required String jobId,
    required String resolution, // 'CONFIRM_PAID' | 'REVERSE_COMMISSION'
    required String note,
  }) async {
    await _dio.post(
      '/admin/jobs/$jobId/resolve-cash-dispute',
      data: {'resolution': resolution, 'note': note.trim()},
    );
  }
}

String extractApiError(Object err) {
  if (err is DioException) {
    final data = err.response?.data;
    if (data is Map && data['error'] != null) {
      return data['error'].toString();
    }
  }
  return 'Не удалось выполнить операцию. Попробуйте еще раз.';
}
