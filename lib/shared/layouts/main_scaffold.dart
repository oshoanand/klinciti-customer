import 'package:flutter/material.dart';
import 'package:flutter_lucide/flutter_lucide.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../features/auth/presentation/auth_bottom_sheet.dart';
import '../../features/auth/providers/auth_provider.dart';
import '../../features/chat/providers/chat_sessions_provider.dart';
import 'profile_drawer.dart';

class MainScaffold extends ConsumerStatefulWidget {
  final StatefulNavigationShell navigationShell;

  const MainScaffold({super.key, required this.navigationShell});

  @override
  ConsumerState<MainScaffold> createState() => _MainScaffoldState();
}

class _MainScaffoldState extends ConsumerState<MainScaffold> {
  final GlobalKey<ScaffoldState> _scaffoldKey = GlobalKey<ScaffoldState>();
  bool _isDrawerOpen = false;

  Future<void> _onTabClick(int index) async {
    if (index == 3) {
      _scaffoldKey.currentState?.openDrawer();
      return;
    }

    // 1. Require authentication for Create Job (1) and Chat (2)
    if (index == 1 || index == 2) {
      if (!ref.read(isAuthenticatedProvider)) {
        await showAuthBottomSheet(context);
        if (!mounted || !ref.read(isAuthenticatedProvider)) return;
      }
    }

    // 2. Require verified phone & terms before opening Create Job (1)
    if (index == 1 && ref.read(requiresOAuthOnboardingProvider)) {
      await showOAuthCompletionSheet(context);
      if (!mounted || ref.read(requiresOAuthOnboardingProvider)) return;
    }

    widget.navigationShell.goBranch(
      index,
      initialLocation: index == widget.navigationShell.currentIndex,
    );
  }

  @override
  Widget build(BuildContext context) {
    final currentIndex = widget.navigationShell.currentIndex;
    final isAuthenticated = ref.watch(isAuthenticatedProvider);
    final needsOAuthCompletion = ref.watch(requiresOAuthOnboardingProvider);

    // Avoid activating chat providers or showing stale unread badges for guests
    final totalUnreadCount = isAuthenticated
        ? ref.watch(totalUnreadChatCountProvider)
        : 0;

    // PopScope closes an open drawer first, then routes back to Home before exiting
    return PopScope(
      canPop: currentIndex == 0 && !_isDrawerOpen,
      onPopInvokedWithResult: (didPop, result) {
        if (didPop) return;
        if (_isDrawerOpen ||
            (_scaffoldKey.currentState?.isDrawerOpen ?? false)) {
          _scaffoldKey.currentState?.closeDrawer();
          return;
        }
        if (currentIndex != 0) {
          widget.navigationShell.goBranch(0);
        }
      },
      child: Scaffold(
        key: _scaffoldKey,
        drawer: const ProfileDrawer(),
        onDrawerChanged: (isOpened) {
          if (_isDrawerOpen != isOpened) {
            setState(() => _isDrawerOpen = isOpened);
          }
        },
        body: widget.navigationShell,
        extendBody: true,
        bottomNavigationBar: Container(
          margin: EdgeInsets.only(
            bottom: MediaQuery.paddingOf(context).bottom + 8,
            left: 16,
            right: 16,
          ),
          decoration: BoxDecoration(
            color: Colors.white.withValues(alpha: 0.95),
            borderRadius: BorderRadius.circular(30),
            boxShadow: [
              BoxShadow(
                color: Colors.black.withValues(alpha: 0.1),
                blurRadius: 20,
                offset: const Offset(0, 4),
              ),
            ],
          ),
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 10),
            child: Row(
              children: [
                Expanded(
                  child: _NavItem(
                    icon: LucideIcons.house,
                    label: 'Главная',
                    isSelected: currentIndex == 0,
                    onTap: () => _onTabClick(0),
                  ),
                ),
                Expanded(
                  child: _NavItem(
                    icon: LucideIcons.plus,
                    label: 'Создать',
                    isSelected: currentIndex == 1,
                    onTap: () => _onTabClick(1),
                  ),
                ),
                Expanded(
                  child: _NavItem(
                    icon: LucideIcons.message_circle_more,
                    label: 'Чат',
                    isSelected: currentIndex == 2,
                    badge: totalUnreadCount,
                    onTap: () => _onTabClick(2),
                  ),
                ),
                Expanded(
                  child: _NavItem(
                    icon: LucideIcons.user,
                    label: 'Профиль',
                    isSelected: _isDrawerOpen,
                    showAlertDot: needsOAuthCompletion,
                    onTap: () => _onTabClick(3),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _NavItem extends StatelessWidget {
  static const Color _activeColor = Color(0xFFE0780F);
  static const Color _inactiveColor = Color(0xFF898784);

  final IconData icon;
  final String label;
  final bool isSelected;
  final VoidCallback onTap;
  final int badge;
  final bool showAlertDot;

  const _NavItem({
    required this.icon,
    required this.label,
    required this.isSelected,
    required this.onTap,
    this.badge = 0,
    this.showAlertDot = false,
  });

  @override
  Widget build(BuildContext context) {
    final color = isSelected ? _activeColor : _inactiveColor;

    return Semantics(
      button: true,
      selected: isSelected,
      label: label,
      child: GestureDetector(
        onTap: onTap,
        behavior: HitTestBehavior.opaque,
        child: Padding(
          padding: const EdgeInsets.symmetric(vertical: 2),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Stack(
                clipBehavior: Clip.none,
                children: [
                  Icon(icon, color: color, size: 24),
                  if (badge > 0 || showAlertDot)
                    Positioned(
                      right: badge > 0 ? -8 : -3,
                      top: badge > 0 ? -6 : -2,
                      child: badge > 0
                          ? AnimatedSwitcher(
                              duration: const Duration(milliseconds: 250),
                              transitionBuilder: (child, animation) =>
                                  ScaleTransition(
                                    scale: animation,
                                    child: child,
                                  ),
                              child: Container(
                                key: ValueKey<int>(badge),
                                padding: const EdgeInsets.symmetric(
                                  horizontal: 5,
                                  vertical: 2,
                                ),
                                constraints: const BoxConstraints(
                                  minWidth: 18,
                                  minHeight: 18,
                                ),
                                decoration: const BoxDecoration(
                                  color: Color(0xFFEF4444),
                                  shape: BoxShape.circle,
                                ),
                                alignment: Alignment.center,
                                child: Text(
                                  badge > 99 ? '99+' : badge.toString(),
                                  textAlign: TextAlign.center,
                                  style: const TextStyle(
                                    color: Colors.white,
                                    fontSize: 9,
                                    fontWeight: FontWeight.bold,
                                    height: 1,
                                  ),
                                ),
                              ),
                            )
                          : Container(
                              width: 9,
                              height: 9,
                              decoration: BoxDecoration(
                                color: _activeColor,
                                shape: BoxShape.circle,
                                border: Border.all(
                                  color: Colors.white,
                                  width: 1.5,
                                ),
                              ),
                            ),
                    ),
                ],
              ),
              const SizedBox(height: 4),
              Text(
                label,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                  color: color,
                  fontWeight: isSelected ? FontWeight.bold : FontWeight.w500,
                  fontSize: 10,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

// =======================================================
// ANIMATED TAB STACK
// (Use this inside your GoRouter navigatorContainerBuilder)
// =======================================================
class FadeIndexedStack extends StatefulWidget {
  final int index;
  final List<Widget> children;
  final Duration duration;

  const FadeIndexedStack({
    super.key,
    required this.index,
    required this.children,
    this.duration = const Duration(milliseconds: 250),
  });

  @override
  State<FadeIndexedStack> createState() => _FadeIndexedStackState();
}

class _FadeIndexedStackState extends State<FadeIndexedStack>
    with SingleTickerProviderStateMixin {
  late final AnimationController _controller;

  @override
  void initState() {
    super.initState();
    // Start fully visible so cold start does not flash blank
    _controller = AnimationController(
      vsync: this,
      duration: widget.duration,
      value: 1.0,
    );
  }

  @override
  void didUpdateWidget(FadeIndexedStack oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.duration != oldWidget.duration) {
      _controller.duration = widget.duration;
    }
    if (widget.index != oldWidget.index) {
      _controller.forward(from: 0.0);
    }
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return FadeTransition(
      opacity: _controller,
      child: IndexedStack(index: widget.index, children: widget.children),
    );
  }
}
