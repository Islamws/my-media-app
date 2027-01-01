import 'dart:io';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:all_in_one/nearby_send.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  // Real sockets: the two ends speak to each other on this machine.
  HttpOverrides.global = null;

  setUp(() {
    final support = Directory.systemTemp.createTempSync('send_support');
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger.setMockMethodCallHandler(
        const MethodChannel('plugins.flutter.io/path_provider'), (call) async => support.path);
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(const MethodChannel('allinone/multicast'), (call) async => true);
  });

  test('names from another device never leave the folder', () {
    expect(safeRelative('../../etc/passwd'), 'etc/passwd');
    expect(safeRelative('Album/01.mp3'), 'Album/01.mp3');
    expect(safeRelative('a\\..\\b.txt'), 'a/b.txt');
    expect(safeRelative(''), 'file');
    expect(safeRelative('what?.txt'), 'what_.txt');
  });

  test('a device introduces itself in the LocalSend way', () {
    final d = NearbyDevice.fromJson({
      'alias': 'Laptop',
      'fingerprint': 'ABC',
      'deviceType': 'desktop',
      'port': 53318,
      'protocol': 'http',
    }, '192.168.1.9')!;
    expect(d.url('prepare-upload').toString(), 'http://192.168.1.9:53318/api/localsend/v2/prepare-upload');
    expect(NearbyDevice.fromJson({'alias': 'x'}, '1.2.3.4'), isNull);
  });

  test('a file goes from one Mediora to another, asked first', () async {
    final inbox = Directory.systemTemp.createTempSync('inbox');
    var asked = 0;
    final receiver = NearbySend(saveDir: inbox.path, ask: (from, names, bytes) async {
      asked++;
      return names.first != 'no.txt';
    });
    final sender = NearbySend(saveDir: inbox.path, ask: (_, __, ___) async => false);
    await receiver.start();
    await sender.start();
    final src = File('${Directory.systemTemp.createTempSync('out').path}/song.mp3')
      ..writeAsBytesSync(List.generate(300000, (i) => i % 251));
    final to = NearbyDevice(
        fingerprint: receiver.fingerprint, alias: 'R', ip: '127.0.0.1', port: receiver.port, protocol: 'http');

    final t = await sender.send(to, [src]);
    expect(t.state, SendState.done);
    expect(asked, 1);
    final got = File('${inbox.path}/song.mp3');
    expect(got.readAsBytesSync(), src.readAsBytesSync());
    expect(receiver.received, [got.path]);

    // Again: a new name, nothing overwritten.
    await sender.send(to, [src]);
    expect(File('${inbox.path}/song (1).mp3').existsSync(), isTrue);

    final no = File('${src.parent.path}/no.txt')..writeAsStringSync('x');
    final refused = await sender.send(to, [no]);
    expect(refused.state, SendState.declined);
    expect(File('${inbox.path}/no.txt').existsSync(), isFalse);
    expect(sender.history.value.first.ok, isFalse);

    await sender.stop();
    await receiver.stop();
  });
}
