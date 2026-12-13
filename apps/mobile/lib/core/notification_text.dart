import '../l10n/l10n.dart';
import 'models.dart';

/// The label the ticket screens show for a status. "approved" is a legacy
/// value the app displays as the same stage as "in_progress".
String ticketStatusLabel(AppLocalizations l10n, String status) {
  switch (status) {
    case 'open':
      return l10n.statusOpen;
    case 'in_progress':
    case 'approved':
      return l10n.statusInProgress;
    case 'resolved':
      return l10n.statusResolved;
    case 'rejected':
      return l10n.statusRejected;
    default:
      return status;
  }
}

/// What to show for a notification, in the app's language.
///
/// The server always sends finished Hebrew text. For a type this app version
/// knows, the text is rebuilt from the notification's details so it follows
/// the chosen language; anything else falls back to the server's text.
({String title, String body}) notificationText(
  AppLocalizations l10n,
  AppNotification n,
) {
  if (n.type == 'ticket_status_changed') {
    final title = n.ticketTitle;
    final status = n.ticketStatus;
    if (title != null &&
        title.isNotEmpty &&
        status != null &&
        status.isNotEmpty) {
      return (
        title: l10n.notifTicketStatusTitle(title),
        body: l10n.notifTicketStatusBody(ticketStatusLabel(l10n, status)),
      );
    }
  }
  return (title: n.title, body: n.body);
}

/// "5 min ago", "Yesterday", … relative to [now] (the current time by default).
String relativeTimeLabel(
  AppLocalizations l10n,
  DateTime then, {
  DateTime? now,
}) {
  final elapsed = (now ?? DateTime.now()).difference(then);
  // Also covers a timestamp slightly ahead of this phone's clock.
  if (elapsed.inMinutes < 1) return l10n.timeJustNow;
  if (elapsed.inMinutes < 60) return l10n.minutesAgo('${elapsed.inMinutes}');
  if (elapsed.inHours < 24) return l10n.hoursAgo('${elapsed.inHours}');
  if (elapsed.inHours < 48) return l10n.dateYesterday;
  return l10n.daysAgo('${elapsed.inDays}');
}
