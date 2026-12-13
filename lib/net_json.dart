import 'dart:async';
import 'dart:convert';
import 'dart:io';

/// A network problem with a message that can be shown to the user as it is.
class NetError implements Exception {
  final String message;
  const NetError(this.message);

  @override
  String toString() => message;
}

const _agent = 'All-in-One/1.0 (Android)';

HttpClient _newClient(Duration timeout) {
  final c = HttpClient()..connectionTimeout = timeout;
  c.userAgent = _agent;
  return c;
}

/// The body of a page as text. Throws [NetError] with a readable reason.
Future<String> httpGetText(
  String url, {
  Map<String, String>? headers,
  Duration timeout = const Duration(seconds: 20),
}) async {
  final client = _newClient(timeout);
  try {
    final req = await client.getUrl(Uri.parse(url)).timeout(timeout);
    headers?.forEach((k, v) => req.headers.set(k, v));
    final res = await req.close().timeout(timeout);
    final body = await res.transform(utf8.decoder).join().timeout(timeout);
    if (res.statusCode < 200 || res.statusCode >= 300) {
      throw NetError('Server answered ${res.statusCode}');
    }
    return body;
  } on NetError {
    rethrow;
  } on SocketException {
    throw const NetError('No internet connection');
  } on TimeoutException {
    throw const NetError('The server took too long');
  } on HandshakeException {
    throw const NetError('Could not connect safely');
  } on FormatException {
    throw const NetError('The server sent something unreadable');
  } finally {
    client.close(force: true);
  }
}

/// A JSON document from the web. Throws [NetError] when it cannot be read.
Future<Object?> httpGetJson(
  String url, {
  Map<String, String>? headers,
  Duration timeout = const Duration(seconds: 20),
}) async {
  final text = await httpGetText(url, headers: headers, timeout: timeout);
  try {
    return jsonDecode(text);
  } on FormatException {
    throw const NetError('The server sent something unreadable');
  }
}

/// Downloads [url] into [dest]. [onProgress] gets the bytes so far and the
/// total when the server says it.
Future<int> httpDownload(
  String url,
  File dest, {
  void Function(int got, int total)? onProgress,
  Duration timeout = const Duration(seconds: 30),
}) async {
  final client = _newClient(timeout);
  IOSink? sink;
  try {
    final req = await client.getUrl(Uri.parse(url)).timeout(timeout);
    final res = await req.close().timeout(timeout);
    if (res.statusCode < 200 || res.statusCode >= 300) {
      throw NetError('Server answered ${res.statusCode}');
    }
    final total = res.contentLength;
    await dest.parent.create(recursive: true);
    final out = dest.openWrite();
    sink = out;
    var got = 0;
    await for (final chunk in res.timeout(timeout)) {
      got += chunk.length;
      out.add(chunk);
      onProgress?.call(got, total);
    }
    await out.flush();
    await out.close();
    sink = null;
    return got;
  } on NetError {
    rethrow;
  } on SocketException {
    throw const NetError('No internet connection');
  } on TimeoutException {
    throw const NetError('The download took too long');
  } finally {
    try {
      await sink?.close();
    } catch (_) {}
    client.close(force: true);
  }
}

/// The bytes of a file on the web (a cover picture).
Future<List<int>> httpGetBytes(
  String url, {
  Duration timeout = const Duration(seconds: 20),
}) async {
  final client = _newClient(timeout);
  try {
    final req = await client.getUrl(Uri.parse(url)).timeout(timeout);
    final res = await req.close().timeout(timeout);
    if (res.statusCode < 200 || res.statusCode >= 300) {
      throw NetError('Server answered ${res.statusCode}');
    }
    final bytes = <int>[];
    await for (final chunk in res.timeout(timeout)) {
      bytes.addAll(chunk);
    }
    return bytes;
  } on NetError {
    rethrow;
  } on SocketException {
    throw const NetError('No internet connection');
  } on TimeoutException {
    throw const NetError('The server took too long');
  } finally {
    client.close(force: true);
  }
}

/// Follows a stream's redirects and returns the address it finally lands on.
/// Android's player refuses a redirect that changes http to https, and some
/// stations hand out a fresh token on the way, so the address is worked out
/// here first. The original address comes back when this cannot be done.
Future<String> resolveStreamUrl(
  String url, {
  Duration timeout = const Duration(seconds: 8),
}) async {
  final client = _newClient(timeout);
  try {
    final req = await client.getUrl(Uri.parse(url)).timeout(timeout);
    // A range of one byte keeps the station from sending audio we throw away.
    req.headers.set(HttpHeaders.rangeHeader, 'bytes=0-0');
    final res = await req.close().timeout(timeout);
    final hops = res.redirects;
    final finalUrl = hops.isEmpty ? url : hops.last.location.toString();
    try {
      await res.drain<void>().timeout(const Duration(seconds: 1));
    } catch (_) {
      // A live stream never ends; the connection is dropped below.
    }
    return finalUrl;
  } catch (_) {
    return url;
  } finally {
    client.close(force: true);
  }
}
