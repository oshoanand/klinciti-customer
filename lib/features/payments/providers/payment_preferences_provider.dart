import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../data/payment_model.dart';
import '../data/payment_repository.dart';

export '../data/payment_model.dart';

/// Alias for backward compatibility with widgets referencing SavedCardModel
typedef SavedCardModel = LinkedCardModel;

final customerPaymentPreferencesProvider =
    FutureProvider.autoDispose<CustomerPaymentPreferences>((ref) {
      return ref
          .watch(paymentRepositoryProvider)
          .fetchCustomerPaymentPreferences();
    });

final paymentPreferencesActionsProvider = Provider<PaymentPreferencesActions>(
  (ref) => PaymentPreferencesActions(ref),
);

class PaymentPreferencesActions {
  final Ref _ref;
  PaymentPreferencesActions(this._ref);

  PaymentRepository get _repo => _ref.read(paymentRepositoryProvider);

  /// Updates default payment method ('CARD' or 'CASH') and optionally the default linked card
  Future<void> setDefault({required String method, String? savedCardId}) async {
    await _repo.updateCustomerPaymentPreferences(
      defaultPaymentMethod: method,
      savedCardId: savedCardId,
    );
    _ref.invalidate(customerPaymentPreferencesProvider);
  }

  /// Syncs cards from T-Bank via GET /api/payments/cards and refreshes preferences
  Future<List<LinkedCardModel>> syncCards() async {
    final cards = await _repo.fetchLinkedCards();
    _ref.invalidate(customerPaymentPreferencesProvider);
    return cards;
  }

  /// Initiates T-Bank 3DSHOLD card linking and returns the external bank URL
  Future<String> initiateCardLinking() async {
    final result = await _repo.initiateCardLinking();
    return result.paymentUrl;
  }

  /// Unlinks a saved bank card and refreshes preferences
  Future<void> unlinkCard(String cardId) async {
    await _repo.unlinkCard(cardId);
    _ref.invalidate(customerPaymentPreferencesProvider);
  }

  /// Selects CASH for a completed job at post-completion checkout
  Future<void> selectCashForJob(String jobId) async {
    await _repo.selectCashForJob(jobId);
  }
}
