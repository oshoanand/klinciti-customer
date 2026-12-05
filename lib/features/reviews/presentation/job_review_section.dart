import 'package:flutter/material.dart';
import 'package:flutter_lucide/flutter_lucide.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/network/api_exceptions.dart';
import '../data/review_models.dart';
import '../providers/review_provider.dart';
import 'job_review_bottom_sheet.dart';

class JobReviewSection extends ConsumerWidget {
  final String jobId;
  final String? workerName;

  const JobReviewSection({super.key, required this.jobId, this.workerName});

  String _tagLabel(String code) {
    for (final t in kCustomerToWorkerTags) {
      if (t.code == code) return t.label;
    }
    return code;
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final statusAsync = ref.watch(jobReviewStatusProvider(jobId));
    final dismissed = ref.watch(dismissedReviewPromptsProvider);

    return statusAsync.when(
      loading: () => const SizedBox.shrink(),
      error: (_, __) => const SizedBox.shrink(),
      data: (status) {
        // 1. Optional CTA after full payment
        if (status.canReview && !dismissed.contains(jobId)) {
          return Container(
            padding: const EdgeInsets.all(16),
            decoration: BoxDecoration(
              color: const Color(0xFFF8FAFC),
              borderRadius: BorderRadius.circular(16),
              border: Border.all(color: const Color(0xFFE2E8F0)),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const Row(
                  children: [
                    Icon(
                      Icons.star_rounded,
                      color: Color(0xFFF59E0B),
                      size: 22,
                    ),
                    SizedBox(width: 8),
                    Expanded(
                      child: Text(
                        'Оцените работу мастера',
                        style: TextStyle(
                          fontWeight: FontWeight.bold,
                          fontSize: 15,
                          color: Color(0xFF0F172A),
                        ),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 6),
                const Text(
                  'Заказ полностью оплачен. Отзыв необязателен, но помогает другим клиентам Klinciti.',
                  style: TextStyle(fontSize: 12.5, color: Color(0xFF64748B)),
                ),
                const SizedBox(height: 12),
                Row(
                  children: [
                    Expanded(
                      child: FilledButton(
                        style: FilledButton.styleFrom(
                          backgroundColor: const Color(0xFF0F172A),
                          shape: RoundedRectangleBorder(
                            borderRadius: BorderRadius.circular(12),
                          ),
                        ),
                        onPressed: () => showJobReviewSheet(
                          context,
                          jobId: jobId,
                          workerName: workerName,
                          requireCommentOnLowRating:
                              status.requireCommentOnLowRating,
                          autoFlagMaxRating: status.autoFlagMaxRating,
                        ),
                        child: const Text('Оставить отзыв'),
                      ),
                    ),
                    const SizedBox(width: 8),
                    TextButton(
                      onPressed: () {
                        ref
                            .read(dismissedReviewPromptsProvider.notifier)
                            .state = {
                          ...dismissed,
                          jobId,
                        };
                      },
                      child: const Text('Не сейчас'),
                    ),
                  ],
                ),
              ],
            ),
          );
        }

        // 2. Payment-gated lock notice
        if (status.blockedReason == 'PAYMENT_REQUIRED') {
          return Container(
            padding: const EdgeInsets.all(12),
            decoration: BoxDecoration(
              color: const Color(0xFFFFFBEB),
              borderRadius: BorderRadius.circular(12),
              border: Border.all(color: const Color(0xFFFDE68A)),
            ),
            child: const Row(
              children: [
                Icon(LucideIcons.lock, size: 16, color: Color(0xFFB45309)),
                SizedBox(width: 8),
                Expanded(
                  child: Text(
                    'Оставить отзыв о мастере можно сразу после полной оплаты заказа.',
                    style: TextStyle(fontSize: 12.5, color: Color(0xFF92400E)),
                  ),
                ),
              ],
            ),
          );
        }

        // 3. Existing Review Card (Edit + Reply-Gated Soft Delete)
        final r = status.myReview;
        if (r == null) return const SizedBox.shrink();

        final replyLocksDelete = status.deleteDisabledReason == 'REPLY_EXISTS';
        final stateLabel = r.status == 'PENDING_MODERATION'
            ? 'На модерации'
            : !r.isRevealed
            ? 'Скрыт до ответа мастера'
            : 'Опубликован';

        return Container(
          padding: const EdgeInsets.all(15),
          decoration: BoxDecoration(
            color: Colors.white,
            borderRadius: BorderRadius.circular(16),
            border: Border.all(color: const Color(0xFFE2E8F0)),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  const Icon(
                    Icons.star_rounded,
                    size: 20,
                    color: Color(0xFFF59E0B),
                  ),
                  const SizedBox(width: 6),
                  Text(
                    'Ваш отзыв: ${r.rating} ★',
                    style: const TextStyle(
                      fontWeight: FontWeight.bold,
                      fontSize: 14.5,
                      color: Color(0xFF0F172A),
                    ),
                  ),
                  if (r.isEdited) ...[
                    const SizedBox(width: 6),
                    const Text(
                      '(изменено)',
                      style: TextStyle(
                        fontSize: 11.5,
                        color: Color(0xFF64748B),
                      ),
                    ),
                  ],
                  const Spacer(),
                  Text(
                    stateLabel,
                    style: const TextStyle(
                      fontSize: 11.5,
                      color: Color(0xFF15803D),
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                ],
              ),
              if (r.tags.isNotEmpty) ...[
                const SizedBox(height: 8),
                Wrap(
                  spacing: 6,
                  runSpacing: 6,
                  children: r.tags
                      .map(
                        (code) => Container(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 8,
                            vertical: 4,
                          ),
                          decoration: BoxDecoration(
                            color: const Color(0xFFF1F5F9),
                            borderRadius: BorderRadius.circular(8),
                          ),
                          child: Text(
                            _tagLabel(code),
                            style: const TextStyle(
                              fontSize: 11.5,
                              color: Color(0xFF334155),
                            ),
                          ),
                        ),
                      )
                      .toList(),
                ),
              ],
              if (r.comment != null && r.comment!.isNotEmpty) ...[
                const SizedBox(height: 8),
                Text(
                  r.comment!,
                  style: const TextStyle(
                    fontSize: 13.5,
                    color: Color(0xFF0F172A),
                  ),
                ),
              ],
              if (r.replyText != null && r.replyText!.isNotEmpty) ...[
                const SizedBox(height: 10),
                _replyBox(
                  title: 'Ответ мастера',
                  body: r.replyText!,
                  bgColor: const Color(0xFFF8FAFC),
                  borderColor: const Color(0xFFE2E8F0),
                ),
              ],
              if (r.adminReplyText != null && r.adminReplyText!.isNotEmpty) ...[
                const SizedBox(height: 8),
                _replyBox(
                  title: 'Официальный ответ Klinciti',
                  body: r.adminReplyText!,
                  bgColor: const Color(0xFFEFF6FF),
                  borderColor: const Color(0xFFBFDBFE),
                ),
              ],
              if (status.canEdit || status.canDelete || replyLocksDelete) ...[
                const SizedBox(height: 12),
                Row(
                  children: [
                    if (status.canEdit)
                      Expanded(
                        child: OutlinedButton.icon(
                          onPressed: () => showJobReviewSheet(
                            context,
                            jobId: jobId,
                            workerName: workerName,
                            existingReview: r,
                            requireCommentOnLowRating:
                                status.requireCommentOnLowRating,
                            autoFlagMaxRating: status.autoFlagMaxRating,
                          ),
                          icon: const Icon(LucideIcons.pencil, size: 15),
                          label: const Text('Редактировать'),
                        ),
                      ),
                    if (status.canEdit) const SizedBox(width: 8),
                    Expanded(
                      child: OutlinedButton.icon(
                        style: OutlinedButton.styleFrom(
                          foregroundColor: status.canDelete
                              ? const Color(0xFFDC2626)
                              : const Color(0xFF94A3B8),
                          side: BorderSide(
                            color: status.canDelete
                                ? const Color(0xFFFCA5A5)
                                : const Color(0xFFE2E8F0),
                          ),
                        ),
                        onPressed: status.canDelete
                            ? () => _confirmSoftDelete(context, ref, r.id)
                            : null,
                        icon: Icon(
                          status.canDelete
                              ? LucideIcons.trash
                              : LucideIcons.lock,
                          size: 15,
                        ),
                        label: const Text('Удалить'),
                      ),
                    ),
                  ],
                ),
                if (replyLocksDelete)
                  const Padding(
                    padding: EdgeInsets.only(top: 6),
                    child: Text(
                      'Удаление недоступно, так как на отзыв уже ответил мастер или администратор. Вы можете отредактировать текст.',
                      style: TextStyle(
                        fontSize: 11.5,
                        color: Color(0xFF64748B),
                      ),
                    ),
                  ),
              ],
            ],
          ),
        );
      },
    );
  }

  Widget _replyBox({
    required String title,
    required String body,
    required Color bgColor,
    required Color borderColor,
  }) {
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.all(10),
      decoration: BoxDecoration(
        color: bgColor,
        borderRadius: BorderRadius.circular(10),
        border: Border.all(color: borderColor),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            title,
            style: const TextStyle(
              fontSize: 11.5,
              fontWeight: FontWeight.bold,
              color: Color(0xFF475569),
            ),
          ),
          const SizedBox(height: 3),
          Text(
            body,
            style: const TextStyle(fontSize: 13, color: Color(0xFF1E293B)),
          ),
        ],
      ),
    );
  }

  Future<void> _confirmSoftDelete(
    BuildContext context,
    WidgetRef ref,
    String reviewId,
  ) async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Удалить отзыв?'),
        content: const Text(
          'Ваш отзыв будет скрыт из профиля мастера и исключен из его рейтинга.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: const Text('Отмена'),
          ),
          FilledButton(
            style: FilledButton.styleFrom(backgroundColor: Colors.red),
            onPressed: () => Navigator.pop(ctx, true),
            child: const Text('Удалить'),
          ),
        ],
      ),
    );

    if (ok != true || !context.mounted) return;

    try {
      final msg = await ref
          .read(reviewControllerProvider)
          .softDeleteReview(reviewId: reviewId, jobId: jobId);
      if (context.mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text(msg), backgroundColor: Colors.green),
        );
      }
    } catch (e) {
      if (context.mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(ApiException.fromDioException(e).message),
            backgroundColor: Colors.red,
          ),
        );
      }
    }
  }
}
