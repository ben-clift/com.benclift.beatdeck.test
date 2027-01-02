import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sidedeck/ui/enter_view.dart';

void main() {
  testWidgets('tapping the record goes in once', (tester) async {
    var entered = 0;
    await tester.pumpWidget(MaterialApp(home: Scaffold(body: EnterView(onEnter: () => entered++))));
    await tester.tap(find.byKey(const Key('enter')));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 500));
    expect(entered, 1);
  });
}
