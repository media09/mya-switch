import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mya_switch/widgets/animated_feedback_dialog.dart';

void main() {
  testWidgets('loading dialog is rendered before a delayed transaction completes', (tester) async {
    await tester.pumpWidget(const _Harness());

    await tester.tap(find.byKey(const Key('start-transaction')));
    await tester.pump();

    expect(find.byType(CircularProgressIndicator), findsOneWidget);
    expect(find.text('Processing transaction...'), findsOneWidget);
    expect(find.text('Transaction successful'), findsNothing);

    await tester.pump(const Duration(milliseconds: 500));
    await tester.pumpAndSettle();

    expect(find.text('Transaction successful'), findsOneWidget);
    expect(find.byType(CircularProgressIndicator), findsNothing);
    expect(tester.takeException(), isNull);
  });

  testWidgets('loading-to-error dialog transition does not throw', (tester) async {
    await tester.pumpWidget(const _Harness(fail: true));

    await tester.tap(find.byKey(const Key('start-transaction')));
    await tester.pump();

    expect(find.byType(CircularProgressIndicator), findsOneWidget);

    await tester.pump(const Duration(milliseconds: 500));
    await tester.pumpAndSettle();

    expect(find.text('Transaction failed'), findsOneWidget);
    expect(find.byType(CircularProgressIndicator), findsNothing);
    expect(tester.takeException(), isNull);
  });
}

class _Harness extends StatelessWidget {
  const _Harness({this.fail = false});

  final bool fail;

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      home: Scaffold(
        body: Builder(
          builder: (pageContext) => Center(
            child: ElevatedButton(
              key: const Key('start-transaction'),
              onPressed: () async {
                // Mirrors the current transaction flow: push a non-dismissible
                // loading route, wait for a simulated server response, pop it,
                // then immediately push the animated result route.
                showDialog<void>(
                  context: pageContext,
                  barrierDismissible: false,
                  builder: (_) => const AlertDialog(
                    content: Row(
                      children: [
                        CircularProgressIndicator(),
                        SizedBox(width: 16),
                        Text('Processing transaction...'),
                      ],
                    ),
                  ),
                );

                await Future<void>.delayed(const Duration(milliseconds: 100));
                if (!pageContext.mounted) return;

                Navigator.of(pageContext, rootNavigator: true).pop();
                await showAnimatedFeedbackDialog(
                  context: pageContext,
                  success: !fail,
                  message: fail ? 'Transaction failed' : 'Transaction successful',
                );
              },
              child: const Text('Start'),
            ),
          ),
        ),
      ),
    );
  }
}
