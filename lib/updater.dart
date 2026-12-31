import 'dart:convert';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:package_info_plus/package_info_plus.dart';
import 'package:path_provider/path_provider.dart';

import 'glass_sheet.dart';
import 'app_language.dart' show tr;

/// A release published on Mediora's GitHub `apk` release tag.
class MedioraRelease {
  final int build;
  final String url;

  const MedioraRelease({required this.build, required this.url});

  /// The same rule CI uses in "Set the release version" (build.yml); a test
  /// reads the workflow so the two cannot drift apart.
  String get versionLabel => build >= 300 ? '2.0.0' : '1.0.0';
}

/// Checks GitHub releases for a newer Mediora build and hands the verified APK
/// to Android's package installer via the native `allinone/updater` channel.
class AppUpdater {
  static const releaseApiUrl =
      'https://api.github.com/repos/Islamws/my-media-app/releases/tags/apk';
  static const _channel = MethodChannel('allinone/updater');
  static const every = Duration(hours: 12);

  static final RegExp _namedAsset = RegExp(r'^[Mm]ediora-(\d+)\.(apk|zip)$');

  /// Picks the highest numbered build from a GitHub release JSON response.
  ///
  /// Ignores legacy `All-in-One.apk` names and prefers the matching
  /// `Mediora-<build>.apk` URL, falling back to `Mediora.apk` if only the
  /// numbered zip asset appeared.
  static MedioraRelease? parseReleaseJson(String rawJson) {
    try {
      final decoded = jsonDecode(rawJson);
      if (decoded is! Map<String, dynamic>) return null;
      final assets = decoded['assets'];
      if (assets is! List) return null;

      var bestBuild = -1;
      String? bestApkUrl;
      String? plainApkUrl;

      for (final item in assets) {
        if (item is! Map) continue;
        final name = item['name'];
        final url = item['browser_download_url'];
        if (name is! String || url is! String || url.isEmpty) continue;
        if (!url.startsWith('https://')) continue;

        if (name == 'Mediora.apk') {
          plainApkUrl = url;
        }
        final match = _namedAsset.firstMatch(name);
        if (match == null) continue;
        final build = int.tryParse(match.group(1) ?? '');
        if (build == null || build <= 0) continue;
        final ext = match.group(2);

        if (build > bestBuild) {
          bestBuild = build;
          bestApkUrl = ext == 'apk' ? url : null;
        } else if (build == bestBuild && ext == 'apk') {
          bestApkUrl = url;
        }
      }

      if (bestBuild < 0) return null;
      final targetUrl = bestApkUrl ?? plainApkUrl;
      if (targetUrl == null) return null;
      return MedioraRelease(build: bestBuild, url: targetUrl);
    } catch (_) {
      return null;
    }
  }

  static bool isNewer(int currentBuild, MedioraRelease? release) =>
      release != null && release.build > currentBuild;

  /// Where the time of the last automatic check is kept, as an ISO string.
  static Future<File> _stampFile() async =>
      File('${(await getApplicationSupportDirectory()).path}/update_checked_at');

  static Future<DateTime?> _lastCheck() async {
    try {
      final f = await _stampFile();
      if (!await f.exists()) return null;
      return DateTime.tryParse((await f.readAsString()).trim());
    } catch (_) {
      return null;
    }
  }

  static Future<void> _stamp(DateTime when) async {
    try {
      await (await _stampFile()).writeAsString(when.toUtc().toIso8601String());
    } catch (_) {}
  }

  /// The folder downloaded updates go to.
  static Future<Directory> _updateDir() async =>
      Directory('${(await getTemporaryDirectory()).path}/update');

  /// Deletes every downloaded update except [keep]: once Android has
  /// installed one it is never needed again, and each is some 40 MB.
  static Future<void> clearDownloads({String? keep}) async {
    try {
      final dir = await _updateDir();
      if (!await dir.exists()) return;
      await for (final e in dir.list()) {
        if (e is File && e.path != keep) {
          await e.delete().catchError((_) => e);
        }
      }
    } catch (_) {}
  }

  static bool _backgroundRan = false;

  /// Once a launch, at most every 12 hours: looks for a newer build without
  /// being asked and, if there is one, offers it in a snack bar. Clears the
  /// updates downloaded before, since the app is running on whatever they were.
  static Future<void> checkInBackground(BuildContext context) async {
    if (_backgroundRan) return;
    _backgroundRan = true;
    await clearDownloads();
    final now = DateTime.now().toUtc();
    if (!isDue(await _lastCheck(), now)) return;
    await _stamp(now);
    final release = await checkForUpdate();
    if (release == null || !context.mounted) return;
    ScaffoldMessenger.maybeOf(context)?.showSnackBar(
      SnackBar(
        content: Text(tr('Mediora ${release.versionLabel} (build ${release.build}) is ready')),
        duration: const Duration(seconds: 8),
        persist: false,
        action: SnackBarAction(
          label: tr('Update'),
          onPressed: () {
            if (context.mounted) checkAndPrompt(context);
          },
        ),
      ),
    );
  }

  static bool isDue(DateTime? lastCheck, DateTime now) {
    if (lastCheck == null) return true;
    final diff = now.difference(lastCheck);
    return diff >= every || diff.isNegative;
  }

  /// Queries GitHub for a newer release. Returns null on network errors or when
  /// the installed build is already up to date.
  static Future<MedioraRelease?> checkForUpdate({int? currentBuild}) async {
    try {
      final installed = currentBuild ??
          int.tryParse((await PackageInfo.fromPlatform()).buildNumber) ??
          0;
      final client = HttpClient()..connectionTimeout = const Duration(seconds: 15);
      try {
        final req = await client
            .getUrl(Uri.parse(releaseApiUrl))
            .timeout(const Duration(seconds: 15));
        req.headers.set(HttpHeaders.acceptHeader, 'application/vnd.github+json');
        req.headers.set(HttpHeaders.userAgentHeader, 'Mediora-updater');
        final res = await req.close().timeout(const Duration(seconds: 15));
        if (res.statusCode != 200) return null;
        final body = await res
            .transform(utf8.decoder)
            .join()
            .timeout(const Duration(seconds: 15));
        final found = parseReleaseJson(body);
        return isNewer(installed, found) ? found : null;
      } finally {
        client.close(force: true);
      }
    } catch (_) {
      return null;
    }
  }

  /// Follows up to 5 HTTPS redirects and saves the APK inside the app cache.
  static Future<File> downloadApk(
    MedioraRelease release, {
    void Function(double? progress)? onProgress,
  }) async {
    final updateDir = await _updateDir();
    if (!await updateDir.exists()) {
      await updateDir.create(recursive: true);
    }
    final outFile = File('${updateDir.path}/Mediora-${release.build}.apk');
    await clearDownloads(keep: outFile.path);

    final client = HttpClient()..connectionTimeout = const Duration(seconds: 20);
    try {
      var uri = Uri.parse(release.url);
      if (uri.scheme != 'https') {
        throw const HttpException('Update URL must use HTTPS');
      }

      HttpClientResponse? response;
      for (var hops = 0; hops < 6; hops++) {
        final req = await client.getUrl(uri).timeout(const Duration(seconds: 20));
        req.followRedirects = false;
        req.headers.set(HttpHeaders.userAgentHeader, 'Mediora-updater');
        final res = await req.close().timeout(const Duration(seconds: 30));
        if (res.statusCode >= 300 && res.statusCode < 400) {
          final loc = res.headers.value(HttpHeaders.locationHeader);
          await res.drain<void>();
          if (loc == null || loc.isEmpty) {
            throw const HttpException('Redirect missing Location header');
          }
          uri = uri.resolve(loc);
          if (uri.scheme != 'https') {
            throw const HttpException('Refusing non-HTTPS redirect');
          }
          continue;
        }
        response = res;
        break;
      }

      if (response == null || response.statusCode != 200) {
        throw HttpException('Download failed (HTTP ${response?.statusCode ?? 0})');
      }

      final total = response.contentLength;
      var received = 0;
      final sink = outFile.openWrite();
      try {
        await for (final chunk in response) {
          sink.add(chunk);
          received += chunk.length;
          if (onProgress != null) {
            onProgress(total > 0 ? (received / total).clamp(0.0, 1.0) : null);
          }
        }
      } finally {
        await sink.flush();
        await sink.close();
      }
      return outFile;
    } catch (_) {
      if (await outFile.exists()) {
        await outFile.delete().catchError((_) => outFile);
      }
      rethrow;
    } finally {
      client.close(force: true);
    }
  }

  /// Checks for an update, shows a glass sheet with feedback, downloads,
  /// verifies natively, and opens Android's installer.
  static Future<void> checkAndPrompt(BuildContext context) async {
    final messenger = ScaffoldMessenger.maybeOf(context);
    messenger?.showSnackBar(
      SnackBar(
        content: Text(tr('Checking for updates…')),
        duration: Duration(seconds: 2),
      ),
    );

    final info = await PackageInfo.fromPlatform().catchError((_) => PackageInfo(
          appName: 'Mediora',
          packageName: 'com.islamws.all_in_one',
          version: '',
          buildNumber: '0',
        ));
    final currentBuild = int.tryParse(info.buildNumber) ?? 0;
    final release = await checkForUpdate(currentBuild: currentBuild);
    if (!context.mounted) return;

    if (release == null) {
      messenger?.showSnackBar(
        SnackBar(
          content: Text(
            currentBuild > 0
                ? 'Mediora is up to date (build $currentBuild)'
                : "Couldn't check for updates right now",
          ),
        ),
      );
      return;
    }

    final install = await showGlassSheet<bool>(
      context: context,
      showDragHandle: true,
      builder: (ctx) => SafeArea(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(20, 4, 20, 16),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Text(
                tr('Mediora ${release.versionLabel} (build ${release.build}) is ready'),
                style: const TextStyle(fontSize: 18, fontWeight: FontWeight.w700),
              ),
              const SizedBox(height: 8),
              Text(
                currentBuild > 0
                    ? 'You have build $currentBuild. Your library, playlists, and settings stay intact.'
                    : 'Your library, playlists, and settings stay intact.',
              ),
              const SizedBox(height: 16),
              FilledButton.icon(
                icon: const Icon(Icons.system_update_outlined),
                label: Text(tr('Update now')),
                onPressed: () => Navigator.of(ctx).pop(true),
              ),
              TextButton(
                onPressed: () => Navigator.of(ctx).pop(false),
                child: Text(tr('Later')),
              ),
            ],
          ),
        ),
      ),
    );

    if (install != true || !context.mounted) return;

    final allowed = await _channel.invokeMethod<bool>('canInstall').catchError((_) => false) ?? false;
    if (!allowed) {
      messenger?.showSnackBar(
        SnackBar(content: Text(tr('Allow Mediora to install updates, then tap Update again'))),
      );
      await _channel.invokeMethod<bool>('openInstallPermission').catchError((_) => false);
      return;
    }

    final progress = ValueNotifier<double?>(null);
    BuildContext? sheetCtx;
    if (!context.mounted) return;
    final sheetFuture = showGlassSheet<void>(
      context: context,
      isDismissible: false,
      enableDrag: false,
      builder: (ctx) {
        sheetCtx = ctx;
        return SafeArea(
          child: Padding(
            padding: const EdgeInsets.fromLTRB(20, 18, 20, 20),
            child: ValueListenableBuilder<double?>(
              valueListenable: progress,
              builder: (_, value, __) => Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Text(
                    tr('Downloading build ${release.build}…'),
                    style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w600),
                  ),
                  const SizedBox(height: 12),
                  LinearProgressIndicator(value: value),
                  const SizedBox(height: 8),
                  Text(
                    value == null ? 'Connecting…' : '${(value * 100).round()}%',
                    textAlign: TextAlign.end,
                  ),
                ],
              ),
            ),
          ),
        );
      },
    );

    File? apk;
    String? error;
    try {
      apk = await downloadApk(release, onProgress: (v) => progress.value = v);
      final res = await _channel.invokeMapMethod<String, dynamic>('installApk', {
        'path': apk.path,
        'expectedBuild': release.build,
      });
      if (res == null || res['ok'] != true) {
        error = (res?['error'] as String?) ?? 'Update verification failed';
      }
    } catch (_) {
      error = 'The download did not finish';
    } finally {
      final ctx = sheetCtx;
      if (ctx != null && ctx.mounted && Navigator.of(ctx).canPop()) {
        Navigator.of(ctx).pop();
      }
      await sheetFuture.catchError((_) {});
      progress.dispose();
    }

    if (error != null && context.mounted) {
      messenger?.showSnackBar(SnackBar(content: Text(tr('Update stopped: $error'))));
    }
  }
}
