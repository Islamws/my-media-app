import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

/// A PDF tapped in Documents opens in Mediora's own reader, as it does from
/// any folder in Files, instead of going to Android's chooser: picking Mediora
/// there opened nothing, because Mediora drops a file from its own provider.

void main() {
  final docs = File('lib/documents_page.dart').readAsStringSync();

  test('a PDF opens in the reader before anything else is tried', () {
    final open = docs.substring(docs.indexOf('Future<void> _open(DocFile d)'));
    final body = open.substring(0, open.indexOf('\n  }\n'));
    final reader = body.indexOf('PdfReaderPage.open(context, d.path)');
    expect(reader, greaterThan(-1));
    expect(body.indexOf('openAnyFile('), greaterThan(reader),
        reason: 'the chooser is only for what the app cannot show');
  });

  test('another app is still a choice in the file menu', () {
    expect(docs, contains("'Open in another app'"));
  });
}
