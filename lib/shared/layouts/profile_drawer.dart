import 'package:flutter/material.dart';
import 'package:flutter_lucide/flutter_lucide.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:package_info_plus/package_info_plus.dart';
import 'package:share_plus/share_plus.dart';

import '../../core/router/app_router.dart';
import '../../core/router/route_names.dart';
import '../../core/utils/phone_formatter.dart';
import '../../features/auth/presentation/auth_bottom_sheet.dart';
import '../../features/auth/providers/auth_provider.dart';

final appPackageInfoProvider = FutureProvider<PackageInfo>((ref) async {
  return PackageInfo.fromPlatform();
});

class ProfileDrawer extends ConsumerWidget {
  const ProfileDrawer({super.key});

  // Replace with your live store / landing page URL
  static const String _appShareUrl = 'https://klinciti.ru/app';

  // ==========================================
  // SHARE APP LOGIC
  // ==========================================
  Future<void> _shareApp(BuildContext context) async {
    final box = context.findRenderObject() as RenderBox?;
    await SharePlus.instance.share(
      ShareParams(
        subject: 'klinciti — удобный сервис уборки',
        text:
            'Пользуюсь приложением klinciti для заказа уборки — быстро и удобно! Попробуй тоже: $_appShareUrl',
        sharePositionOrigin: box != null
            ? box.localToGlobal(Offset.zero) & box.size
            : null,
      ),
    );
  }

  // ==========================================
  // UI BUILD
  // ==========================================
  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final isAuthenticated = ref.watch(isAuthenticatedProvider);
    final needsOAuthCompletion = ref.watch(requiresOAuthOnboardingProvider);
    final user = ref.watch(currentUserProvider);
    final packageInfoAsync = ref.watch(appPackageInfoProvider);

    final topInset = MediaQuery.paddingOf(context).top;
    final String? avatarUrl =
        user?['image']?.toString() ?? user?['photo']?.toString();
    String name =
        user?['name']?.toString() ?? user?['first_name']?.toString() ?? '';
    if (name.trim().isEmpty) name = 'Пользователь';

    final String? mobile = user?['mobile']?.toString();
    final String? email = user?['email']?.toString();

    return Drawer(
      width: MediaQuery.sizeOf(context).width * 0.85,
      backgroundColor: Colors.white,
      surfaceTintColor: Colors.transparent,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.horizontal(right: Radius.circular(24)),
      ),
      child: Column(
        children: [
          // ==========================================
          // TOP HEADER
          // ==========================================
          Container(
            width: double.infinity,
            padding: EdgeInsets.fromLTRB(20, topInset + 12, 14, 20),
            decoration: const BoxDecoration(
              gradient: LinearGradient(
                begin: Alignment.topLeft,
                end: Alignment.bottomRight,
                colors: [Color(0xFF0F172A), Color(0xFF1E293B)],
              ),
              borderRadius: BorderRadius.only(topRight: Radius.circular(24)),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  mainAxisAlignment: MainAxisAlignment.end,
                  children: [
                    Material(
                      color: Colors.white.withValues(alpha: 0.12),
                      shape: const CircleBorder(),
                      child: InkWell(
                        customBorder: const CircleBorder(),
                        onTap: () => Navigator.pop(context),
                        child: const Padding(
                          padding: EdgeInsets.all(7),
                          child: Icon(
                            LucideIcons.x,
                            color: Colors.white,
                            size: 18,
                          ),
                        ),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 18),

                if (isAuthenticated)
                  Row(
                    children: [
                      // Read-only Avatar
                      Container(
                        width: 64,
                        height: 64,
                        decoration: BoxDecoration(
                          color: Colors.white.withValues(alpha: 0.12),
                          shape: BoxShape.circle,
                          border: Border.all(
                            color: Colors.white.withValues(alpha: 0.25),
                            width: 2,
                          ),
                        ),
                        child: ClipOval(
                          child: avatarUrl != null && avatarUrl.isNotEmpty
                              ? Image.network(
                                  avatarUrl,
                                  fit: BoxFit.cover,
                                  errorBuilder: (_, __, ___) => const Icon(
                                    LucideIcons.user,
                                    color: Colors.white,
                                    size: 28,
                                  ),
                                )
                              : const Icon(
                                  LucideIcons.user,
                                  color: Colors.white,
                                  size: 28,
                                ),
                        ),
                      ),
                      const SizedBox(width: 14),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              name,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: const TextStyle(
                                color: Colors.white,
                                fontWeight: FontWeight.w700,
                                fontSize: 17,
                                height: 1.2,
                              ),
                            ),
                            if (mobile != null && mobile.isNotEmpty) ...[
                              const SizedBox(height: 4),
                              Text(
                                PhoneFormatter.format(mobile),
                                style: const TextStyle(
                                  color: Color(0xFFCBD5E1),
                                  fontSize: 13.5,
                                  fontWeight: FontWeight.w500,
                                ),
                              ),
                            ],
                            if (email != null && email.isNotEmpty) ...[
                              const SizedBox(height: 2),
                              Text(
                                email,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: const TextStyle(
                                  color: Color(0xFF94A3B8),
                                  fontSize: 12.5,
                                ),
                              ),
                            ],
                          ],
                        ),
                      ),
                    ],
                  )
                else
                  Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      const Text(
                        'Добро пожаловать',
                        style: TextStyle(
                          color: Colors.white,
                          fontSize: 18,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                      const SizedBox(height: 4),
                      const Text(
                        'Войдите, чтобы управлять заказами и способами оплаты.',
                        style: TextStyle(
                          color: Color(0xFF94A3B8),
                          fontSize: 13,
                          height: 1.35,
                        ),
                      ),
                      const SizedBox(height: 14),
                      SizedBox(
                        width: double.infinity,
                        child: FilledButton.icon(
                          style: FilledButton.styleFrom(
                            backgroundColor: Colors.white,
                            foregroundColor: const Color(0xFF0F172A),
                            padding: const EdgeInsets.symmetric(vertical: 11),
                            shape: RoundedRectangleBorder(
                              borderRadius: BorderRadius.circular(12),
                            ),
                          ),
                          onPressed: () {
                            final navContext =
                                rootNavigatorKey.currentContext ?? context;
                            Navigator.pop(context);
                            showAuthBottomSheet(navContext);
                          },
                          icon: const Icon(LucideIcons.log_in, size: 18),
                          label: const Text(
                            'Войти или создать аккаунт',
                            style: TextStyle(fontWeight: FontWeight.w600),
                          ),
                        ),
                      ),
                    ],
                  ),
              ],
            ),
          ),

          // ==========================================
          // NAVIGATION ITEMS
          // ==========================================
          Expanded(
            child: ListView(
              padding: const EdgeInsets.fromLTRB(14, 16, 14, 16),
              children: [
                if (isAuthenticated && needsOAuthCompletion) ...[
                  _OAuthOnboardingBanner(
                    onTap: () {
                      final navContext =
                          rootNavigatorKey.currentContext ?? context;
                      Navigator.of(context).pop();
                      showOAuthCompletionSheet(navContext);
                    },
                  ),
                  const SizedBox(height: 14),
                ],

                if (isAuthenticated) ...[
                  const _SectionLabel('АККАУНТ'),
                  _MenuItem(
                    icon: LucideIcons.user_pen,
                    title: 'Редактировать профиль',
                    subtitle: 'Личные данные и контакты',
                    iconColor: const Color(0xFF0F172A),
                    onTap: () {
                      Navigator.of(context).pop();
                      context.push(AppRoutes.profileEdit);
                    },
                  ),
                  _MenuItem(
                    icon: LucideIcons.clipboard_list,
                    title: 'Мои заказы',
                    subtitle: 'Активные и завершенные заявки',
                    iconColor: const Color(0xFF6366F1),
                    onTap: () {
                      Navigator.of(context).pop();
                      context.push(AppRoutes.jobs);
                    },
                  ),
                  _MenuItem(
                    icon: LucideIcons.credit_card,
                    title: 'Способы оплаты',
                    subtitle: 'Привязанные банковские карты',
                    iconColor: const Color(0xFF0D9488),
                    onTap: () {
                      Navigator.of(context).pop();
                      context.push(AppRoutes.paymentMethods);
                    },
                  ),
                  _MenuItem(
                    icon: LucideIcons.arrow_left_right,
                    title: 'Транзакции',
                    subtitle: 'История оплат, счетов и возвратов',
                    iconColor: const Color(0xFF2563EB),
                    onTap: () {
                      Navigator.of(context).pop();
                      context.push(AppRoutes.customerTransactions);
                    },
                  ),
                  const SizedBox(height: 12),
                ],

                const _SectionLabel('ПРИЛОЖЕНИЕ'),
                _MenuItem(
                  icon: LucideIcons.share_2,
                  title: 'Поделиться приложением',
                  subtitle: 'Пригласите друзей и близких',
                  iconColor: const Color(0xFF0EA5E9),
                  onTap: () => _shareApp(context),
                ),
              ],
            ),
          ),

          // ==========================================
          // STICKY FOOTER: LOGOUT & APP VERSION
          // ==========================================
          SafeArea(
            top: false,
            child: Container(
              padding: const EdgeInsets.fromLTRB(14, 10, 14, 14),
              decoration: const BoxDecoration(
                border: Border(top: BorderSide(color: Color(0xFFF1F5F9))),
              ),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  if (isAuthenticated) ...[
                    _MenuItem(
                      icon: LucideIcons.log_out,
                      title: 'Выйти',
                      subtitle: 'Завершить текущий сеанс',
                      iconColor: const Color(0xFFDC2626),
                      isDestructive: true,
                      showChevron: false,
                      onTap: () {
                        final navContext =
                            rootNavigatorKey.currentContext ?? context;
                        Navigator.of(context).pop();
                        ref.read(authControllerProvider).logout(navContext);
                      },
                    ),
                    const SizedBox(height: 8),
                  ],
                  packageInfoAsync.when(
                    data: (info) => Text(
                      'klinciti • Версия ${info.version} (${info.buildNumber})',
                      style: const TextStyle(
                        fontSize: 12,
                        color: Color(0xFF94A3B8),
                        fontWeight: FontWeight.w500,
                      ),
                    ),
                    loading: () => const SizedBox(height: 16),
                    error: (_, __) => const Text(
                      'klinciti',
                      style: TextStyle(fontSize: 12, color: Color(0xFF94A3B8)),
                    ),
                  ),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _OAuthOnboardingBanner extends StatelessWidget {
  final VoidCallback onTap;
  const _OAuthOnboardingBanner({required this.onTap});

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: const Color(0xFFFFF7ED),
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: const Color(0xFFFED7AA)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const Row(
            children: [
              Icon(
                LucideIcons.triangle_alert,
                color: Color(0xFFE0780F),
                size: 18,
              ),
              SizedBox(width: 8),
              Expanded(
                child: Text(
                  'Подтвердите номер телефона',
                  style: TextStyle(
                    fontSize: 13.5,
                    fontWeight: FontWeight.w700,
                    color: Color(0xFF9A3412),
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 6),
          const Text(
            'Для создания заказов и оплаты нужно привязать телефон и принять правила сервиса.',
            style: TextStyle(
              fontSize: 12,
              color: Color(0xFF7C2D12),
              height: 1.35,
            ),
          ),
          const SizedBox(height: 10),
          SizedBox(
            width: double.infinity,
            child: FilledButton(
              onPressed: onTap,
              style: FilledButton.styleFrom(
                backgroundColor: const Color(0xFFE0780F),
                foregroundColor: Colors.white,
                padding: const EdgeInsets.symmetric(vertical: 9),
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(10),
                ),
              ),
              child: const Text(
                'Завершить регистрацию',
                style: TextStyle(fontSize: 13, fontWeight: FontWeight.w600),
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _SectionLabel extends StatelessWidget {
  final String text;
  const _SectionLabel(this.text);

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(10, 4, 10, 8),
      child: Text(
        text,
        style: const TextStyle(
          fontSize: 11,
          fontWeight: FontWeight.w700,
          letterSpacing: 0.8,
          color: Color(0xFF94A3B8),
        ),
      ),
    );
  }
}

class _MenuItem extends StatelessWidget {
  final IconData icon;
  final String title;
  final String subtitle;
  final Color iconColor;
  final bool isDestructive;
  final bool showChevron;
  final VoidCallback onTap;

  const _MenuItem({
    required this.icon,
    required this.title,
    required this.subtitle,
    this.iconColor = const Color(0xFF0F172A),
    this.isDestructive = false,
    this.showChevron = true,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    final effectiveColor = isDestructive ? const Color(0xFFDC2626) : iconColor;

    return Padding(
      padding: const EdgeInsets.only(bottom: 4),
      child: Material(
        color: Colors.transparent,
        child: InkWell(
          onTap: onTap,
          borderRadius: BorderRadius.circular(14),
          child: Padding(
            padding: const EdgeInsets.symmetric(vertical: 10, horizontal: 10),
            child: Row(
              children: [
                Container(
                  width: 42,
                  height: 42,
                  decoration: BoxDecoration(
                    color: effectiveColor.withValues(alpha: 0.1),
                    borderRadius: BorderRadius.circular(12),
                  ),
                  child: Icon(icon, color: effectiveColor, size: 20),
                ),
                const SizedBox(width: 14),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        title,
                        style: TextStyle(
                          fontWeight: FontWeight.w600,
                          fontSize: 14.5,
                          color: isDestructive
                              ? const Color(0xFFDC2626)
                              : const Color(0xFF0F172A),
                        ),
                      ),
                      const SizedBox(height: 1),
                      Text(
                        subtitle,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(
                          fontSize: 12.5,
                          color: Color(0xFF64748B),
                        ),
                      ),
                    ],
                  ),
                ),
                if (showChevron)
                  const Icon(
                    LucideIcons.chevron_right,
                    size: 18,
                    color: Color(0xFFCBD5E1),
                  ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
