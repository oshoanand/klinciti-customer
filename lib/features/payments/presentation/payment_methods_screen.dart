import 'package:flutter/material.dart';
import 'package:flutter_lucide/flutter_lucide.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:url_launcher/url_launcher.dart';

import '../../../core/network/api_exceptions.dart';
import '../../../core/router/route_names.dart';
import '../providers/payment_preferences_provider.dart';

class PaymentMethodsScreen extends ConsumerStatefulWidget {
  const PaymentMethodsScreen({super.key});

  @override
  ConsumerState<PaymentMethodsScreen> createState() =>
      _PaymentMethodsScreenState();
}

class _PaymentMethodsScreenState extends ConsumerState<PaymentMethodsScreen>
    with WidgetsBindingObserver {
  bool _isMutating = false;
  bool _isLinkingCard = false;
  bool _awaitingCardLinkReturn = false;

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

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed && _awaitingCardLinkReturn) {
      _awaitingCardLinkReturn = false;
      _syncCards(silent: true);
    }
  }

  void _handleBack() {
    if (context.canPop()) {
      context.pop();
    } else {
      context.go(AppRoutes.home);
    }
  }

  Future<void> _syncCards({bool silent = false}) async {
    try {
      await ref.read(paymentPreferencesActionsProvider).syncCards();
    } on ApiException catch (e) {
      if (!silent && mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text(e.message), backgroundColor: Colors.red),
        );
      }
    } catch (_) {
      if (!silent && mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            content: Text('Не удалось обновить список карт'),
            backgroundColor: Colors.red,
          ),
        );
      }
    }
  }

  Future<void> _setDefault({
    required String method,
    String? savedCardId,
  }) async {
    if (_isMutating) return;
    setState(() => _isMutating = true);

    try {
      await ref
          .read(paymentPreferencesActionsProvider)
          .setDefault(method: method, savedCardId: savedCardId);
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('Способ оплаты по умолчанию сохранен'),
          backgroundColor: Color(0xFF059669),
        ),
      );
    } on ApiException catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(e.message), backgroundColor: Colors.red),
      );
    } catch (_) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('Не удалось обновить способ оплаты'),
          backgroundColor: Colors.red,
        ),
      );
    } finally {
      if (mounted) setState(() => _isMutating = false);
    }
  }

  Future<void> _handleLinkNewCard() async {
    if (_isLinkingCard || _isMutating) return;
    setState(() => _isLinkingCard = true);

    try {
      final url = await ref
          .read(paymentPreferencesActionsProvider)
          .initiateCardLinking();
      final uri = Uri.tryParse(url);
      if (uri == null || !uri.hasScheme) {
        throw ApiException('Некорректная ссылка для привязки карты');
      }

      _awaitingCardLinkReturn = true;
      final launched = await launchUrl(
        uri,
        mode: LaunchMode.externalApplication,
      );

      if (!launched) {
        _awaitingCardLinkReturn = false;
        if (!mounted) return;
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            content: Text('Не удалось открыть страницу банка'),
            backgroundColor: Colors.red,
          ),
        );
      }
    } on ApiException catch (e) {
      _awaitingCardLinkReturn = false;
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(e.message), backgroundColor: Colors.red),
      );
    } catch (_) {
      _awaitingCardLinkReturn = false;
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

  Future<void> _confirmUnlinkCard(LinkedCardModel card) async {
    if (_isMutating) return;

    final confirmed = await showDialog<bool>(
      context: context,
      builder: (dialogCtx) => AlertDialog(
        title: const Text('Удалить карту?'),
        content: Text(
          'Карта ${card.displayLabel} будет отвязана от вашего аккаунта.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(dialogCtx, false),
            child: const Text('Отмена'),
          ),
          ElevatedButton(
            style: ElevatedButton.styleFrom(
              backgroundColor: Colors.red,
              foregroundColor: Colors.white,
            ),
            onPressed: () => Navigator.pop(dialogCtx, true),
            child: const Text('Удалить'),
          ),
        ],
      ),
    );

    if (confirmed != true || !mounted) return;
    setState(() => _isMutating = true);

    try {
      await ref.read(paymentPreferencesActionsProvider).unlinkCard(card.id);
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('Карта успешно отвязана'),
          backgroundColor: Color(0xFF059669),
        ),
      );
    } on ApiException catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(e.message), backgroundColor: Colors.red),
      );
    } catch (_) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('Не удалось отвязать карту'),
          backgroundColor: Colors.red,
        ),
      );
    } finally {
      if (mounted) setState(() => _isMutating = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final prefsAsync = ref.watch(customerPaymentPreferencesProvider);
    final bottomInset = MediaQuery.paddingOf(context).bottom;

    return Scaffold(
      backgroundColor: const Color(0xFFF8FAFC),
      appBar: AppBar(
        backgroundColor: Colors.white,
        surfaceTintColor: Colors.white,
        elevation: 0,
        leading: IconButton(
          icon: const Icon(LucideIcons.arrow_left, color: Color(0xFF0F172A)),
          onPressed: _handleBack,
        ),
        title: const Text(
          'Способы оплаты',
          style: TextStyle(
            fontSize: 18,
            fontWeight: FontWeight.w700,
            color: Color(0xFF0F172A),
          ),
        ),
        actions: [
          IconButton(
            tooltip: 'Обновить карты',
            icon: const Icon(
              LucideIcons.refresh_cw,
              size: 18,
              color: Color(0xFF0F172A),
            ),
            onPressed: _isMutating ? null : () => _syncCards(),
          ),
        ],
        bottom: PreferredSize(
          preferredSize: const Size.fromHeight(1),
          child: Divider(height: 1, color: Colors.grey.shade200),
        ),
      ),
      body: RefreshIndicator(
        color: const Color(0xFF0F172A),
        onRefresh: () => _syncCards(),
        child: prefsAsync.when(
          loading: () => const Center(
            child: CircularProgressIndicator(color: Color(0xFF0F172A)),
          ),
          error: (err, _) => ListView(
            physics: const AlwaysScrollableScrollPhysics(),
            children: [
              SizedBox(height: MediaQuery.sizeOf(context).height * 0.22),
              Padding(
                padding: const EdgeInsets.all(24),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    const Icon(
                      LucideIcons.circle_alert,
                      color: Colors.red,
                      size: 40,
                    ),
                    const SizedBox(height: 12),
                    Text(
                      err is ApiException
                          ? err.message
                          : 'Не удалось загрузить способы оплаты',
                      textAlign: TextAlign.center,
                    ),
                    const SizedBox(height: 14),
                    FilledButton(
                      style: FilledButton.styleFrom(
                        backgroundColor: const Color(0xFF0F172A),
                      ),
                      onPressed: () =>
                          ref.invalidate(customerPaymentPreferencesProvider),
                      child: const Text('Повторить'),
                    ),
                  ],
                ),
              ),
            ],
          ),
          data: (prefs) {
            final isCashDefault = prefs.defaultPaymentMethod == 'CASH';

            return ListView(
              physics: const AlwaysScrollableScrollPhysics(),
              padding: EdgeInsets.fromLTRB(16, 16, 16, bottomInset + 24),
              children: [
                // Info banner
                Container(
                  padding: const EdgeInsets.all(14),
                  decoration: BoxDecoration(
                    color: const Color(0xFFF0F9FF),
                    borderRadius: BorderRadius.circular(14),
                    border: Border.all(color: const Color(0xFFBAE6FD)),
                  ),
                  child: const Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Icon(
                        LucideIcons.shield_check,
                        size: 20,
                        color: Color(0xFF0284C7),
                      ),
                      SizedBox(width: 10),
                      Expanded(
                        child: Text(
                          'Выбранный способ будет подставляться автоматически после выполнения заказа. Перед оплатой вы всегда сможете выбрать другую карту или наличные.',
                          style: TextStyle(
                            fontSize: 12.5,
                            color: Color(0xFF0C4A6E),
                            height: 1.35,
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
                const SizedBox(height: 20),

                // Section 1: Linked Bank Cards
                const Text(
                  'Привязанные карты',
                  style: TextStyle(
                    fontSize: 15,
                    fontWeight: FontWeight.w700,
                    color: Color(0xFF0F172A),
                  ),
                ),
                const SizedBox(height: 10),

                if (prefs.savedCards.isEmpty)
                  Container(
                    padding: const EdgeInsets.all(16),
                    decoration: BoxDecoration(
                      color: Colors.white,
                      borderRadius: BorderRadius.circular(16),
                      border: Border.all(color: const Color(0xFFE2E8F0)),
                    ),
                    child: const Text(
                      'У вас пока нет привязанных банковских карт. Привяжите карту для быстрой и безопасной оплаты заказов.',
                      style: TextStyle(
                        fontSize: 13,
                        color: Color(0xFF64748B),
                        height: 1.35,
                      ),
                    ),
                  )
                else
                  ...prefs.savedCards.map((card) {
                    final isSelected = !isCashDefault && card.isDefault;
                    final exp = card.formattedExpDate;

                    return Padding(
                      padding: const EdgeInsets.only(bottom: 10),
                      child: _PaymentMethodCardTile(
                        icon: LucideIcons.credit_card,
                        title: card.displayLabel,
                        subtitle: exp.isNotEmpty
                            ? 'Действует до $exp'
                            : 'Привязанная банковская карта',
                        badge: isSelected ? 'По умолчанию' : null,
                        selected: isSelected,
                        disabled: _isMutating,
                        onTap: () {
                          if (isSelected) return;
                          _setDefault(method: 'CARD', savedCardId: card.id);
                        },
                        trailingAction: IconButton(
                          tooltip: 'Удалить карту',
                          onPressed: _isMutating
                              ? null
                              : () => _confirmUnlinkCard(card),
                          icon: const Icon(
                            LucideIcons.trash,
                            size: 18,
                            color: Color(0xFFEF4444),
                          ),
                        ),
                      ),
                    );
                  }),

                const SizedBox(height: 6),
                SizedBox(
                  width: double.infinity,
                  height: 48,
                  child: OutlinedButton.icon(
                    onPressed: (_isLinkingCard || _isMutating)
                        ? null
                        : _handleLinkNewCard,
                    style: OutlinedButton.styleFrom(
                      foregroundColor: const Color(0xFF0F172A),
                      backgroundColor: Colors.white,
                      side: const BorderSide(color: Color(0xFFCBD5E1)),
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(14),
                      ),
                    ),
                    icon: _isLinkingCard
                        ? const SizedBox(
                            width: 17,
                            height: 17,
                            child: CircularProgressIndicator(strokeWidth: 2),
                          )
                        : const Icon(LucideIcons.plus, size: 18),
                    label: Text(
                      _isLinkingCard
                          ? 'Открываем страницу банка...'
                          : 'Привязать банковскую карту',
                      style: const TextStyle(
                        fontWeight: FontWeight.w600,
                        fontSize: 14,
                      ),
                    ),
                  ),
                ),

                const SizedBox(height: 24),

                // Section 2: Cash
                const Text(
                  'Другие способы',
                  style: TextStyle(
                    fontSize: 15,
                    fontWeight: FontWeight.w700,
                    color: Color(0xFF0F172A),
                  ),
                ),
                const SizedBox(height: 10),
                _PaymentMethodCardTile(
                  icon: LucideIcons.banknote,
                  title: 'Наличными мастеру',
                  subtitle: 'Оплата после завершения работы (до 10 000 ₽)',
                  badge: isCashDefault ? 'По умолчанию' : null,
                  selected: isCashDefault,
                  disabled: _isMutating,
                  onTap: () {
                    if (isCashDefault) return;
                    _setDefault(method: 'CASH');
                  },
                ),
              ],
            );
          },
        ),
      ),
    );
  }
}

class _PaymentMethodCardTile extends StatelessWidget {
  final IconData icon;
  final String title;
  final String subtitle;
  final String? badge;
  final bool selected;
  final bool disabled;
  final VoidCallback onTap;
  final Widget? trailingAction;

  const _PaymentMethodCardTile({
    required this.icon,
    required this.title,
    required this.subtitle,
    this.badge,
    required this.selected,
    required this.disabled,
    required this.onTap,
    this.trailingAction,
  });

  @override
  Widget build(BuildContext context) {
    return Material(
      color: selected ? const Color(0xFFF0F9FF) : Colors.white,
      borderRadius: BorderRadius.circular(16),
      child: InkWell(
        onTap: disabled ? null : onTap,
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
              if (trailingAction != null) trailingAction!,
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
    );
  }
}
