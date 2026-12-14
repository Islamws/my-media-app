import 'package:all_in_one/background_play.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

/// The offer is only worth making when something is actually missing, and it
/// has to say why in a way that explains the music stopping.

void main() {
  test('the offer is only made when the phone would stop the music', () {
    expect(needsBackgroundPrompt(exempt: true, notifications: true), isFalse);
    expect(needsBackgroundPrompt(exempt: false, notifications: true), isTrue,
        reason: 'battery management alone is enough to stop it');
    expect(needsBackgroundPrompt(exempt: true, notifications: false), isTrue,
        reason: 'no notification means no media session');
    expect(needsBackgroundPrompt(exempt: false, notifications: false), isTrue);
  });

  testWidgets('the sheet explains itself and offers the two routes',
      (tester) async {
    await tester.pumpWidget(const MaterialApp(
      home: Scaffold(body: _OfferProbe()),
    ));
    await tester.pumpAndSettle();
    await tester.tap(find.text('open'));
    await tester.pumpAndSettle();

    expect(find.text('Keep the music playing'), findsOneWidget);
    expect(find.textContaining('screen goes off'), findsOneWidget);
    expect(find.text('Allow'), findsOneWidget);
    expect(find.text('Not now'), findsOneWidget);
    expect(find.text('What else can stop it'), findsOneWidget);
  });
}

/// Opens the same sheet the music tab opens, with both permissions missing.
class _OfferProbe extends StatelessWidget {
  const _OfferProbe();

  @override
  Widget build(BuildContext context) {
    return Center(
      child: TextButton(
        onPressed: () => showBackgroundOfferForTest(context,
            missingBattery: true, missingNotifications: true),
        child: const Text('open'),
      ),
    );
  }
}
