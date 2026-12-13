import 'package:dira_mobile/l10n/l10n.dart';
import 'package:dira_mobile/widgets/whatsapp_opt_in_card.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  Future<void> pumpCard(
    WidgetTester tester, {
    required bool value,
    required Future<void> Function(bool) onChanged,
  }) => tester.pumpWidget(
    MaterialApp(
      locale: const Locale('en'),
      localizationsDelegates: AppLocalizations.localizationsDelegates,
      supportedLocales: AppLocalizations.supportedLocales,
      home: Scaffold(
        body: WhatsappOptInCard(value: value, onChanged: onChanged),
      ),
    ),
  );

  bool switchValue(WidgetTester tester) =>
      tester.widget<SwitchListTile>(find.byType(SwitchListTile)).value;

  testWidgets('says what the switch does', (tester) async {
    await pumpCard(tester, value: false, onChanged: (_) async {});

    expect(find.text('WhatsApp updates'), findsOneWidget);
    expect(
      find.text('A WhatsApp message when the status of your ticket changes'),
      findsOneWidget,
    );
    expect(switchValue(tester), isFalse);
  });

  testWidgets('turning it on saves true and shows it on', (tester) async {
    final saved = <bool>[];
    await pumpCard(
      tester,
      value: false,
      onChanged: (v) async => saved.add(v),
    );

    await tester.tap(find.byType(SwitchListTile));
    await tester.pumpAndSettle();

    expect(saved, [true]);
    expect(switchValue(tester), isTrue);
  });

  testWidgets('turning it off saves false', (tester) async {
    final saved = <bool>[];
    await pumpCard(
      tester,
      value: true,
      onChanged: (v) async => saved.add(v),
    );

    await tester.tap(find.byType(SwitchListTile));
    await tester.pumpAndSettle();

    expect(saved, [false]);
    expect(switchValue(tester), isFalse);
  });

  testWidgets('flips back and says so when saving fails', (tester) async {
    await pumpCard(
      tester,
      value: false,
      onChanged: (_) async => throw Exception('offline'),
    );

    await tester.tap(find.byType(SwitchListTile));
    await tester.pumpAndSettle();

    expect(switchValue(tester), isFalse);
    expect(find.text("Couldn't save. Try again."), findsOneWidget);
  });

  testWidgets('ignores taps while a save is running', (tester) async {
    var calls = 0;
    await pumpCard(
      tester,
      value: false,
      onChanged: (_) async {
        calls++;
        await Future<void>.delayed(const Duration(seconds: 1));
      },
    );

    await tester.tap(find.byType(SwitchListTile));
    await tester.pump();
    await tester.tap(find.byType(SwitchListTile));
    await tester.pumpAndSettle(const Duration(seconds: 1));

    expect(calls, 1);
    expect(switchValue(tester), isTrue);
  });
}
