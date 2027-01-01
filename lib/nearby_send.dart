import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:math';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:path_provider/path_provider.dart';

/// Mediora Send: files to and from the phones and computers around, on the
/// same Wi-Fi, in the open LocalSend protocol (version 2). Any app that speaks
/// it sees Mediora and can exchange files with it: LocalSend, Prism, and other
/// Medioras. Written for Mediora from the protocol's public description; the
/// idea of the screen is from Prism's phone app (MIT).
const int lsPort = 53317;
const String lsGroup = '224.0.0.167';
const String lsApi = '/api/localsend/v2';

const _multicast = MethodChannel('allinone/multicast');

/// A device that answered on the network.
class NearbyDevice {
  final String fingerprint;
  final String alias;
  final String? model;

  /// mobile, desktop, web, headless or server.
  final String type;
  final String ip;
  final int port;

  /// http or https: how it is spoken to.
  final String protocol;
  final DateTime seen;

  NearbyDevice({
    required this.fingerprint,
    required this.alias,
    required this.ip,
    this.model,
    this.type = 'desktop',
    this.port = lsPort,
    this.protocol = 'https',
    DateTime? seen,
  }) : seen = seen ?? DateTime.now();

  /// What a device says about itself, in an announcement, /register or
  /// prepare-upload; null when it is not one.
  static NearbyDevice? fromJson(Object? json, String ip) {
    if (json is! Map) return null;
    final fp = json['fingerprint'];
    final alias = json['alias'];
    if (fp is! String || fp.isEmpty || alias is! String) return null;
    final port = json['port'];
    final protocol = json['protocol'];
    final type = json['deviceType'];
    return NearbyDevice(
      fingerprint: fp,
      alias: alias.length > 60 ? alias.substring(0, 60) : alias,
      ip: ip,
      model: json['deviceModel'] is String ? json['deviceModel'] as String : null,
      type: type is String ? type : 'desktop',
      port: port is int && port > 0 && port < 65536 ? port : lsPort,
      protocol: protocol == 'http' ? 'http' : 'https',
    );
  }

  Uri url(String path, [Map<String, String>? query]) => Uri(
      scheme: protocol, host: ip, port: port, path: '$lsApi/$path', queryParameters: query);
}

enum SendState { waiting, running, done, declined, busy, failed, cancelled }

/// One exchange with one device, in either direction.
class NearbyTransfer {
  final String id = _randomId(12);
  final NearbyDevice peer;
  final bool outgoing;
  final List<String> names;
  final int total;
  int done = 0;
  SendState state = SendState.waiting;
  String? problem;
  final int startedAt = DateTime.now().millisecondsSinceEpoch;
  int? endedAt;
  bool _cancel = false;
  String? sessionId;

  NearbyTransfer(this.peer, this.outgoing, this.names, this.total);

  double get fraction => total <= 0 ? 0 : (done / total).clamp(0.0, 1.0);

  bool get active => state == SendState.waiting || state == SendState.running;

  /// Bytes a second since it began.
  int get speed {
    final ms = (endedAt ?? DateTime.now().millisecondsSinceEpoch) - startedAt;
    return ms <= 0 ? 0 : done * 1000 ~/ ms;
  }
}

/// One line of what was sent and received, kept between visits.
class SendRecord {
  final String peer;
  final bool outgoing;
  final int files;
  final int bytes;
  final bool ok;
  final int at;
  final String first;

  SendRecord(this.peer, this.outgoing, this.files, this.bytes, this.ok, this.at, this.first);

  Map<String, Object> toJson() =>
      {'peer': peer, 'out': outgoing, 'files': files, 'bytes': bytes, 'ok': ok, 'at': at, 'first': first};

  static SendRecord? fromJson(Object? j) {
    if (j is! Map) return null;
    try {
      return SendRecord(j['peer'] as String, j['out'] as bool, j['files'] as int, j['bytes'] as int,
          j['ok'] as bool, j['at'] as int, (j['first'] as String?) ?? '');
    } catch (_) {
      return null;
    }
  }
}

String _randomId(int n) {
  final r = Random.secure();
  return List.generate(n, (_) => r.nextInt(16).toRadixString(16)).join();
}

/// "song.mp3" stays; "../x" and "a/b/../c" lose what would leave the folder.
/// A folder sent as "Album/01.mp3" keeps its folder.
String safeRelative(String name) {
  final parts = name
      .replaceAll('\\', '/')
      .split('/')
      .map((p) => p.trim())
      .where((p) => p.isNotEmpty && p != '.' && p != '..')
      .map((p) => p.replaceAll(RegExp(r'[\x00-\x1f:*?"<>|]'), '_'))
      .toList();
  if (parts.isEmpty) return 'file';
  return parts.join('/');
}

/// A free name in [dir]: "photo.jpg", then "photo (1).jpg".
String freePath(String dir, String relative) {
  var path = '$dir/$relative';
  if (!File(path).existsSync()) return path;
  final slash = relative.lastIndexOf('/');
  final folder = slash < 0 ? '' : relative.substring(0, slash + 1);
  final name = slash < 0 ? relative : relative.substring(slash + 1);
  final dot = name.lastIndexOf('.');
  final stem = dot > 0 ? name.substring(0, dot) : name;
  final ext = dot > 0 ? name.substring(dot) : '';
  for (var i = 1;; i++) {
    path = '$dir/$folder$stem ($i)$ext';
    if (!File(path).existsSync()) return path;
  }
}

String mimeOf(String name) {
  final ext = name.contains('.') ? name.split('.').last.toLowerCase() : '';
  const map = {
    'jpg': 'image/jpeg', 'jpeg': 'image/jpeg', 'png': 'image/png', 'gif': 'image/gif',
    'webp': 'image/webp', 'heic': 'image/heic', 'mp4': 'video/mp4', 'mkv': 'video/x-matroska',
    'webm': 'video/webm', 'mov': 'video/quicktime', 'mp3': 'audio/mpeg', 'm4a': 'audio/mp4',
    'flac': 'audio/flac', 'ogg': 'audio/ogg', 'wav': 'audio/wav', 'pdf': 'application/pdf',
    'txt': 'text/plain', 'apk': 'application/vnd.android.package-archive', 'zip': 'application/zip',
  };
  return map[ext] ?? 'application/octet-stream';
}

class _Incoming {
  final String id;
  final NearbyTransfer transfer;

  /// fileId -> (token, file name, size)
  final Map<String, (String, String, int)> files;
  final Set<String> finished = {};
  _Incoming(this.id, this.transfer, this.files);
}

class NearbySend {
  /// Where received files go.
  final String saveDir;

  /// Asks the person whether to take what [from] wants to send.
  final Future<bool> Function(NearbyDevice from, List<String> names, int bytes) ask;

  NearbySend({required this.saveDir, required this.ask});

  final ValueNotifier<List<NearbyDevice>> devices = ValueNotifier(const []);
  final ValueNotifier<List<NearbyTransfer>> transfers = ValueNotifier(const []);
  final ValueNotifier<List<SendRecord>> history = ValueNotifier(const []);

  /// Bumped when it looks again: the radar's light turns for a while.
  final ValueNotifier<int> round = ValueNotifier(0);

  /// Every file that arrived, for the libraries to pick up.
  final List<String> received = [];

  String fingerprint = '';
  String alias = 'Mediora';
  int port = lsPort;
  HttpServer? _server;
  RawDatagramSocket? _udp;
  final List<Timer> _timers = [];
  _Incoming? _session;
  bool _closed = false;
  late final HttpClient _client = HttpClient()
    ..connectionTimeout = const Duration(seconds: 6)
    // Devices on the Wi-Fi use certificates they made themselves; the
    // protocol knows them by the fingerprint, not by an authority.
    ..badCertificateCallback = (cert, host, port) => true;

  Map<String, Object> me({bool? announce}) => {
        'alias': alias,
        'version': '2.1',
        'deviceModel': 'Mediora',
        'deviceType': 'mobile',
        'fingerprint': fingerprint,
        'port': port,
        'protocol': 'http',
        'download': false,
        if (announce != null) 'announce': announce,
      };

  Future<File> _store(String name) async {
    final dir = await getApplicationSupportDirectory();
    return File('${dir.path}/$name');
  }

  /// A name and fingerprint that stay the same on this phone.
  Future<void> _identity() async {
    try {
      final f = await _store('send_identity.json');
      if (await f.exists()) {
        final j = jsonDecode(await f.readAsString());
        if (j is Map && j['fp'] is String && j['alias'] is String) {
          fingerprint = j['fp'] as String;
          alias = j['alias'] as String;
          return;
        }
      }
      fingerprint = _randomId(32);
      alias = 'Mediora ${fingerprint.substring(0, 4).toUpperCase()}';
      await f.writeAsString(jsonEncode({'fp': fingerprint, 'alias': alias}));
    } catch (_) {
      fingerprint = fingerprint.isEmpty ? _randomId(32) : fingerprint;
    }
  }

  Future<void> rename(String name) async {
    final clean = name.trim();
    if (clean.isEmpty) return;
    alias = clean.length > 40 ? clean.substring(0, 40) : clean;
    try {
      final f = await _store('send_identity.json');
      await f.writeAsString(jsonEncode({'fp': fingerprint, 'alias': alias}));
    } catch (_) {}
    look();
  }

  Future<void> _loadHistory() async {
    try {
      final f = await _store('send_history.json');
      if (!await f.exists()) return;
      final list = jsonDecode(await f.readAsString());
      if (list is List) {
        history.value = list.map(SendRecord.fromJson).whereType<SendRecord>().toList();
      }
    } catch (_) {}
  }

  Future<void> _remember(NearbyTransfer t) async {
    final r = SendRecord(t.peer.alias, t.outgoing, t.names.length, t.total,
        t.state == SendState.done, DateTime.now().millisecondsSinceEpoch, t.names.isEmpty ? '' : t.names.first);
    final list = [r, ...history.value];
    history.value = list.length > 40 ? list.sublist(0, 40) : list;
    try {
      final f = await _store('send_history.json');
      await f.writeAsString(jsonEncode([for (final h in history.value) h.toJson()]));
    } catch (_) {}
  }

  Future<void> clearHistory() async {
    history.value = const [];
    try {
      final f = await _store('send_history.json');
      if (await f.exists()) await f.delete();
    } catch (_) {}
  }

  Future<void> start() async {
    await _identity();
    await _loadHistory();
    for (final p in [lsPort, 0]) {
      try {
        _server = await HttpServer.bind(InternetAddress.anyIPv4, p);
        break;
      } catch (_) {}
    }
    final server = _server;
    if (server == null) throw StateError('no port');
    port = server.port;
    server.listen((r) => _handle(r).catchError((Object _) {
          try {
            r.response.statusCode = HttpStatus.internalServerError;
            r.response.close();
          } catch (_) {}
        }));
    try {
      await _multicast.invokeMethod('hold');
    } catch (_) {}
    try {
      _udp = await RawDatagramSocket.bind(InternetAddress.anyIPv4, lsPort, reuseAddress: true);
    } catch (_) {
      // Another app holds the port: this phone still announces itself.
      _udp = await RawDatagramSocket.bind(InternetAddress.anyIPv4, 0);
    }
    final udp = _udp!;
    final group = InternetAddress(lsGroup);
    var joined = false;
    try {
      for (final i in await NetworkInterface.list(type: InternetAddressType.IPv4)) {
        try {
          udp.joinMulticast(group, i);
          joined = true;
        } catch (_) {}
      }
    } catch (_) {}
    if (!joined) {
      try {
        udp.joinMulticast(group);
      } catch (_) {}
    }
    udp.listen((event) {
      if (event != RawSocketEvent.read) return;
      final d = udp.receive();
      if (d == null) return;
      try {
        final json = jsonDecode(utf8.decode(d.data));
        final device = _seen(json, d.address.address);
        if (device != null && json is Map && (json['announce'] == true || json['announcement'] == true)) {
          _answer(device);
        }
      } catch (_) {}
    });
    look();
  }

  /// Says "here I am" and asks everyone to answer; the radar turns a while.
  void look() {
    if (_closed) return;
    round.value++;
    for (final t in _timers) {
      t.cancel();
    }
    _timers.clear();
    // Those not heard from for a while are gone.
    final cut = DateTime.now().subtract(const Duration(minutes: 3));
    devices.value = devices.value.where((d) => d.seen.isAfter(cut)).toList();
    for (final ms in [0, 600, 2000, 6000]) {
      _timers.add(Timer(Duration(milliseconds: ms), _announce));
    }
  }

  void _announce() {
    final udp = _udp;
    if (udp == null || _closed) return;
    try {
      udp.send(utf8.encode(jsonEncode(me(announce: true))), InternetAddress(lsGroup), lsPort);
    } catch (_) {}
  }

  /// An announcement asked for an answer: over HTTP to it, else over multicast.
  Future<void> _answer(NearbyDevice d) async {
    final (status, body) = await _post(d.url('register'), me());
    if (status == 200) {
      _seen(body, d.ip);
      return;
    }
    try {
      _udp?.send(utf8.encode(jsonEncode(me(announce: false))), InternetAddress(lsGroup), lsPort);
    } catch (_) {}
  }

  NearbyDevice? _seen(Object? json, String ip) {
    final d = NearbyDevice.fromJson(json, ip);
    if (d == null || d.fingerprint == fingerprint) return null;
    final list = [...devices.value];
    final i = list.indexWhere((x) => x.fingerprint == d.fingerprint);
    if (i >= 0) {
      list[i] = d;
    } else {
      list.add(d);
    }
    devices.value = list;
    return d;
  }

  Future<(int, Object?)> _post(Uri url, Object? body, {Duration wait = const Duration(seconds: 8)}) async {
    try {
      final req = await _client.postUrl(url).timeout(wait);
      req.headers.contentType = ContentType.json;
      if (body != null) req.write(jsonEncode(body));
      final res = await req.close().timeout(wait);
      final text = await res.transform(utf8.decoder).join().timeout(wait);
      Object? json;
      try {
        json = text.isEmpty ? null : jsonDecode(text);
      } catch (_) {}
      return (res.statusCode, json);
    } catch (_) {
      return (0, null);
    }
  }

  void _changed() {
    transfers.value = [...transfers.value];
  }

  void _add(NearbyTransfer t) {
    transfers.value = [t, ...transfers.value.where((x) => x.active)];
  }

  void _end(NearbyTransfer t, SendState state, [String? problem]) {
    if (!t.active) return;
    t.state = state;
    t.problem = problem;
    t.endedAt = DateTime.now().millisecondsSinceEpoch;
    _changed();
    _remember(t);
  }

  // ------------------------------------------------------------ sending

  /// Sends [files] to [to]. The other side is asked first; this waits for it.
  Future<NearbyTransfer> send(NearbyDevice to, List<File> files) async {
    final ids = <String, File>{};
    final dto = <String, Object>{};
    var total = 0;
    for (final f in files) {
      final id = _randomId(10);
      final size = await f.length();
      final name = f.path.split('/').last;
      ids[id] = f;
      total += size;
      dto[id] = {'id': id, 'fileName': name, 'size': size, 'fileType': mimeOf(name)};
    }
    final t = NearbyTransfer(to, true, [for (final f in files) f.path.split('/').last], total);
    _add(t);
    // The other side asks its person: that may take a while.
    final (status, body) =
        await _post(to.url('prepare-upload'), {'info': me(), 'files': dto}, wait: const Duration(minutes: 2));
    if (t._cancel) return t;
    switch (status) {
      case 200:
        break;
      case 204:
        t.done = total;
        _end(t, SendState.done);
        return t;
      case 403:
        _end(t, SendState.declined);
        return t;
      case 409:
        _end(t, SendState.busy);
        return t;
      default:
        _end(t, SendState.failed, status == 0 ? 'No answer' : 'It answered $status');
        return t;
    }
    final session = body is Map ? body['sessionId'] as String? : null;
    final tokens = body is Map && body['files'] is Map ? body['files'] as Map : const {};
    t.sessionId = session;
    t.state = SendState.running;
    _changed();
    for (final entry in ids.entries) {
      final token = tokens[entry.key];
      if (token is! String) {
        // The other side already has it.
        t.done += await entry.value.length();
        continue;
      }
      final ok = await _upload(t, entry.key, token, entry.value);
      if (!ok) {
        if (t._cancel) return t;
        _end(t, SendState.failed, 'The connection broke');
        return t;
      }
    }
    _end(t, SendState.done);
    return t;
  }

  Future<bool> _upload(NearbyTransfer t, String id, String token, File f) async {
    try {
      final req = await _client.postUrl(t.peer.url('upload', {
        'sessionId': t.sessionId ?? '',
        'fileId': id,
        'token': token,
      }));
      final size = await f.length();
      req.contentLength = size;
      req.headers.contentType = ContentType.binary;
      var last = DateTime.now();
      await for (final chunk in f.openRead()) {
        if (t._cancel) {
          req.abort();
          return false;
        }
        req.add(chunk);
        t.done += chunk.length;
        final now = DateTime.now();
        if (now.difference(last).inMilliseconds > 200) {
          last = now;
          _changed();
        }
      }
      final res = await req.close();
      await res.drain<void>();
      return res.statusCode == 200;
    } catch (_) {
      return false;
    }
  }

  Future<void> cancel(NearbyTransfer t) async {
    if (!t.active) return;
    t._cancel = true;
    if (t.outgoing) {
      if (t.sessionId != null) {
        _post(t.peer.url('cancel', {'sessionId': t.sessionId!}), null, wait: const Duration(seconds: 3));
      }
    } else if (_session?.transfer == t) {
      _session = null;
    }
    _end(t, SendState.cancelled);
  }

  // ------------------------------------------------------------ receiving

  Future<void> _handle(HttpRequest r) async {
    final path = r.uri.path;
    final ip = r.connectionInfo?.remoteAddress.address ?? '';
    Future<void> json(int status, Object? body) async {
      r.response.statusCode = status;
      if (body != null) {
        r.response.headers.contentType = ContentType.json;
        r.response.write(jsonEncode(body));
      }
      await r.response.close();
    }

    if (path.endsWith('/register') && r.method == 'POST') {
      final body = await _readJson(r);
      _seen(body, ip);
      return json(200, me());
    }
    if (path.endsWith('/info') && r.method == 'GET') return json(200, me());
    if (path == '$lsApi/prepare-upload' && r.method == 'POST') return _prepare(r, ip, json);
    if (path == '$lsApi/upload' && r.method == 'POST') return _receive(r, json);
    if (path == '$lsApi/cancel' && r.method == 'POST') {
      final s = _session;
      if (s != null && s.id == r.uri.queryParameters['sessionId']) {
        _session = null;
        _end(s.transfer, SendState.cancelled);
      }
      return json(200, null);
    }
    return json(404, null);
  }

  Future<Object?> _readJson(HttpRequest r) async {
    try {
      final text = await utf8.decoder.bind(r).join();
      if (text.length > 1 << 20) return null;
      return jsonDecode(text);
    } catch (_) {
      return null;
    }
  }

  Future<void> _prepare(HttpRequest r, String ip, Future<void> Function(int, Object?) json) async {
    if (_session != null) return json(409, {'message': 'Busy'});
    final body = await _readJson(r);
    if (body is! Map || body['files'] is! Map) return json(400, null);
    final from = _seen(body['info'], ip) ??
        NearbyDevice(fingerprint: 'unknown-$ip', alias: ip, ip: ip);
    final files = <String, (String, String, int)>{};
    var total = 0;
    (body['files'] as Map).forEach((k, v) {
      if (v is! Map || files.length >= 10000) return;
      final name = v['fileName'];
      final size = v['size'];
      if (name is! String || size is! int || size < 0) return;
      files[k.toString()] = (_randomId(16), safeRelative(name), size);
      total += size;
    });
    if (files.isEmpty) return json(204, null);
    final names = [for (final f in files.values) f.$2];
    final yes = await ask(from, names, total);
    if (!yes) return json(403, null);
    if (_session != null) return json(409, null);
    final t = NearbyTransfer(from, false, names, total)..state = SendState.running;
    final s = _Incoming(_randomId(16), t, files);
    _session = s;
    _add(t);
    return json(200, {
      'sessionId': s.id,
      'files': {for (final e in files.entries) e.key: e.value.$1},
    });
  }

  Future<void> _receive(HttpRequest r, Future<void> Function(int, Object?) json) async {
    final q = r.uri.queryParameters;
    final s = _session;
    final file = s?.files[q['fileId']];
    if (s == null || s.id != q['sessionId'] || file == null || file.$1 != q['token']) {
      return json(403, null);
    }
    final t = s.transfer;
    final target = freePath(saveDir, file.$2);
    final out = File(target);
    await out.parent.create(recursive: true);
    final sink = out.openWrite();
    var got = 0;
    var last = DateTime.now();
    try {
      await for (final chunk in r) {
        if (_session != s) throw StateError('cancelled');
        sink.add(chunk);
        got += chunk.length;
        t.done += chunk.length;
        final now = DateTime.now();
        if (now.difference(last).inMilliseconds > 200) {
          last = now;
          _changed();
        }
      }
      await sink.close();
    } catch (_) {
      await sink.close();
      try {
        await out.delete();
      } catch (_) {}
      t.done -= got;
      if (_session == s) _end(t, SendState.failed, 'The connection broke');
      if (_session == s) _session = null;
      return json(500, null);
    }
    received.add(target);
    s.finished.add(q['fileId']!);
    if (s.finished.length == s.files.length) {
      _session = null;
      _end(t, SendState.done);
    } else {
      _changed();
    }
    return json(200, null);
  }

  Future<void> stop() async {
    _closed = true;
    for (final t in _timers) {
      t.cancel();
    }
    for (final t in transfers.value.where((t) => t.active).toList()) {
      await cancel(t);
    }
    _udp?.close();
    _udp = null;
    await _server?.close(force: true);
    _server = null;
    _client.close(force: true);
    try {
      await _multicast.invokeMethod('release');
    } catch (_) {}
  }
}
