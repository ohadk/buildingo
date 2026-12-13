import 'package:flutter/material.dart';

import '../core/theme.dart';
import '../l10n/l10n.dart';

/// The "WhatsApp updates" switch.
///
/// Unlike the push-notification switches, this preference lives on the
/// server (which decides who gets a WhatsApp message), so a change is a
/// network call: the switch flips at once and flips back if saving fails.
class WhatsappOptInCard extends StatefulWidget {
  const WhatsappOptInCard({
    super.key,
    required this.value,
    required this.onChanged,
  });

  /// The saved setting.
  final bool value;

  /// Saves the new setting; throwing means it was not saved.
  final Future<void> Function(bool enabled) onChanged;

  @override
  State<WhatsappOptInCard> createState() => _WhatsappOptInCardState();
}

class _WhatsappOptInCardState extends State<WhatsappOptInCard> {
  late bool _value = widget.value;
  bool _saving = false;

  @override
  void didUpdateWidget(covariant WhatsappOptInCard oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (!_saving && widget.value != oldWidget.value) _value = widget.value;
  }

  Future<void> _toggle(bool next) async {
    if (_saving) return;
    final previous = _value;
    setState(() {
      _value = next;
      _saving = true;
    });
    try {
      await widget.onChanged(next);
    } catch (_) {
      if (mounted) {
        setState(() => _value = previous);
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text(context.l10n.settingsWhatsappSaveFailed)),
        );
      }
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    return SwitchListTile(
      contentPadding: EdgeInsets.zero,
      title: Text(l10n.settingsWhatsappUpdates),
      subtitle: Text(
        l10n.settingsWhatsappUpdatesHint,
        style: const TextStyle(fontSize: 12.5),
      ),
      value: _value,
      activeTrackColor: DiraColors.sageDark,
      onChanged: _saving ? null : _toggle,
    );
  }
}
