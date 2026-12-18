import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  testWidgets('Flutter test harness renders a basic Material app', (tester) async {
    await tester.pumpWidget(
      const MaterialApp(
        home: Scaffold(
          body: Center(child: Text('MYA SWITCH test harness')),
        ),
      ),
    );

    expect(find.text('MYA SWITCH test harness'), findsOneWidget);
  });
}
