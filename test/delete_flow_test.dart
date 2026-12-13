import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:all_in_one/delete_flow.dart';

void main() {
  testWidgets('deleting says nothing at all', (tester) async {
    late BuildContext pageContext;
    await tester.pumpWidget(MaterialApp(
      home: Builder(builder: (context) {
        pageContext = context;
        return const Scaffold(body: SizedBox());
      }),
    ));

    await tester.runAsync(() async {
      await binPaths(pageContext, ['/definitely/not/here/photo.jpg']);
    });
    await tester.pump();

    expect(find.byType(SnackBar), findsNothing);
    expect(find.textContaining('Recycle Bin'), findsNothing);
    expect(find.text('Undo'), findsNothing);
  });

  testWidgets('deleting several says nothing either', (tester) async {
    late BuildContext pageContext;
    await tester.pumpWidget(MaterialApp(
      home: Builder(builder: (context) {
        pageContext = context;
        return const Scaffold(body: SizedBox());
      }),
    ));

    await tester.runAsync(() async {
      await binPaths(pageContext, ['/nope/a.mp3', '/nope/b.mp3']);
    });
    await tester.pump();

    expect(find.byType(SnackBar), findsNothing);
    expect(find.text('Undo'), findsNothing);
  });
}
