import 'package:flutter/material.dart';

import '../core/theme.dart';
import '../l10n/l10n.dart';

/// Text for the unread badge: nothing at zero, the number up to 99, then "99+"
/// (the server stops counting at 100).
String notificationBadgeLabel(int unreadCount) {
  if (unreadCount <= 0) return '';
  if (unreadCount > 99) return '99+';
  return '$unreadCount';
}

/// The bell in the home header, with a badge for unread notifications.
class NotificationBell extends StatelessWidget {
  const NotificationBell({
    super.key,
    required this.unreadCount,
    required this.onPressed,
  });

  final int unreadCount;
  final VoidCallback onPressed;

  @override
  Widget build(BuildContext context) {
    return IconButton(
      tooltip: context.l10n.notificationsTitle,
      onPressed: onPressed,
      icon: Badge(
        isLabelVisible: unreadCount > 0,
        label: Text(notificationBadgeLabel(unreadCount)),
        backgroundColor: DiraColors.brick,
        textColor: Colors.white,
        child: const Icon(
          Icons.notifications_none_rounded,
          color: DiraColors.brickDark,
        ),
      ),
    );
  }
}
