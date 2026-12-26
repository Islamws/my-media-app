import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:math';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:wakelock_plus/wakelock_plus.dart';

import 'library.dart';
import 'photos_model.dart';
import 'diagnostics.dart';
import 'video_page.dart';
import 'app_language.dart' show tr;

/// Wi-Fi transfer: while this screen is open the phone serves a small web
/// page on the home network. A computer on the same Wi-Fi opens the address,
/// types the four-digit code, and can browse the phone's storage, download
/// files and drop new ones in. Nothing goes through the internet.
class WifiTransferServer {
  /// The folder the computer sees; nothing above it can be reached.
  final String root;

  /// The code typed on the computer. A new one every time the server starts.
  final String code;

  WifiTransferServer({required this.root, String? code})
      : code = code ?? (Random.secure().nextInt(9000) + 1000).toString();

  HttpServer? _server;
  final String _session = List.generate(
      24, (_) => Random.secure().nextInt(16).toRadixString(16)).join();
  int _wrongCodes = 0;

  /// After this many wrong codes the server stops letting anyone in; starting
  /// it again gives a new code.
  static const maxWrongCodes = 10;

  /// What happened, newest last, for the screen to show.
  final ValueNotifier<List<String>> log = ValueNotifier(const []);

  /// Every file the computer sent, so the libraries can pick them up.
  final List<String> received = [];

  int? get port => _server?.port;
  bool get running => _server != null;

  Future<int> start({List<int> ports = const [8080, 8181, 8888, 0], InternetAddress? address}) async {
    Object? last;
    for (final p in ports) {
      try {
        _server = await HttpServer.bind(address ?? InternetAddress.anyIPv4, p);
        break;
      } catch (e) {
        last = e;
      }
    }
    final server = _server;
    if (server == null) throw last ?? StateError('no port');
    server.listen((r) => _handle(r).catchError((Object _) {
          try {
            r.response.statusCode = HttpStatus.internalServerError;
            r.response.close();
          } catch (_) {}
        }));
    return server.port;
  }

  Future<void> stop() async {
    await _server?.close(force: true);
    _server = null;
  }

  void _note(String line) {
    final list = [...log.value, line];
    log.value = list.length > 200 ? list.sublist(list.length - 200) : list;
  }

  bool _signedIn(HttpRequest r) {
    if (_wrongCodes >= maxWrongCodes) return false;
    return r.cookies.any((c) => c.name == 'mk' && c.value == _session);
  }

  /// Turns a path from the page into a real one, or null when it would leave
  /// [root] or touch a hidden name.
  String? resolve(String? path) {
    final rel = (path ?? '').replaceAll('\\', '/');
    final parts = rel.split('/').where((s) => s.isNotEmpty).toList();
    if (parts.any((s) => s == '..' || s == '.' || s.startsWith('.'))) return null;
    return parts.isEmpty ? root : '$root/${parts.join('/')}';
  }

  String _relative(String full) => full == root ? '' : full.substring(root.length + 1);

  Future<void> _handle(HttpRequest r) async {
    final res = r.response;
    res.headers.set('Cache-Control', 'no-store');
    res.headers.set('X-Content-Type-Options', 'nosniff');
    final path = r.uri.path;

    if (path == '/login' && r.method == 'POST') {
      final body = await utf8.decodeStream(r);
      final typed = Uri.splitQueryString(body)['code']?.trim();
      if (_wrongCodes < maxWrongCodes && typed == code) {
        _wrongCodes = 0;
        res.cookies.add(Cookie('mk', _session)
          ..httpOnly = true
          ..path = '/');
        _note('A computer connected (${r.connectionInfo?.remoteAddress.address ?? '?'})');
        res.statusCode = HttpStatus.seeOther;
        res.headers.set('Location', '/');
      } else {
        _wrongCodes++;
        res.statusCode = HttpStatus.ok;
        res.headers.contentType = ContentType.html;
        res.write(_loginPage(_wrongCodes >= maxWrongCodes
            ? 'Too many wrong codes. Start Wi-Fi transfer again on the phone.'
            : 'Wrong code, try again.'));
      }
      return res.close();
    }

    if (!_signedIn(r)) {
      if (path.startsWith('/api/')) {
        res.statusCode = HttpStatus.unauthorized;
        return res.close();
      }
      res.headers.contentType = ContentType.html;
      res.write(_loginPage(null));
      return res.close();
    }

    switch (path) {
      case '/':
        res.headers.contentType = ContentType.html;
        res.write(_appPage);
        return res.close();
      case '/api/list':
        final dir = resolve(r.uri.queryParameters['path']);
        if (dir == null || !Directory(dir).existsSync()) {
          res.statusCode = HttpStatus.notFound;
          return res.close();
        }
        final entries = <Map<String, Object>>[];
        await for (final e in Directory(dir).list(followLinks: false)) {
          final name = e.path.substring(e.path.lastIndexOf('/') + 1);
          if (name.startsWith('.')) continue;
          try {
            final st = e.statSync();
            final isDir = st.type == FileSystemEntityType.directory;
            if (!isDir && st.type != FileSystemEntityType.file) continue;
            entries.add({
              'name': name,
              'dir': isDir,
              'size': isDir ? 0 : st.size,
              'modified': st.modified.millisecondsSinceEpoch,
            });
          } catch (_) {}
        }
        entries.sort((a, b) {
          if (a['dir'] != b['dir']) return a['dir'] == true ? -1 : 1;
          return (a['name'] as String).toLowerCase().compareTo((b['name'] as String).toLowerCase());
        });
        res.headers.contentType = ContentType.json;
        res.write(jsonEncode({'path': _relative(dir), 'entries': entries}));
        return res.close();
      case '/api/file':
        final file = resolve(r.uri.queryParameters['path']);
        if (file == null || file == root || !File(file).existsSync()) {
          res.statusCode = HttpStatus.notFound;
          return res.close();
        }
        final f = File(file);
        final name = file.substring(file.lastIndexOf('/') + 1);
        res.headers.contentType = ContentType.binary;
        res.headers.contentLength = f.lengthSync();
        final plain = name.replaceAll(RegExp(r'[^\x20-\x7E]|["\\]'), '_');
        res.headers.set('Content-Disposition',
            'attachment; filename="$plain"; filename*=UTF-8\'\'${Uri.encodeComponent(name)}');
        await res.addStream(f.openRead());
        _note('Sent $name');
        return res.close();
      case '/api/upload':
        if (r.method != 'POST') break;
        final dir = resolve(r.uri.queryParameters['dir']);
        final name = (r.uri.queryParameters['name'] ?? '').replaceAll(RegExp(r'[\\/:*?"<>|]'), '_').trim();
        if (dir == null || name.isEmpty || name.startsWith('.') || !Directory(dir).existsSync()) {
          res.statusCode = HttpStatus.badRequest;
          return res.close();
        }
        final target = _freeName(dir, name);
        final part = File('$target.part');
        final sink = part.openWrite();
        try {
          await sink.addStream(r);
          await sink.close();
          await part.rename(target);
        } catch (e) {
          try {
            await sink.close();
          } catch (_) {}
          if (part.existsSync()) part.deleteSync();
          rethrow;
        }
        received.add(target);
        _note('Received ${target.substring(target.lastIndexOf('/') + 1)}');
        res.headers.contentType = ContentType.json;
        res.write(jsonEncode({'name': target.substring(target.lastIndexOf('/') + 1)}));
        return res.close();
      case '/api/mkdir':
        if (r.method != 'POST') break;
        final parent = resolve(r.uri.queryParameters['dir']);
        final name = (r.uri.queryParameters['name'] ?? '').replaceAll(RegExp(r'[\\/:*?"<>|]'), '_').trim();
        if (parent == null || name.isEmpty || name.startsWith('.')) {
          res.statusCode = HttpStatus.badRequest;
          return res.close();
        }
        Directory('$parent/$name').createSync();
        _note('New folder $name');
        return res.close();
    }
    res.statusCode = HttpStatus.notFound;
    return res.close();
  }

  /// "song.mp3", or "song (1).mp3" when that is taken: nothing is overwritten.
  static String _freeName(String dir, String name) {
    var candidate = '$dir/$name';
    if (!File(candidate).existsSync() && !Directory(candidate).existsSync()) return candidate;
    final dot = name.lastIndexOf('.');
    final base = dot > 0 ? name.substring(0, dot) : name;
    final ext = dot > 0 ? name.substring(dot) : '';
    for (var i = 1;; i++) {
      candidate = '$dir/$base ($i)$ext';
      if (!File(candidate).existsSync() && !Directory(candidate).existsSync()) return candidate;
    }
  }

  static String _loginPage(String? error) => '''<!doctype html>
<html><head><meta charset="utf-8"><meta name="viewport" content="width=device-width,initial-scale=1">
<title>Mediora</title><style>$_css
.box{max-width:340px;margin:12vh auto;padding:32px;background:#fff;border-radius:18px;box-shadow:0 8px 30px #0001;text-align:center}
input{font-size:32px;letter-spacing:12px;text-align:center;width:180px;padding:10px;border:1px solid #ccc;border-radius:12px;margin:18px 0}
.err{color:#c0392b;margin-top:6px}</style></head>
<body><form class="box" method="post" action="/login">
<h2>Mediora</h2><p class="muted">Type the code shown on your phone.</p>
<input name="code" inputmode="numeric" maxlength="4" autofocus autocomplete="off"><br>
<button class="btn">Open</button>
${error == null ? '' : '<div class="err">${const HtmlEscape().convert(error)}</div>'}
</form></body></html>''';

  static const _css = '''
*{box-sizing:border-box}body{margin:0;font:15px system-ui,-apple-system,Segoe UI,Roboto,sans-serif;background:#f4f4f5;color:#18181b}
.muted{color:#71717a}.btn{background:#18181b;color:#fff;border:0;border-radius:10px;padding:10px 18px;font-size:15px;cursor:pointer}
.btn.light{background:#e4e4e7;color:#18181b}''';

  static const _appPage = '''<!doctype html>
<html><head><meta charset="utf-8"><meta name="viewport" content="width=device-width,initial-scale=1">
<title>Mediora · Wi-Fi transfer</title><style>$_css
header{position:sticky;top:0;background:#fff;border-bottom:1px solid #e4e4e7;padding:14px 22px;display:flex;gap:12px;align-items:center;flex-wrap:wrap;z-index:2}
h1{font-size:18px;margin:0 12px 0 0}#crumbs a{color:#18181b;text-decoration:none;cursor:pointer}#crumbs span{color:#a1a1aa;margin:0 6px}
.grow{flex:1}main{max-width:1000px;margin:18px auto;padding:0 16px}
table{width:100%;border-collapse:collapse;background:#fff;border-radius:14px;overflow:hidden;box-shadow:0 2px 10px #0000000a}
td{padding:11px 14px;border-bottom:1px solid #f1f1f2}tr:last-child td{border:0}tr:hover td{background:#fafafa}
td.n{cursor:pointer;word-break:break-all}td.s,td.d{color:#71717a;white-space:nowrap;width:1%}a.dl{color:#18181b}
.ic{display:inline-block;width:26px}#drop{position:fixed;inset:0;background:#18181bcc;color:#fff;font-size:28px;display:none;align-items:center;justify-content:center;z-index:5}
#bar{position:fixed;left:0;right:0;bottom:0;background:#18181b;color:#fff;padding:12px 22px;display:none}
#bar .p{height:4px;background:#ffffff33;border-radius:2px;margin-top:8px}#bar .p div{height:4px;background:#fff;border-radius:2px;width:0}
</style></head><body>
<header><h1>Mediora</h1><div id="crumbs" class="grow"></div>
<button class="btn light" onclick="newFolder()">New folder</button>
<label class="btn">Upload files<input id="pick" type="file" multiple hidden></label></header>
<main><table id="list"></table><p class="muted" style="text-align:center">Drop files anywhere on this page to send them to this folder.</p></main>
<div id="drop">Drop to send to the phone</div><div id="bar"><span id="what"></span><div class="p"><div id="pv"></div></div></div>
<script>
let cur='';
const esc=s=>s.replace(/[&<>"']/g,c=>({'&':'&amp;','<':'&lt;','>':'&gt;','"':'&quot;',"'":'&#39;'}[c]));
const size=n=>n<1024?n+' B':n<1048576?(n/1024).toFixed(0)+' KB':n<1073741824?(n/1048576).toFixed(1)+' MB':(n/1073741824).toFixed(2)+' GB';
const icon=(d,n)=>d?'📁':/\\.(mp3|m4a|flac|wav|ogg|opus|aac)\$/i.test(n)?'🎵':/\\.(mp4|mkv|webm|avi|mov|3gp)\$/i.test(n)?'🎬':/\\.(jpe?g|png|gif|webp|heic|bmp)\$/i.test(n)?'🖼️':/\\.(pdf|docx?|xlsx?|pptx?|txt)\$/i.test(n)?'📄':/\\.apk\$/i.test(n)?'📦':'📎';
const join=(a,b)=>a?a+'/'+b:b;
async function go(p){
  const r=await fetch('/api/list?path='+encodeURIComponent(p));
  if(r.status==401){location.reload();return}
  if(!r.ok){alert('This folder cannot be opened.');return}
  const j=await r.json();cur=j.path;history.replaceState(null,'','#'+encodeURIComponent(cur));
  const parts=cur?cur.split('/'):[];let html='<a onclick="go(\\'\\')">Phone</a>',acc='';
  for(const s of parts){acc=join(acc,s);html+='<span>›</span><a data-p="'+esc(acc)+'" onclick="go(this.dataset.p)">'+'<bdi>'+esc(s)+'</bdi></a>'}
  document.getElementById('crumbs').innerHTML=html;
  let rows='';
  if(cur)rows+='<tr><td class="n" data-p="'+esc(parts.slice(0,-1).join('/'))+'" onclick="go(this.dataset.p)"><span class="ic">⬆️</span>..</td><td></td><td></td></tr>';
  for(const e of j.entries){const p=join(cur,e.name);
    if(e.dir)rows+='<tr><td class="n" data-p="'+esc(p)+'" onclick="go(this.dataset.p)"><span class="ic">📁</span>'+'<bdi>'+esc(e.name)+'</bdi>'+'</td><td class="s"></td><td class="d">'+new Date(e.modified).toLocaleDateString()+'</td></tr>';
    else rows+='<tr><td class="n"><span class="ic">'+icon(false,e.name)+'</span><a class="dl" download="'+esc(e.name)+'" href="/api/file?path='+encodeURIComponent(p)+'">'+'<bdi>'+esc(e.name)+'</bdi>'+'</a></td><td class="s">'+size(e.size)+'</td><td class="d">'+new Date(e.modified).toLocaleDateString()+'</td></tr>'}
  if(!j.entries.length)rows+='<tr><td class="muted" colspan="3">Empty folder</td></tr>';
  document.getElementById('list').innerHTML=rows;
}
function send(files){
  files=[...files];if(!files.length)return;
  const bar=document.getElementById('bar'),what=document.getElementById('what'),pv=document.getElementById('pv');
  bar.style.display='block';let i=0;
  const next=()=>{if(i>=files.length){what.textContent='Done: '+files.length+' file(s) sent';setTimeout(()=>bar.style.display='none',2500);go(cur);return}
    const f=files[i++];const x=new XMLHttpRequest();
    x.open('POST','/api/upload?dir='+encodeURIComponent(cur)+'&name='+encodeURIComponent(f.name));
    x.upload.onprogress=e=>{pv.style.width=(e.loaded/e.total*100)+'%';what.textContent='Sending '+f.name+' ('+i+'/'+files.length+')'};
    x.onload=next;x.onerror=()=>{what.textContent='Could not send '+f.name};x.send(f)};
  next();
}
function newFolder(){const n=prompt('Folder name');if(!n)return;
  fetch('/api/mkdir?dir='+encodeURIComponent(cur)+'&name='+encodeURIComponent(n),{method:'POST'}).then(()=>go(cur))}
document.getElementById('pick').onchange=e=>{send(e.target.files);e.target.value=''};
const drop=document.getElementById('drop');let depth=0;
addEventListener('dragenter',e=>{e.preventDefault();depth++;drop.style.display='flex'});
addEventListener('dragleave',()=>{if(--depth<=0){depth=0;drop.style.display='none'}});
addEventListener('dragover',e=>e.preventDefault());
addEventListener('drop',e=>{e.preventDefault();depth=0;drop.style.display='none';send(e.dataTransfer.files)});
go(decodeURIComponent(location.hash.slice(1)));
</script></body></html>''';
}

/// The phone's address on the Wi-Fi, such as 192.168.1.5, or null when it is
/// not on a network a computer can reach.
Future<String?> wifiAddress() async {
  try {
    final list = await NetworkInterface.list(type: InternetAddressType.IPv4);
    String? fallback;
    for (final i in list) {
      for (final a in i.addresses) {
        final ip = a.address;
        final local = ip.startsWith('192.168.') ||
            ip.startsWith('10.') ||
            RegExp(r'^172\.(1[6-9]|2\d|3[01])\.').hasMatch(ip);
        if (!local) continue;
        // wlan is the Wi-Fi; ap/swlan is the phone's own hotspot.
        if (i.name.startsWith('wlan')) return ip;
        fallback ??= ip;
      }
    }
    return fallback;
  } catch (_) {
    return null;
  }
}

Future<void> openWifiTransfer(BuildContext context) =>
    Navigator.of(context).push(MaterialPageRoute(builder: (_) => const WifiTransferPage()));

class WifiTransferPage extends StatefulWidget {
  /// The folder shared; the phone's storage unless a test gives another.
  final String root;
  const WifiTransferPage({super.key, this.root = '/storage/emulated/0'});

  @override
  State<WifiTransferPage> createState() => _WifiTransferPageState();
}

class _WifiTransferPageState extends State<WifiTransferPage> {
  WifiTransferServer? _server;
  String? _address;
  String? _error;
  bool _starting = true;

  @override
  void initState() {
    super.initState();
    _start();
  }

  Future<void> _start() async {
    setState(() {
      _starting = true;
      _error = null;
    });
    final ip = await wifiAddress();
    if (!mounted) return;
    if (ip == null) {
      setState(() {
        _starting = false;
        _error = 'Connect the phone to Wi-Fi (or turn on its hotspot), then try again.';
      });
      return;
    }
    final server = WifiTransferServer(root: widget.root);
    try {
      final port = await server.start();
      if (!mounted) {
        await server.stop();
        return;
      }
      try {
        await WakelockPlus.enable();
      } catch (_) {}
      setState(() {
        _server = server;
        _address = 'http://$ip:$port';
        _starting = false;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _starting = false;
        _error = 'Could not start: $e';
      });
    }
  }

  @override
  void dispose() {
    final server = _server;
    if (server != null) {
      server.stop();
      if (server.received.isNotEmpty) {
        // Songs, photos and videos sent from the computer show up at once.
        musicLibrary.refreshFiles([for (final p in server.received) (p, null)]);
        photoLibrary.scan();
        videoLibrary.scan();
      }
    }
    try {
      WakelockPlus.disable();
    } catch (_) {}
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final text = Theme.of(context).textTheme;
    final server = _server;
    return Scaffold(
      appBar: AppBar(
        title: Text(tr('Wi-Fi transfer')),
        actions: const [ReportAction()],
      ),
      body: _starting
          ? const Center(child: CircularProgressIndicator())
          : server == null
              ? Center(
                  child: Padding(
                    padding: const EdgeInsets.all(32),
                    child: Column(mainAxisSize: MainAxisSize.min, children: [
                      Icon(Icons.wifi_off, size: 56, color: scheme.onSurfaceVariant),
                      const SizedBox(height: 16),
                      Text(_error ?? '', textAlign: TextAlign.center),
                      const SizedBox(height: 16),
                      FilledButton(onPressed: _start, child: Text(tr('Try again'))),
                    ]),
                  ),
                )
              : ListView(
                  padding: const EdgeInsets.fromLTRB(20, 24, 20, 32),
                  children: [
                    Icon(Icons.wifi_tethering, size: 48, color: scheme.primary),
                    const SizedBox(height: 12),
                    Text(tr('On your computer, open this in the browser'),
                        textAlign: TextAlign.center, style: text.bodyLarge),
                    const SizedBox(height: 12),
                    InkWell(
                      borderRadius: BorderRadius.circular(16),
                      onTap: () {
                        Clipboard.setData(ClipboardData(text: _address!));
                        ScaffoldMessenger.of(context).showSnackBar(
                            SnackBar(content: Text(tr('Address copied'))));
                      },
                      child: Container(
                        padding: const EdgeInsets.symmetric(vertical: 18, horizontal: 12),
                        decoration: BoxDecoration(
                          color: scheme.surfaceContainerHighest,
                          borderRadius: BorderRadius.circular(16),
                        ),
                        child: SelectableText(_address!,
                            textAlign: TextAlign.center,
                            style: text.headlineSmall?.copyWith(fontWeight: FontWeight.w600)),
                      ),
                    ),
                    const SizedBox(height: 20),
                    Text(tr('Code'), textAlign: TextAlign.center, style: text.bodyMedium),
                    const SizedBox(height: 4),
                    Text(server.code,
                        key: const Key('wifi-code'),
                        textAlign: TextAlign.center,
                        style: text.displayMedium?.copyWith(
                            fontWeight: FontWeight.w700, letterSpacing: 10)),
                    const SizedBox(height: 16),
                    Text(tr('The computer must be on the same Wi-Fi. Keep this screen open while you '
                        'send or download; leaving it stops the transfer.'),
                        textAlign: TextAlign.center,
                        style: text.bodySmall?.copyWith(color: scheme.onSurfaceVariant)),
                    const SizedBox(height: 24),
                    ValueListenableBuilder<List<String>>(
                      valueListenable: server.log,
                      builder: (context, lines, _) => Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          if (lines.isNotEmpty) Text(tr('Activity'), style: text.titleSmall),
                          for (final l in lines.reversed.take(50))
                            ListTile(
                              dense: true,
                              contentPadding: EdgeInsets.zero,
                              leading: Icon(
                                  l.startsWith('Received')
                                      ? Icons.download_done
                                      : l.startsWith('Sent')
                                          ? Icons.upload
                                          : Icons.computer,
                                  size: 20),
                              title: Text(tr(l)),
                            ),
                        ],
                      ),
                    ),
                    const SizedBox(height: 12),
                    OutlinedButton.icon(
                      onPressed: () => Navigator.of(context).maybePop(),
                      icon: const Icon(Icons.stop_circle_outlined),
                      label: Text(tr('Stop')),
                    ),
                  ],
                ),
    );
  }
}
