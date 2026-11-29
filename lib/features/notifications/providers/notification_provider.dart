import 'dart:async';
import 'dart:convert';
import 'dart:developer';

import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/network/api_client.dart';
import '../../../core/socket/socket_service.dart';
import '../../auth/providers/auth_provider.dart';

class NotificationModel {
  final String id;
  final String title;
  final String message;
  final bool isRead;
  final String createdAt;
  final Map<String, dynamic>? data;

  const NotificationModel({
    required this.id,
    required this.title,
    required this.message,
    required this.isRead,
    required this.createdAt,
    this.data,
  });

  NotificationModel copyWith({
    String? id,
    String? title,
    String? message,
    bool? isRead,
    String? createdAt,
    Map<String, dynamic>? data,
  }) {
    return NotificationModel(
      id: id ?? this.id,
      title: title ?? this.title,
      message: message ?? this.message,
      isRead: isRead ?? this.isRead,
      createdAt: createdAt ?? this.createdAt,
      data: data ?? this.data,
    );
  }

  factory NotificationModel.fromJson(Map<String, dynamic> json) {
    Map<String, dynamic>? parsedData;
    final rawData = json['data'];
    if (rawData is Map) {
      parsedData = Map<String, dynamic>.from(rawData);
    } else if (rawData is String && rawData.trim().isNotEmpty) {
      try {
        final decoded = jsonDecode(rawData);
        if (decoded is Map) {
          parsedData = Map<String, dynamic>.from(decoded);
        }
      } catch (_) {}
    }

    return NotificationModel(
      id: (json['id'] ?? '').toString(),
      title: (json['title'] ?? '').toString(),
      message: (json['message'] ?? json['body'] ?? '').toString(),
      isRead: json['is_read'] == true || json['is_read'] == 1,
      createdAt: (json['created_at'] ?? '').toString(),
      data: parsedData,
    );
  }
}

class NotificationRepository {
  final ApiClient _api;
  NotificationRepository(this._api);

  Future<List<NotificationModel>> fetchNotifications() async {
    final res = await _api.dio.get('/notifications');
    final raw = res.data;
    final List<dynamic> list = raw is List
        ? raw
        : (raw is Map && raw['data'] is List
              ? raw['data'] as List<dynamic>
              : const []);

    return list
        .whereType()
        .map((e) => NotificationModel.fromJson(Map<String, dynamic>.from(e)))
        .toList();
  }

  Future<void> markAsRead(String id) async {
    await _api.dio.patch('/notifications/$id/read', data: {});
  }

  Future<void> markAllAsRead() async {
    await _api.dio.patch('/notifications/mark-all-read', data: {});
  }
}

final notificationRepositoryProvider = Provider<NotificationRepository>((ref) {
  return NotificationRepository(ref.watch(apiClientProvider));
});

final notificationsProvider =
    StateNotifierProvider<
      NotificationNotifier,
      AsyncValue<List<NotificationModel>>
    >((ref) {
      final isAuthenticated = ref.watch(isAuthenticatedProvider);
      final userId = ref.watch(
        currentUserProvider.select((u) => u?['id']?.toString().trim()),
      );
      ref.watch(authSessionEpochProvider);

      final repo = ref.watch(notificationRepositoryProvider);
      final socket = ref.watch(socketServiceProvider);

      return NotificationNotifier(
        repo,
        socket,
        activeUserId: (isAuthenticated && userId != null && userId.isNotEmpty)
            ? userId
            : null,
      );
    });

class NotificationNotifier
    extends StateNotifier<AsyncValue<List<NotificationModel>>> {
  final NotificationRepository _repository;
  final SocketService _socket;
  final String? _activeUserId;

  NotificationNotifier(
    this._repository,
    this._socket, {
    required String? activeUserId,
  }) : _activeUserId = activeUserId,
       super(
         activeUserId == null
             ? const AsyncValue.data([])
             : const AsyncValue.loading(),
       ) {
    if (_activeUserId != null) {
      unawaited(fetchInitial());
      _socket.listen('notification', _onSocketNotification);
    }
  }

  bool _matchesAppContext(dynamic payload) {
    if (payload is! Map) return true;
    final raw = (payload['appContext'] ?? payload['app_context'])
        ?.toString()
        .trim()
        .toUpperCase();
    if (raw == null || raw.isEmpty) return true;
    return raw == kAppContext;
  }

  void _onSocketNotification(dynamic payload) {
    if (!mounted || _activeUserId == null) return;
    if (!_matchesAppContext(payload)) return;
    unawaited(fetchInitial(silent: true));
  }

  Future<void> fetchInitial({bool silent = false}) async {
    if (_activeUserId == null) {
      if (mounted) state = const AsyncValue.data([]);
      return;
    }

    try {
      final data = await _repository.fetchNotifications();
      if (!mounted) return;
      state = AsyncValue.data(data);
    } catch (e, st) {
      if (!mounted) return;
      // Preserve loaded notifications if a background socket refresh fails transiently
      if (!silent || !state.hasValue) {
        state = AsyncValue.error(e, st);
      } else {
        log('⚠️ Silent notification refresh failed: $e');
      }
    }
  }

  Future<void> markAsRead(String id) async {
    if (_activeUserId == null) return;

    final previousState = state;
    if (state.hasValue) {
      final currentList = state.value!;
      state = AsyncValue.data(
        currentList
            .map((n) => n.id == id ? n.copyWith(isRead: true) : n)
            .toList(),
      );
    }

    try {
      await _repository.markAsRead(id);
    } catch (e) {
      log('❌ Mark notification read failed: $e');
      if (mounted) state = previousState;
    }
  }

  Future<void> markAllAsRead() async {
    if (_activeUserId == null) return;

    final previousState = state;
    if (state.hasValue) {
      final currentList = state.value!;
      state = AsyncValue.data(
        currentList.map((n) => n.copyWith(isRead: true)).toList(),
      );
    }

    try {
      await _repository.markAllAsRead();
    } catch (e) {
      log('❌ Mark all notifications read failed: $e');
      if (mounted) state = previousState;
    }
  }

  @override
  void dispose() {
    _socket.stopListening('notification', _onSocketNotification);
    super.dispose();
  }
}

// Automatically counts unread notifications for the Red Bell Badge
final unreadCountProvider = Provider<int>((ref) {
  final isAuthenticated = ref.watch(isAuthenticatedProvider);
  if (!isAuthenticated) return 0;

  final asyncNotifications = ref.watch(notificationsProvider);
  return asyncNotifications.maybeWhen(
    data: (notifications) => notifications.where((n) => !n.isRead).length,
    orElse: () => 0,
  );
});
