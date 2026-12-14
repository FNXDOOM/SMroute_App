import 'dart:async';
import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:web_socket_channel/web_socket_channel.dart';

import '../models/notification_model.dart';
import '../services/api_client.dart';

enum NotifFilter { all, rides, promos, payments }

class NotificationProvider extends ChangeNotifier {
  NotificationProvider({ApiClient? api}) : _api = api ?? ApiClient.instance;

  final ApiClient _api;
  int _unreadCount = 0;
  int _session = 0;
  int _revision = 0;

  void Function(String, int?)? onRideStatusUpdated;

  /// Fires for carpool lifecycle notifications (`carpool_*`, `route_assigned`,
  /// `route_reassigned`) so the active ride can re-read the authoritative
  /// stage from the backend — several of these don't change the coarse status.
  void Function(String type, int? relatedId)? onCarpoolEvent;

  final List<AppNotification> _notifications = [];
  NotifFilter _filter = NotifFilter.all;
  bool _isLoading = false;
  String? _error;
  WebSocketChannel? _channel;
  StreamSubscription? _socketSubscription;
  String? _connectedToken;
  int _reconnectAttempts = 0;
  Timer? _reconnectTimer;
  bool _disposed = false;

  NotifFilter get activeFilter => _filter;
  bool get isLoading => _isLoading;
  String? get error => _error;

  int get unreadCount => _unreadCount;

  bool get isLoaded => _isLoaded;
  bool _isLoaded = false;

  List<AppNotification> get filteredNotifications {
    switch (_filter) {
      case NotifFilter.rides:
        return List.unmodifiable(
          _notifications.where((n) => n.type == NotificationType.ride),
        );
      case NotifFilter.promos:
        return List.unmodifiable(
          _notifications.where((n) => n.type == NotificationType.promo),
        );
      case NotifFilter.payments:
        return List.unmodifiable(
          _notifications.where((n) => n.type == NotificationType.payment),
        );
      case NotifFilter.all:
        return List.unmodifiable(_notifications);
    }
  }

  void _applyInbox(Map<String, dynamic> response) {
    final raw = response['notifications'] as List<dynamic>? ?? const [];
    final items = <AppNotification>[];
    for (final entry in raw) {
      if (entry is! Map<String, dynamic>) continue;
      try {
        items.add(AppNotification.fromJson(entry));
      } on FormatException {
        continue;
      }
    }
    _unreadCount =
        response['unread_count'] as int? ??
        items.where((item) => !item.read).length;
    _notifications
      ..clear()
      ..addAll(items);
    _revision++;
    _error = null;
    _isLoaded = true;
  }

  Future<void> loadNotifications({bool connectRealtime = true}) async {
    final session = _session;
    final revision = ++_revision;
    _isLoading = true;
    _error = null;
    notifyListeners();

    try {
      final response = await _api.getJson(
        '/notifications/',
        queryParameters: {'limit': 100},
      );
      if (_disposed || session != _session || revision != _revision) return;
      if (response is! Map<String, dynamic>) {
        throw const FormatException('Invalid notifications response');
      }
      _applyInbox(response);
    } on FormatException {
      if (_disposed || session != _session || revision != _revision) return;
      _error = 'Unexpected server response.';
    } catch (error) {
      if (_disposed || session != _session || revision != _revision) return;
      _error = error is ApiException
          ? error.message
          : 'Unable to load notifications.';
    } finally {
      if (!_disposed && session == _session) {
        _isLoading = false;
        _isLoaded = true;
        notifyListeners();
        if (connectRealtime) await _connectRealtime();
      }
    }
  }

  Future<void> markAllRead() async {
    final session = _session;
    final revision = _revision;
    try {
      await _api.patchJson('/notifications/read-all');
      if (_disposed || session != _session) return;
      if (revision != _revision) {
        await loadNotifications(connectRealtime: false);
        return;
      }
      _revision++;
      _unreadCount = 0;
      for (final n in _notifications) {
        n.read = true;
      }
      notifyListeners();
    } catch (error) {
      if (_disposed || session != _session) return;
      _error = error is ApiException
          ? error.message
          : 'Unable to mark notifications read.';
      notifyListeners();
    }
  }

  Future<void> markRead(String notificationId) async {
    final session = _session;
    try {
      await _api.patchJson('/notifications/$notificationId/read');
      if (_disposed || session != _session) return;
      final index = _notifications.indexWhere((n) => n.id == notificationId);
      if (index != -1 && !_notifications[index].read) {
        _revision++;
        if (_unreadCount > 0) _unreadCount--;
        _notifications[index].read = true;
        notifyListeners();
      }
    } catch (error) {
      if (_disposed || session != _session) return;
      _error = error is ApiException
          ? error.message
          : 'Unable to update notification.';
      notifyListeners();
    }
  }

  void setFilter(NotifFilter filter) {
    if (_filter == filter) return;
    _filter = filter;
    notifyListeners();
  }

  void clear() {
    _session++;
    _unreadCount = 0;
    _isLoading = false;
    _disconnectRealtime();
    _notifications.clear();
    _filter = NotifFilter.all;
    _error = null;
    _isLoaded = false;
    notifyListeners();
  }

  /// Reconnects when the auth token changes (login/logout/refresh).
  Future<void> reconnectIfTokenChanged() async {
    final session = _session;
    final token = await _api.token;
    if (_disposed || session != _session) return;
    if (token != _connectedToken) {
      _disconnectRealtime();
      if (token != null && token.isNotEmpty) {
        await _connectRealtime();
      }
    }
  }

  Future<void> _connectRealtime() async {
    if (_channel != null || _disposed) return;
    final session = _session;

    // Backend requires the JWT as a `token` query param and will close the
    // socket immediately if it's missing — grab a CURRENT one before
    // connecting (a stored snapshot is stale within a minute).
    String? token;
    try {
      token = await _api.liveToken();
    } catch (_) {
      if (!_disposed && session == _session) _scheduleReconnect();
      return;
    }
    // Dispose/clear may have landed during the token mint.
    if (_disposed || session != _session || _channel != null) return;
    if (token == null || token.isEmpty) {
      _scheduleReconnect();
      return;
    }

    final wsUrl = _api.baseUrl
        .replaceFirst('https://', 'wss://')
        .replaceFirst('http://', 'ws://');
    // Correct backend path is /notifications/ws (mounted under the
    // /notifications router prefix) — not /notifications/ws/notifications.
    final uri = Uri.parse(
      '$wsUrl/notifications/ws',
    ).replace(queryParameters: {'token': token});
    _connectedToken = token;
    late final WebSocketChannel channel;
    try {
      channel = WebSocketChannel.connect(uri);
    } catch (_) {
      _scheduleReconnect();
      return;
    }
    _channel = channel;
    _socketSubscription = channel.stream.listen(
      (message) {
        if (_disposed || channel != _channel) return;
        _reconnectAttempts = 0;
        try {
          final data = jsonDecode(message as String) as Map<String, dynamic>;
          if (data['type'] == 'inbox') {
            _applyInbox(data);
            notifyListeners();
            return;
          }
          if (data['type'] == 'notification' &&
              data['notification'] is Map<String, dynamic>) {
            final raw = data['notification'] as Map<String, dynamic>;
            try {
              final item = AppNotification.fromJson(raw);
              if (_notifications.any((n) => n.id == item.id)) return;
              _revision++;
              _unreadCount =
                  data['unread_count'] as int? ??
                  _unreadCount + (item.read ? 0 : 1);
              _notifications.insert(0, item);
              if (_notifications.length > 100) _notifications.removeLast();
              notifyListeners();
            } on FormatException {
              return;
            }

            if (raw['notification_type'] == 'ride_status_updated') {
              // Backend serializes this field as `notification_metadata`,
              // not `metadata`. related_entity_id is the ride that changed.
              final metadata =
                  raw['notification_metadata'] as Map<String, dynamic>?;
              if (metadata != null && metadata['new_status'] != null) {
                onRideStatusUpdated?.call(
                  metadata['new_status'].toString(),
                  int.tryParse(raw['related_entity_id']?.toString() ?? ''),
                );
              }
            } else {
              final type = raw['notification_type']?.toString() ?? '';
              if (type.startsWith('carpool_') ||
                  type == 'route_assigned' ||
                  type == 'route_reassigned') {
                onCarpoolEvent?.call(
                  type,
                  int.tryParse(raw['related_entity_id']?.toString() ?? ''),
                );
              }
            }
          }
        } catch (_) {
          // Ignore malformed socket payloads.
        }
      },
      onError: (_) {
        if (channel == _channel) _scheduleReconnect();
      },
      onDone: () {
        if (channel == _channel) _scheduleReconnect();
      },
      cancelOnError: false,
    );
    // Handshake failures can reach both ready and the stream. Only the
    // current channel may schedule a retry.
    unawaited(
      channel.ready.catchError((Object _) {
        if (channel == _channel) _scheduleReconnect();
      }),
    );
  }

  void _scheduleReconnect() {
    _disconnectChannelOnly();
    if (_disposed) return;
    if (_reconnectAttempts < 15) _reconnectAttempts++;
    _reconnectTimer?.cancel();
    // Keep retrying after an outage, capped at one attempt every 30 seconds.
    _reconnectTimer = Timer(Duration(seconds: 2 * _reconnectAttempts), () {
      if (!_disposed) unawaited(_connectRealtime());
    });
  }

  void _disconnectChannelOnly() {
    _reconnectTimer?.cancel();
    _reconnectTimer = null;
    _socketSubscription?.cancel();
    _socketSubscription = null;
    try {
      _channel?.sink.close();
    } catch (_) {
      // Already closed.
    }
    _channel = null;
  }

  void _disconnectRealtime() {
    _disconnectChannelOnly();
    _connectedToken = null;
    _reconnectAttempts = 0;
  }

  @override
  void dispose() {
    _disposed = true;
    _disconnectRealtime();
    super.dispose();
  }
}
