import 'dart:convert';
import 'dart:io';

import 'package:all_in_one/wifi_transfer.dart';
import 'package:flutter_test/flutter_test.dart';

/// Wi-Fi transfer: the small web server a computer on the same Wi-Fi opens.
void main() {
  late Directory root;
  late WifiTransferServer server;
  late HttpClient client;
  late Uri base;

  setUp(() async {
    root = await Directory.systemTemp.createTemp('wifi');
    Directory('${root.path}/Music').createSync();
    File('${root.path}/Music/song.mp3').writeAsStringSync('la la');
    File('${root.path}/.hidden').writeAsStringSync('x');
    server = WifiTransferServer(root: root.path, code: '1234');
    final port = await server.start(ports: const [0], address: InternetAddress.loopbackIPv4);
    base = Uri.parse('http://127.0.0.1:$port');
    client = HttpClient();
  });

  tearDown(() async {
    client.close(force: true);
    await server.stop();
    root.deleteSync(recursive: true);
  });

  Future<HttpClientResponse> send(String method, String path,
      {List<Cookie> cookies = const [], List<int>? body, String? form}) async {
    final r = await client.openUrl(method, base.resolve(path));
    r.followRedirects = false;
    r.cookies.addAll(cookies);
    if (form != null) {
      r.headers.contentType = ContentType('application', 'x-www-form-urlencoded');
      r.write(form);
    }
    if (body != null) r.add(body);
    return r.close();
  }

  Future<List<Cookie>> signIn() async {
    final r = await send('POST', '/login', form: 'code=1234');
    await r.drain<void>();
    expect(r.statusCode, HttpStatus.seeOther);
    return r.cookies;
  }

  test('nothing is shown without the code', () async {
    var r = await send('GET', '/api/list?path=');
    await r.drain<void>();
    expect(r.statusCode, HttpStatus.unauthorized);
    r = await send('GET', '/');
    final page = await utf8.decodeStream(r);
    expect(page, contains('Type the code'));
    r = await send('POST', '/login', form: 'code=9999');
    expect(await utf8.decodeStream(r), contains('Wrong code'));
    r = await send('GET', '/api/file?path=Music/song.mp3');
    await r.drain<void>();
    expect(r.statusCode, HttpStatus.unauthorized);
  });

  test('ten wrong codes lock everyone out, even with the right one after', () async {
    for (var i = 0; i < WifiTransferServer.maxWrongCodes; i++) {
      await (await send('POST', '/login', form: 'code=0000')).drain<void>();
    }
    final r = await send('POST', '/login', form: 'code=1234');
    expect(await utf8.decodeStream(r), contains('Too many wrong codes'));
  });

  test('the code opens folders, downloads and uploads', () async {
    final me = await signIn();
    var r = await send('GET', '/', cookies: me);
    expect(await utf8.decodeStream(r), contains('Upload files'));

    r = await send('GET', '/api/list?path=', cookies: me);
    final list = jsonDecode(await utf8.decodeStream(r)) as Map;
    final names = [for (final e in list['entries'] as List) e['name']];
    expect(names, ['Music'], reason: 'hidden files stay hidden');

    r = await send('GET', '/api/list?path=Music', cookies: me);
    expect(await utf8.decodeStream(r), contains('song.mp3'));

    r = await send('GET', '/api/file?path=Music/song.mp3', cookies: me);
    expect(r.headers.value('content-disposition'), contains('song.mp3'));
    expect(await utf8.decodeStream(r), 'la la');

    r = await send('POST', '/api/upload?dir=Music&name=song.mp3', cookies: me, body: utf8.encode('new'));
    expect(jsonDecode(await utf8.decodeStream(r))['name'], 'song (1).mp3',
        reason: 'nothing is overwritten');
    expect(File('${root.path}/Music/song.mp3').readAsStringSync(), 'la la');
    expect(File('${root.path}/Music/song (1).mp3').readAsStringSync(), 'new');
    expect(server.received, ['${root.path}/Music/song (1).mp3']);
    expect(Directory('${root.path}/Music').listSync().where((e) => e.path.endsWith('.part')), isEmpty);

    r = await send('POST', '/api/mkdir?dir=&name=Docs', cookies: me);
    await r.drain<void>();
    expect(Directory('${root.path}/Docs').existsSync(), isTrue);
    expect(server.log.value.any((l) => l.startsWith('Received')), isTrue);
  });

  test('nothing outside the phone storage can be reached', () async {
    final me = await signIn();
    for (final path in ['/api/list?path=..', '/api/list?path=Music/../..', '/api/file?path=../etc/passwd',
        '/api/file?path=.hidden', '/api/list?path=%2E%2E']) {
      final r = await send('GET', path, cookies: me);
      await r.drain<void>();
      expect(r.statusCode, HttpStatus.notFound, reason: path);
    }
    final r = await send('POST', '/api/upload?dir=..&name=x.txt', cookies: me, body: [1]);
    await r.drain<void>();
    expect(r.statusCode, HttpStatus.badRequest);
    expect(server.resolve('a/../../b'), isNull);
    expect(server.resolve(''), root.path);
  });

  test('the code is four digits and new each time', () {
    final codes = {for (var i = 0; i < 20; i++) WifiTransferServer(root: '/x').code};
    expect(codes.every((c) => RegExp(r'^\d{4}$').hasMatch(c)), isTrue);
    expect(codes.length, greaterThan(1));
  });

  test('the Files menu opens it', () {
    final src = File('lib/file_manager_page.dart').readAsStringSync();
    expect(src, contains("case 'wifi':"));
    expect(src, contains('openWifiTransfer(context)'));
  });
}
