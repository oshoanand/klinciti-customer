import 'package:flutter/material.dart';
import 'package:flutter_lucide/flutter_lucide.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:url_launcher/url_launcher.dart';

import '../../../../core/network/api_exceptions.dart';
import '../../../cash_wallet/data/cash_wallet_models.dart';
import '../../../payments/providers/payment_preferences_provider.dart';

/// Strongly typed selection returned to post-completion checkout screens.
class SelectedPaymentOption {
  /// 'CASH' | 'CARD'
  final String method;

  /// Non-null when a specific linked bank card is selected; null for a one-time new card.
  final String? savedCardId;

  const SelectedPaymentOption({required this.method, this.savedCardId});

  const SelectedPaymentOption.cash() : method = 'CASH', savedCardId = null;

  const SelectedPaymentOption.savedCard(String cardId)
    : method = 'CARD',
      savedCardId = cardId;

  const SelectedPaymentOption.newCard() : method = 'CARD', savedCardId = null;

  bool get isCash => method == 'CASH';
  bool get isCard => method == 'CARD';

  String get selectionKey => isCash
      ? 'CASH'
      : (savedCardId != null ? 'CARD:$savedCardId' : 'NEW_CARD');

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is SelectedPaymentOption &&
          other.method == method &&
          other.savedCardId == savedCardId;

  @override
  int get hashCode => Object.hash(method, savedCardId);
}

class PaymentMethodSelector extends ConsumerStatefulWidget {
  final int totalAmountKopeks;
  final int maxCashKopeks;
  final bool cashAllowedForCustomer;
  final bool workerCanAcceptCash;
  final String? cashUnavailableReason;
  final bool enabled;
  final SelectedPaymentOption? selectedOption;
  final ValueChanged<SelectedPaymentOption> onChanged;

  const PaymentMethodSelector({
    super.key,
    required this.totalAmountKopeks,
    this.maxCashKopeks = 1000000, // 10 000 ₽
    this.cashAllowedForCustomer = true,
    this.workerCanAcceptCash = true,
    this.cashUnavailableReason,
    this.enabled = true,
    this.selectedOption,
    required this.onChanged,
  });

  @override
  ConsumerState<PaymentMethodSelector> createState() =>
      _PaymentMethodSelectorState();
}

class _PaymentMethodSelectorState extends ConsumerState<PaymentMethodSelector>
    with WidgetsBindingObserver {
  SelectedPaymentOption? _localSelection;
  SelectedPaymentOption? _lastNotifiedOption;
  bool _isLinkingCard = false;
  bool _isSyncingCards = false;
  bool _awaitingExternalCardLink = false;

  bool get _isCashEligible =>
      widget.cashAllowedForCustomer &&
      widget.workerCanAcceptCash &&
      widget.totalAmountKopeks <= widget.maxCashKopeks;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  /// Automatically syncs newly linked T-Bank cards when the user returns from the browser.
  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed && _awaitingExternalCardLink) {
      _awaitingExternalCardLink = false;
      _syncLinkedCards();
    }
  }

  SelectedPaymentOption _resolveDefaultOption(
    CustomerPaymentPreferences prefs,
  ) {
    if (prefs.defaultPaymentMethod == 'CASH' && _isCashEligible) {
      return const SelectedPaymentOption.cash();
    }
    if (prefs.defaultCard != null) {
      return SelectedPaymentOption.savedCard(prefs.defaultCard!.id);
    }
    return const SelectedPaymentOption.newCard();
  }

  SelectedPaymentOption _effectiveSelection(CustomerPaymentPreferences prefs) {
    final current = widget.selectedOption ?? _localSelection;
    if (current != null) {
      if (current.isCash && !_isCashEligible) {
        return prefs.defaultCard != null
            ? SelectedPaymentOption.savedCard(prefs.defaultCard!.id)
            : const SelectedPaymentOption.newCard();
      }
      if (current.savedCardId != null &&
          !prefs.savedCards.any((c) => c.id == current.savedCardId)) {
        return _resolveDefaultOption(prefs);
      }
      return current;
    }
    return _resolveDefaultOption(prefs);
  }

  void _syncParentIfNeeded(SelectedPaymentOption active) {
    if (widget.selectedOption == active) {
      _lastNotifiedOption = active;
      return;
    }
    if (_lastNotifiedOption == active) return;

    _lastNotifiedOption = active;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      _localSelection = active;
      widget.onChanged(active);
    });
  }

  void _select(SelectedPaymentOption option) {
    if (!widget.enabled) return;
    setState(() {
      _localSelection = option;
      _lastNotifiedOption = option;
    });
    widget.onChanged(option);
  }

  Future<void> _syncLinkedCards() async {
    if (_isSyncingCards) return;
    setState(() => _isSyncingCards = true);
    try {
      await ref.read(paymentPreferencesActionsProvider).syncCards();
    } catch (_) {
      // Keep UI functional even if sync fails transiently
    } finally {
      if (mounted) setState(() => _isSyncingCards = false);
    }
  }

  Future<void> _initiateCardLinking() async {
    if (!widget.enabled || _isLinkingCard) return;
    setState(() => _isLinkingCard = true);

    try {
      final linkUrl = await ref
          .read(paymentPreferencesActionsProvider)
          .initiateCardLinking();

      final uri = Uri.tryParse(linkUrl);
      if (uri == null || !uri.hasScheme) {
        throw ApiException('Некорректная ссылка для привязки карты');
      }

      _awaitingExternalCardLink = true;
      final launched = await launchUrl(
        uri,
        mode: LaunchMode.externalApplication,
      );

      if (!launched) {
        _awaitingExternalCardLink = false;
        if (!mounted) return;
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            content: Text('Не удалось открыть страницу привязки карты'),
            backgroundColor: Colors.red,
          ),
        );
      }
    } on ApiException catch (e) {
      _awaitingExternalCardLink = false;
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(e.message), backgroundColor: Colors.red),
      );
    } catch (_) {
      _awaitingExternalCardLink = false;
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('Ошибка инициализации привязки карты'),
          backgroundColor: Colors.red,
        ),
      );
    } finally {
      if (mounted) setState(() => _isLinkingCard = false);
    }
  }

  String _cashSubtitle() {
    if (!widget.cashAllowedForCustomer) {
      return 'Оплата наличными временно недоступна для вашего аккаунта';
    }
    if (!widget.workerCanAcceptCash) {
      final reason = widget.cashUnavailableReason?.trim();
      if (reason != null && reason.isNotEmpty) return reason;
      return 'Недоступно для этого мастера — выберите оплату картой';
    }
    if (widget.totalAmountKopeks > widget.maxCashKopeks) {
      return 'Доступно только для заказов до ${formatRubFromKopeks(widget.maxCashKopeks)}';
    }
    return 'Передается исполнителю напрямую после выполнения работы';
  }

  @override
  Widget build(BuildContext context) {
    final prefsAsync = ref.watch(customerPaymentPreferencesProvider);

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          mainAxisAlignment: MainAxisAlignment.spaceBetween,
          children: [
            const Text(
              'Способ оплаты',
              style: TextStyle(
                fontSize: 16,
                fontWeight: FontWeight.w700,
                color: Color(0xFF0F172A),
              ),
            ),
            IconButton(
              onPressed: (_isSyncingCards || !widget.enabled)
                  ? null
                  : _syncLinkedCards,
              tooltip: 'Обновить список карт',
              visualDensity: VisualDensity.compact,
              icon: _isSyncingCards
                  ? const SizedBox(
                      width: 16,
                      height: 16,
                      child: CircularProgressIndicator(strokeWidth: 2),
                    )
                  : const Icon(
                      LucideIcons.refresh_cw,
                      size: 16,
                      color: Color(0xFF64748B),
                    ),
            ),
          ],
        ),
        const SizedBox(height: 8),
        prefsAsync.when(
          loading: () => const Padding(
            padding: EdgeInsets.symmetric(vertical: 20),
            child: Center(child: CircularProgressIndicator(strokeWidth: 2)),
          ),
          error: (err, _) => Container(
            padding: const EdgeInsets.all(14),
            decoration: BoxDecoration(
              color: const Color(0xFFFEF2F2),
              borderRadius: BorderRadius.circular(14),
              border: Border.all(color: const Color(0xFFFECACA)),
            ),
            child: Row(
              children: [
                Expanded(
                  child: Text(
                    err is ApiException
                        ? err.message
                        : 'Не удалось загрузить способы оплаты',
                    style: const TextStyle(
                      fontSize: 13,
                      color: Color(0xFF991B1B),
                    ),
                  ),
                ),
                TextButton(
                  onPressed: () =>
                      ref.invalidate(customerPaymentPreferencesProvider),
                  child: const Text('Повторить'),
                ),
              ],
            ),
          ),
          data: (prefs) {
            final active = _effectiveSelection(prefs);
            _syncParentIfNeeded(active);

            return Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                // 1. All Linked Bank Cards
                ...prefs.savedCards.map((card) {
                  final option = SelectedPaymentOption.savedCard(card.id);
                  final isProfileDefault =
                      prefs.defaultPaymentMethod == 'CARD' && card.isDefault;
                  final exp = card.formattedExpDate;

                  return Padding(
                    padding: const EdgeInsets.only(bottom: 10),
                    child: _OptionTile(
                      icon: LucideIcons.credit_card,
                      title: card.displayLabel,
                      subtitle: exp.isNotEmpty
                          ? 'Привязанная карта • до $exp'
                          : 'Привязанная банковская карта',
                      badge: isProfileDefault ? 'По умолчанию' : null,
                      selected: active == option,
                      enabled: widget.enabled,
                      onTap: () => _select(option),
                    ),
                  );
                }),

                // 2. Always allow paying with a one-time new card
                _OptionTile(
                  icon: LucideIcons.credit_card,
                  title: prefs.savedCards.isEmpty
                      ? 'Банковской картой онлайн'
                      : 'Другой банковской картой',
                  subtitle: 'Безопасная сделка — оплата новой картой',
                  badge:
                      prefs.savedCards.isEmpty &&
                          prefs.defaultPaymentMethod == 'CARD'
                      ? 'По умолчанию'
                      : null,
                  selected: active == const SelectedPaymentOption.newCard(),
                  enabled: widget.enabled,
                  onTap: () => _select(const SelectedPaymentOption.newCard()),
                ),
                const SizedBox(height: 10),

                // 3. Cash Payment Option
                _OptionTile(
                  icon: LucideIcons.banknote,
                  title: 'Наличными мастеру',
                  subtitle: _cashSubtitle(),
                  badge: prefs.defaultPaymentMethod == 'CASH' && _isCashEligible
                      ? 'По умолчанию'
                      : null,
                  selected: active.isCash && _isCashEligible,
                  enabled: widget.enabled && _isCashEligible,
                  onTap: (widget.enabled && _isCashEligible)
                      ? () => _select(const SelectedPaymentOption.cash())
                      : null,
                ),
                const SizedBox(height: 10),

                // 4. Link a New Bank Card (POST /api/payments/cards/link)
                SizedBox(
                  width: double.infinity,
                  child: OutlinedButton.icon(
                    onPressed: (!widget.enabled || _isLinkingCard)
                        ? null
                        : _initiateCardLinking,
                    style: OutlinedButton.styleFrom(
                      foregroundColor: const Color(0xFF0F172A),
                      side: const BorderSide(color: Color(0xFFCBD5E1)),
                      padding: const EdgeInsets.symmetric(vertical: 13),
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(14),
                      ),
                    ),
                    icon: _isLinkingCard
                        ? const SizedBox(
                            width: 16,
                            height: 16,
                            child: CircularProgressIndicator(strokeWidth: 2),
                          )
                        : const Icon(LucideIcons.plus, size: 17),
                    label: Text(
                      _isLinkingCard
                          ? 'Открываем страницу банка...'
                          : 'Привязать банковскую карту',
                      style: const TextStyle(
                        fontWeight: FontWeight.w600,
                        fontSize: 13.5,
                      ),
                    ),
                  ),
                ),
              ],
            );
          },
        ),
      ],
    );
  }
}

class _OptionTile extends StatelessWidget {
  final IconData icon;
  final String title;
  final String subtitle;
  final String? badge;
  final bool selected;
  final bool enabled;
  final VoidCallback? onTap;

  const _OptionTile({
    required this.icon,
    required this.title,
    required this.subtitle,
    this.badge,
    required this.selected,
    required this.enabled,
    this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    return Opacity(
      opacity: enabled ? 1.0 : 0.55,
      child: Material(
        color: selected ? const Color(0xFFF0F9FF) : Colors.white,
        borderRadius: BorderRadius.circular(16),
        child: InkWell(
          onTap: enabled ? onTap : null,
          borderRadius: BorderRadius.circular(16),
          child: Container(
            padding: const EdgeInsets.all(14),
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(16),
              border: Border.all(
                color: selected
                    ? const Color(0xFF0EA5E9)
                    : const Color(0xFFE2E8F0),
                width: selected ? 1.6 : 1,
              ),
            ),
            child: Row(
              children: [
                Container(
                  width: 42,
                  height: 42,
                  decoration: BoxDecoration(
                    color: selected
                        ? const Color(0xFF0EA5E9).withValues(alpha: 0.14)
                        : const Color(0xFFF1F5F9),
                    borderRadius: BorderRadius.circular(12),
                  ),
                  child: Icon(
                    icon,
                    size: 20,
                    color: selected
                        ? const Color(0xFF0284C7)
                        : const Color(0xFF475569),
                  ),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Row(
                        children: [
                          Flexible(
                            child: Text(
                              title,
                              style: const TextStyle(
                                fontWeight: FontWeight.w600,
                                fontSize: 14.5,
                                color: Color(0xFF0F172A),
                              ),
                            ),
                          ),
                          if (badge != null) ...[
                            const SizedBox(width: 8),
                            Container(
                              padding: const EdgeInsets.symmetric(
                                horizontal: 7,
                                vertical: 2,
                              ),
                              decoration: BoxDecoration(
                                color: const Color(0xFFE0F2FE),
                                borderRadius: BorderRadius.circular(8),
                              ),
                              child: Text(
                                badge!,
                                style: const TextStyle(
                                  fontSize: 10.5,
                                  fontWeight: FontWeight.w700,
                                  color: Color(0xFF0369A1),
                                ),
                              ),
                            ),
                          ],
                        ],
                      ),
                      const SizedBox(height: 2),
                      Text(
                        subtitle,
                        style: const TextStyle(
                          fontSize: 12.5,
                          color: Color(0xFF64748B),
                        ),
                      ),
                    ],
                  ),
                ),
                const SizedBox(width: 8),
                Icon(
                  selected ? LucideIcons.circle_check : LucideIcons.circle,
                  size: 20,
                  color: selected
                      ? const Color(0xFF0EA5E9)
                      : const Color(0xFFCBD5E1),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
