import 'package:flutter/material.dart';
import 'package:flutter_lucide/flutter_lucide.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../reviews/providers/review_provider.dart';
import '../data/cash_wallet_models.dart';
import '../data/cash_wallet_repository.dart';

class CustomerCashConfirmationCard extends ConsumerStatefulWidget {
  final String jobId;
  final String
  paymentStatus; // 'CASH_DUE' | 'CASH_CONFIRMED' | 'DISPUTED' | 'PENDING'
  final int totalAmountKopeks;
  final String? cashDisputeReason;
  final VoidCallback onStatusUpdated;

  const CustomerCashConfirmationCard({
    super.key,
    required this.jobId,
    required this.paymentStatus,
    required this.totalAmountKopeks,
    this.cashDisputeReason,
    required this.onStatusUpdated,
  });

  @override
  ConsumerState<CustomerCashConfirmationCard> createState() =>
      _CustomerCashConfirmationCardState();
}

class _CustomerCashConfirmationCardState
    extends ConsumerState<CustomerCashConfirmationCard> {
  bool _isSubmitting = false;

  Future<void> _confirmAndSubmitPayment(String amountText) async {
    if (_isSubmitting) return;

    final approved = await showDialog<bool>(
      context: context,
      builder: (dialogCtx) => AlertDialog(
        title: const Text('Подтвердить оплату наличными?'),
        content: Text(
          'Подтвердите, что вы передали исполнителю $amountText наличными. После этого заказ будет считаться полностью оплаченным, и откроется форма отзыва.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(dialogCtx, false),
            child: const Text('Отмена'),
          ),
          FilledButton(
            style: FilledButton.styleFrom(
              backgroundColor: const Color(0xFF0F172A),
            ),
            onPressed: () => Navigator.pop(dialogCtx, true),
            child: const Text('Да, оплачено'),
          ),
        ],
      ),
    );

    if (approved == true && mounted) {
      await _submit(confirmed: true);
    }
  }

  Future<void> _submit({required bool confirmed, String? disputeReason}) async {
    if (_isSubmitting) return;
    setState(() => _isSubmitting = true);

    try {
      final result = await ref
          .read(cashWalletRepositoryProvider)
          .customerConfirmCash(
            jobId: widget.jobId,
            confirmed: confirmed,
            disputeReason: disputeReason,
          );
      if (!mounted) return;

      // Immediately unlock or refresh payment-gated review state
      ref.invalidate(jobReviewStatusProvider(widget.jobId));

      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          backgroundColor: confirmed
              ? const Color(0xFF059669)
              : const Color(0xFFD97706),
          content: Text(result.message),
        ),
      );
      widget.onStatusUpdated();
    } catch (err) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          backgroundColor: const Color(0xFFDC2626),
          content: Text(extractApiError(err)),
        ),
      );
    } finally {
      if (mounted) setState(() => _isSubmitting = false);
    }
  }

  Future<void> _openDisputeSheet() async {
    if (_isSubmitting) return;

    final reason = await showModalBottomSheet<String>(
      context: context,
      useRootNavigator: true,
      isScrollControlled: true,
      backgroundColor: Colors.white,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
      ),
      builder: (_) => const _CashDisputeSheet(),
    );

    if (reason != null && mounted) {
      await _submit(confirmed: false, disputeReason: reason);
    }
  }

  @override
  Widget build(BuildContext context) {
    final status = widget.paymentStatus.trim().toUpperCase();
    final amountText = formatRubFromKopeks(widget.totalAmountKopeks);

    if (status == 'CASH_CONFIRMED') {
      return _StatusBanner(
        icon: LucideIcons.circle_check,
        color: const Color(0xFF059669),
        bgColor: const Color(0xFFECFDF5),
        title: 'Оплата наличными подтверждена',
        subtitle: 'Вы подтвердили передачу $amountText исполнителю.',
      );
    }

    if (status == 'DISPUTED') {
      final hasReason =
          widget.cashDisputeReason != null &&
          widget.cashDisputeReason!.trim().isNotEmpty;
      return _StatusBanner(
        icon: LucideIcons.triangle_alert,
        color: const Color(0xFFD97706),
        bgColor: const Color(0xFFFFFBEB),
        title: 'Спор на рассмотрении',
        subtitle: hasReason ? widget.cashDisputeReason!.trim() : 'Администратор Klinciti проверяет детали оплаты и свяжется с вами.',
      );
    }

    if (status != 'CASH_DUE') {
      return const SizedBox.shrink();
    }

    return Container(
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: const Color(0xFFF8FAFC),
        borderRadius: BorderRadius.circular(20),
        border: Border.all(color: const Color(0xFFBAE6FD), width: 1.5),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Container(
                padding: const EdgeInsets.all(10),
                decoration: BoxDecoration(
                  color: const Color(0xFF0EA5E9).withValues(alpha: 0.12),
                  borderRadius: BorderRadius.circular(12),
                ),
                child: const Icon(
                  LucideIcons.banknote,
                  color: Color(0xFF0284C7),
                  size: 22,
                ),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    const Text(
                      'Подтвердите оплату наличными',
                      style: TextStyle(
                        fontWeight: FontWeight.w700,
                        fontSize: 15.5,
                        color: Color(0xFF0F172A),
                      ),
                    ),
                    Text(
                      'Сумма к передаче исполнителю: $amountText',
                      style: const TextStyle(
                        fontSize: 13,
                        color: Color(0xFF475569),
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
          const SizedBox(height: 14),
          SizedBox(
            width: double.infinity,
            child: FilledButton.icon(
              style: FilledButton.styleFrom(
                backgroundColor: const Color(0xFF0F172A),
                padding: const EdgeInsets.symmetric(vertical: 13),
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(14),
                ),
              ),
              onPressed: _isSubmitting
                  ? null
                  : () => _confirmAndSubmitPayment(amountText),
              icon: _isSubmitting
                  ? const SizedBox(
                      width: 18,
                      height: 18,
                      child: CircularProgressIndicator(
                        strokeWidth: 2,
                        color: Colors.white,
                      ),
                    )
                  : const Icon(LucideIcons.check, size: 18),
              label: Text('Подтвердить оплату $amountText'),
            ),
          ),
          const SizedBox(height: 8),
          SizedBox(
            width: double.infinity,
            child: TextButton.icon(
              style: TextButton.styleFrom(
                foregroundColor: const Color(0xFFDC2626),
              ),
              onPressed: _isSubmitting ? null : _openDisputeSheet,
              icon: const Icon(LucideIcons.flag, size: 16),
              label: const Text('Сообщить о проблеме'),
            ),
          ),
        ],
      ),
    );
  }
}

class _CashDisputeSheet extends StatefulWidget {
  const _CashDisputeSheet();

  @override
  State<_CashDisputeSheet> createState() => _CashDisputeSheetState();
}

class _CashDisputeSheetState extends State<_CashDisputeSheet> {
  static const List<String> _presets = [
    'Исполнитель запросил большую сумму',
    'Оплата еще не передана',
    'Работа выполнена не полностью',
  ];

  final _controller = TextEditingController();
  String? _selectedPreset;
  String? _errorText;

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  void _submit() {
    final text = _controller.text.trim();
    if (text.length < 5) {
      setState(() => _errorText = 'Укажите причину (минимум 5 символов)');
      return;
    }
    Navigator.of(context, rootNavigator: true).pop(text);
  }

  @override
  Widget build(BuildContext context) {
    return SafeArea(
      top: false,
      child: Padding(
        padding: EdgeInsets.fromLTRB(
          20,
          14,
          20,
          MediaQuery.viewInsetsOf(context).bottom + 20,
        ),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Center(
              child: Container(
                width: 36,
                height: 4,
                decoration: BoxDecoration(
                  color: const Color(0xFFE2E8F0),
                  borderRadius: BorderRadius.circular(2),
                ),
              ),
            ),
            const SizedBox(height: 14),
            const Text(
              'Сообщить о проблеме с оплатой',
              style: TextStyle(
                fontSize: 17,
                fontWeight: FontWeight.w700,
                color: Color(0xFF0F172A),
              ),
            ),
            const SizedBox(height: 12),
            Wrap(
              spacing: 8,
              runSpacing: 8,
              children: _presets.map((preset) {
                final active = _selectedPreset == preset;
                return ChoiceChip(
                  label: Text(preset),
                  selected: active,
                  onSelected: (_) {
                    setState(() {
                      _selectedPreset = preset;
                      _controller.text = preset;
                      _errorText = null;
                    });
                  },
                );
              }).toList(),
            ),
            const SizedBox(height: 12),
            TextField(
              controller: _controller,
              maxLines: 3,
              maxLength: 500,
              onChanged: (value) {
                final shouldClearPreset =
                    _selectedPreset != null && value.trim() != _selectedPreset;
                if (_errorText != null || shouldClearPreset) {
                  setState(() {
                    _errorText = null;
                    if (shouldClearPreset) _selectedPreset = null;
                  });
                }
              },
              decoration: InputDecoration(
                hintText: 'Опишите ситуацию подробнее (мин. 5 символов)...',
                errorText: _errorText,
                border: OutlineInputBorder(
                  borderRadius: BorderRadius.circular(14),
                ),
              ),
            ),
            const SizedBox(height: 16),
            SizedBox(
              width: double.infinity,
              child: FilledButton(
                style: FilledButton.styleFrom(
                  backgroundColor: const Color(0xFFDC2626),
                  padding: const EdgeInsets.symmetric(vertical: 14),
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(14),
                  ),
                ),
                onPressed: _submit,
                child: const Text('Отправить спор в поддержку'),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _StatusBanner extends StatelessWidget {
  final IconData icon;
  final Color color;
  final Color bgColor;
  final String title;
  final String subtitle;

  const _StatusBanner({
    required this.icon,
    required this.color,
    required this.bgColor,
    required this.title,
    required this.subtitle,
  });

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: bgColor,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: color.withValues(alpha: 0.3)),
      ),
      child: Row(
        children: [
          Icon(icon, color: color, size: 22),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  title,
                  style: TextStyle(
                    fontWeight: FontWeight.w700,
                    fontSize: 14.5,
                    color: color,
                  ),
                ),
                const SizedBox(height: 2),
                Text(
                  subtitle,
                  style: const TextStyle(
                    fontSize: 12.5,
                    color: Color(0xFF475569),
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}
