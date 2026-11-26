import 'package:flutter/material.dart';
import 'package:flutter_lucide/flutter_lucide.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../data/cash_wallet_models.dart';
import '../data/cash_wallet_repository.dart';

class CustomerCashConfirmationCard extends ConsumerStatefulWidget {
  final String jobId;
  final String
  paymentStatus; // 'CASH_DUE' | 'CASH_CONFIRMED' | 'DISPUTED' | 'PENDING'
  final int totalAmountKopeks;
  final VoidCallback onStatusUpdated;

  const CustomerCashConfirmationCard({
    super.key,
    required this.jobId,
    required this.paymentStatus,
    required this.totalAmountKopeks,
    required this.onStatusUpdated,
  });

  @override
  ConsumerState<CustomerCashConfirmationCard> createState() =>
      _CustomerCashConfirmationCardState();
}

class _CustomerCashConfirmationCardState
    extends ConsumerState<CustomerCashConfirmationCard> {
  bool _isSubmitting = false;

  Future<void> _submit({required bool confirmed, String? disputeReason}) async {
    if (_isSubmitting) return;
    setState(() => _isSubmitting = true);

    try {
      await ref
          .read(cashWalletRepositoryProvider)
          .customerConfirmCash(
            jobId: widget.jobId,
            confirmed: confirmed,
            disputeReason: disputeReason,
          );
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            confirmed
                ? 'Оплата наличными подтверждена. Спасибо!'
                : 'Обращение отправлено администратору.',
          ),
        ),
      );
      widget.onStatusUpdated();
    } catch (err) {
      if (!mounted) return;
      ScaffoldMessenger.of(context)
          .showSnackBar(SnackBar(content: Text(extractApiError(err))));
    } finally {
      if (mounted) setState(() => _isSubmitting = false);
    }
  }

  Future<void> _openDisputeSheet() async {
    final controller = TextEditingController();
    final presets = [
      'Исполнитель запросил большую сумму',
      'Оплата еще не передана',
      'Работа выполнена не полностью',
    ];
    String? selectedPreset;

    final reason = await showModalBottomSheet<String>(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.white,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
      ),
      builder: (sheetCtx) => StatefulBuilder(
        builder: (ctx, setSheetState) => Padding(
          padding: EdgeInsets.fromLTRB(
            20,
            16,
            20,
            MediaQuery.viewInsetsOf(ctx).bottom + 20,
          ),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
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
                children: presets.map((preset) {
                  final active = selectedPreset == preset;
                  return ChoiceChip(
                    label: Text(preset),
                    selected: active,
                    onSelected: (_) {
                      setSheetState(() {
                        selectedPreset = preset;
                        controller.text = preset;
                      });
                    },
                  );
                }).toList(),
              ),
              const SizedBox(height: 12),
              TextField(
                controller: controller,
                maxLines: 3,
                decoration: InputDecoration(
                  hintText: 'Опишите ситуацию подробнее (мин. 5 символов)...',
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
                  onPressed: () {
                    final text = controller.text.trim();
                    if (text.length < 5) return;
                    Navigator.pop(sheetCtx, text);
                  },
                  child: const Text('Отправить спор в поддержку'),
                ),
              ),
            ],
          ),
        ),
      ),
    );

    controller.dispose();
    if (reason != null) {
      await _submit(confirmed: false, disputeReason: reason);
    }
  }

  @override
  Widget build(BuildContext context) {
    final amountText = formatRubFromKopeks(widget.totalAmountKopeks);

    if (widget.paymentStatus == 'CASH_CONFIRMED') {
      return _StatusBanner(
        icon: LucideIcons.circle_check,
        color: const Color(0xFF059669),
        bgColor: const Color(0xFFECFDF5),
        title: 'Оплата наличными подтверждена',
        subtitle: 'Вы подтвердили передачу $amountText исполнителю.',
      );
    }

    if (widget.paymentStatus == 'DISPUTED') {
      return const _StatusBanner(
        icon: LucideIcons.triangle_alert,
        color: Color(0xFFD97706),
        bgColor: Color(0xFFFFFBEB),
        title: 'Спор на рассмотрении',
        subtitle:
            'Администратор klinciti проверяет детали оплаты и свяжется с вами.',
      );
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
              onPressed: _isSubmitting ? null : () => _submit(confirmed: true),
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
