import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../core/models.dart';
import '../core/notification_text.dart';
import '../core/notifications_controller.dart';
import '../core/theme.dart';
import '../l10n/l10n.dart';
import 'maintenance_screen.dart';

/// The signed-in person's notifications, newest first. Opening the screen
/// marks everything as read.
class NotificationsScreen extends StatefulWidget {
  const NotificationsScreen({super.key, this.onOpenTicket});

  /// Opens a ticket from a notification. Defaults to the maintenance screen
  /// with that ticket's details; replaceable so the list can be tested alone.
  final void Function(BuildContext context, String ticketId)? onOpenTicket;

  @override
  State<NotificationsScreen> createState() => _NotificationsScreenState();
}

class _NotificationsScreenState extends State<NotificationsScreen> {
  late final NotificationsController _controller;

  /// Rows that were unread at some point during this visit. They stay
  /// highlighted after being marked read, so the person can still tell what
  /// is new.
  final Set<String> _highlightIds = {};

  @override
  void initState() {
    super.initState();
    _controller = context.read<NotificationsController>();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      _dismissBar();
      _syncAndMarkRead();
    });
  }

  /// The "new notification" bar has done its job once the list is open, and
  /// only one bar shows at a time: left up, it would hold back whatever the
  /// next screen needs to say (for example "this ticket no longer exists").
  void _dismissBar() => ScaffoldMessenger.of(context).hideCurrentSnackBar();

  Future<void> _syncAndMarkRead() async {
    _rememberUnread();
    await _controller.refresh();
    if (!mounted) return;
    setState(_rememberUnread);
    await _controller.markAllRead();
  }

  void _rememberUnread() {
    _highlightIds.addAll(
      _controller.items.where((n) => n.isUnread).map((n) => n.id),
    );
  }

  void _open(AppNotification n) {
    final ticketId = n.ticketId;
    if (ticketId == null) return;
    // One may have arrived while the list was open.
    _dismissBar();
    final open = widget.onOpenTicket;
    if (open != null) {
      open(context, ticketId);
      return;
    }
    Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder: (_) => MaintenanceScreen(initialTicketId: ticketId),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final items = context.watch<NotificationsController>().items;

    return Scaffold(
      backgroundColor: DiraColors.cream,
      appBar: AppBar(title: Text(l10n.notificationsTitle)),
      body: RefreshIndicator(
        color: DiraColors.brick,
        onRefresh: _syncAndMarkRead,
        child: items.isEmpty
            ? _EmptyState(
                title: l10n.notificationsEmpty,
                hint: l10n.notificationsEmptyHint,
              )
            : ListView.separated(
                physics: const AlwaysScrollableScrollPhysics(),
                padding: const EdgeInsets.fromLTRB(16, 12, 16, 32),
                itemCount: items.length,
                separatorBuilder: (_, _) => const SizedBox(height: 10),
                itemBuilder: (context, i) {
                  final n = items[i];
                  return _NotificationTile(
                    notification: n,
                    highlighted: n.isUnread || _highlightIds.contains(n.id),
                    onTap: () => _open(n),
                  );
                },
              ),
      ),
    );
  }
}

class _NotificationTile extends StatelessWidget {
  final AppNotification notification;
  final bool highlighted;
  final VoidCallback onTap;

  const _NotificationTile({
    required this.notification,
    required this.highlighted,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final text = notificationText(l10n, notification);
    final isTicket = notification.type == 'ticket_status_changed';

    return Material(
      key: highlighted
          ? ValueKey('notification-highlight-${notification.id}')
          : null,
      color: highlighted ? DiraColors.sagePale : DiraColors.creamCard,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(16),
        side: BorderSide(
          color: highlighted ? DiraColors.sageLight : DiraColors.creamDeep,
        ),
      ),
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.all(14),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Container(
                width: 38,
                height: 38,
                decoration: BoxDecoration(
                  color: highlighted
                      ? DiraColors.sageLight
                      : DiraColors.creamDeep,
                  shape: BoxShape.circle,
                ),
                child: Icon(
                  isTicket
                      ? Icons.build_rounded
                      : Icons.notifications_rounded,
                  size: 19,
                  color: highlighted ? DiraColors.sageDark : DiraColors.inkSoft,
                ),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      text.title,
                      style: TextStyle(
                        fontSize: 15,
                        height: 1.3,
                        fontWeight: highlighted
                            ? FontWeight.w800
                            : FontWeight.w600,
                        color: DiraColors.ink,
                      ),
                    ),
                    if (text.body.isNotEmpty) ...[
                      const SizedBox(height: 3),
                      Text(
                        text.body,
                        style: const TextStyle(
                          fontSize: 13.5,
                          height: 1.35,
                          color: DiraColors.ink,
                        ),
                      ),
                    ],
                    const SizedBox(height: 6),
                    Text(
                      relativeTimeLabel(
                        l10n,
                        notification.createdAt.toLocal(),
                      ),
                      style: const TextStyle(
                        fontSize: 12,
                        color: DiraColors.inkSoft,
                      ),
                    ),
                  ],
                ),
              ),
              if (highlighted) ...[
                const SizedBox(width: 8),
                Container(
                  margin: const EdgeInsets.only(top: 6),
                  width: 9,
                  height: 9,
                  decoration: const BoxDecoration(
                    color: DiraColors.brick,
                    shape: BoxShape.circle,
                  ),
                ),
              ],
            ],
          ),
        ),
      ),
    );
  }
}

class _EmptyState extends StatelessWidget {
  final String title;
  final String hint;

  const _EmptyState({required this.title, required this.hint});

  @override
  Widget build(BuildContext context) {
    // A scrollable, so pull-to-refresh also works on an empty inbox.
    return LayoutBuilder(
      builder: (context, constraints) => SingleChildScrollView(
        physics: const AlwaysScrollableScrollPhysics(),
        child: ConstrainedBox(
          constraints: BoxConstraints(minHeight: constraints.maxHeight),
          child: Center(
            child: Padding(
              padding: const EdgeInsets.all(32),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  const Icon(
                    Icons.notifications_none_rounded,
                    size: 56,
                    color: DiraColors.sageMist,
                  ),
                  const SizedBox(height: 14),
                  Text(
                    title,
                    textAlign: TextAlign.center,
                    style: const TextStyle(
                      fontSize: 17,
                      fontWeight: FontWeight.w800,
                      color: DiraColors.ink,
                    ),
                  ),
                  const SizedBox(height: 6),
                  Text(
                    hint,
                    textAlign: TextAlign.center,
                    style: const TextStyle(
                      fontSize: 13.5,
                      height: 1.4,
                      color: DiraColors.inkSoft,
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}
