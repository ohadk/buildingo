import 'dart:async';

import 'package:flutter/widgets.dart';

import 'api_client.dart';
import 'models.dart';
import 'realtime.dart';

typedef NotificationsFetch = Future<Map<String, dynamic>> Function();
/// Marks as read everything created at or before [upTo].
typedef NotificationsMarkRead =
    Future<Map<String, dynamic>> Function(DateTime upTo);

/// Who the bell belongs to right now, or null when it must stay empty:
/// signed out, not in a building yet, or frozen behind the blocked screen.
String? notificationsUserId({
  required AppUser? user,
  required String? blockedReason,
}) {
  if (user == null || blockedReason != null || user.buildingId == null) {
    return null;
  }
  return user.id;
}

/// The signed-in person's notifications inbox: the list, the unread count,
/// and a stream of new arrivals for the "new notification" bar.
///
/// Production has Realtime switched off, so the inbox is kept fresh by
/// polling; where Realtime is on it only makes new rows show up sooner.
/// A failed load keeps the last known state — a notifications hiccup must
/// never disturb the screens that show the bell.
class NotificationsController extends ChangeNotifier
    with WidgetsBindingObserver {
  NotificationsController({
    NotificationsFetch? fetch,
    NotificationsMarkRead? markRead,
    this.pollInterval = const Duration(seconds: 20),
  }) : _fetch = fetch ?? _defaultFetch,
       _markRead = markRead ?? _defaultMarkRead;

  static Future<Map<String, dynamic>> _defaultFetch() =>
      api.get('/api/notifications');

  static Future<Map<String, dynamic>> _defaultMarkRead(DateTime upTo) => api
      .post('/api/notifications/read', {
        'upTo': upTo.toUtc().toIso8601String(),
      });

  final NotificationsFetch _fetch;
  final NotificationsMarkRead _markRead;

  /// Deliberately slower than the home screen's own polling: this is one
  /// more request from every open app.
  final Duration pollInterval;

  final _arrivals = StreamController<AppNotification>.broadcast();

  String? _userId;
  List<AppNotification> _items = const [];
  int _unreadCount = 0;

  /// Ids of the last successful load; null until the first one, which only
  /// sets the baseline so old notifications are not announced as new.
  Set<String>? _seenIds;

  /// Bumped whenever the signed-in person changes, so an answer that was
  /// requested for someone else is recognised and dropped.
  int _generation = 0;
  Future<void>? _inFlight;
  Timer? _pollTimer;
  StreamSubscription<String>? _realtimeSub;

  /// Newest first, as the server returned them.
  List<AppNotification> get items => List.unmodifiable(_items);
  int get unreadCount => _unreadCount;

  /// A notification that showed up after the first load and is still unread.
  /// When several arrive together only the newest is announced.
  Stream<AppNotification> get arrivals => _arrivals.stream;

  /// Points the inbox at [userId], or empties it when null.
  void attach(String? userId) {
    if (userId == _userId) return;
    _stop();
    _userId = userId;
    _items = const [];
    _unreadCount = 0;
    _seenIds = null;
    notifyListeners();
    if (userId == null) return;

    WidgetsBinding.instance.addObserver(this);
    _realtimeSub = realtime.listen({'notifications'}, refresh);
    _startPolling();
    refresh();
  }

  /// Loads the inbox. A call made while a load is already running joins that
  /// load instead of starting another, so whoever awaits it gets fresh data.
  Future<void> refresh() {
    if (_userId == null) return Future.value();
    final running = _inFlight;
    if (running != null) return running;

    late final Future<void> load;
    load = _load(_generation).whenComplete(() {
      // After sign-out or a switch, _inFlight belongs to someone else's load.
      if (identical(_inFlight, load)) _inFlight = null;
    });
    return _inFlight = load;
  }

  Future<void> _load(int generation) async {
    try {
      final res = await _fetch();
      if (generation != _generation) return;
      final items = ((res['notifications'] ?? []) as List)
          .map((n) => AppNotification.fromJson(n as Map<String, dynamic>))
          .toList();
      _items = items;
      _unreadCount =
          (res['unreadCount'] as num?)?.toInt() ??
          items.where((n) => n.isUnread).length;
      _announceArrival(items);
      notifyListeners();
    } catch (_) {
      // Keep showing what we last knew.
    }
  }

  /// Marks what is on screen as read — and only that. A notification that
  /// reaches the server after this list was loaded stays unread until it has
  /// actually been shown, so the cut-off is the newest one we hold.
  Future<void> markAllRead() async {
    if (_userId == null || _unreadCount == 0 || _items.isEmpty) return;
    final generation = _generation;
    final newestShown = _items
        .map((n) => n.createdAt)
        .reduce((a, b) => a.isAfter(b) ? a : b);
    try {
      final res = await _markRead(newestShown);
      if (generation != _generation) return;
      final now = DateTime.now();
      // A poll may have brought newer rows while the call was on its way.
      _items = _items
          .map((n) => n.createdAt.isAfter(newestShown) ? n : n.markedRead(now))
          .toList();
      _unreadCount = (res['unreadCount'] as num?)?.toInt() ?? 0;
      notifyListeners();
    } catch (_) {
      // Still unread; the next open tries again.
    }
  }

  void _announceArrival(List<AppNotification> items) {
    final seen = _seenIds;
    _seenIds = items.map((n) => n.id).toSet();
    if (seen == null) return;
    final fresh = items.where((n) => !seen.contains(n.id));
    if (fresh.isEmpty) return;
    final newest = fresh.first;
    if (newest.isUnread) _arrivals.add(newest);
  }

  void _startPolling() {
    _pollTimer?.cancel();
    _pollTimer = Timer.periodic(pollInterval, (_) => refresh());
  }

  void _stop() {
    _generation++;
    _inFlight = null;
    _pollTimer?.cancel();
    _pollTimer = null;
    _realtimeSub?.cancel();
    _realtimeSub = null;
    WidgetsBinding.instance.removeObserver(this);
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (_userId == null) return;
    if (state == AppLifecycleState.paused) {
      _pollTimer?.cancel();
      _pollTimer = null;
    } else if (state == AppLifecycleState.resumed) {
      _startPolling();
      refresh();
    }
  }

  @override
  void dispose() {
    _stop();
    _arrivals.close();
    super.dispose();
  }
}
