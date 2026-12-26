import 'diagnostics.dart';
import 'dart:io';
import 'perf_panel.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:package_info_plus/package_info_plus.dart';
import 'package:path_provider/path_provider.dart';
import 'package:share_plus/share_plus.dart';
import 'package:url_launcher/url_launcher.dart';
import 'glass_sheet.dart';
import 'language_picker.dart';
import 'updater.dart';
import 'app_language.dart' show tr;

const _devName = 'إسلام وجيه عبدالحفيظ';
const _devNameEn = 'Islam Wageeh Abdelhafiz';
const _whatsapp = '201124433553'; // country code + number, no leading 0
const _whatsappShown = '01124433553';
const _email = 'islamwsayed@gmail.com';
const _photoAsset = 'assets/about/me.jpg';

void openAbout(BuildContext context) =>
    Navigator.of(context).push(MaterialPageRoute(builder: (_) => const AboutPage()));

class AboutPage extends StatefulWidget {
  const AboutPage({super.key});

  @override
  State<AboutPage> createState() => _AboutPageState();
}

class _AboutPageState extends State<AboutPage> {
  String _version = '';

  @override
  void initState() {
    super.initState();
    PackageInfo.fromPlatform().then((i) {
      if (mounted) setState(() => _version = '${i.version} (build ${i.buildNumber})');
    }).catchError((_) {});
  }

  Future<void> _open(String url) async {
    final ok = await launchUrl(Uri.parse(url), mode: LaunchMode.externalApplication)
        .catchError((_) => false);
    if (!ok && mounted) {
      ScaffoldMessenger.of(context)
          .showSnackBar(SnackBar(content: Text(tr("Couldn't open it on this phone"))));
    }
  }

  String get _deviceLine =>
      'App: Mediora $_version\nAndroid: ${Platform.operatingSystemVersion}';

  Future<void> _report() async {
    final how = await showGlassSheet<String>(
      context: context,
      showDragHandle: true,
      builder: (ctx) => SafeArea(
        child: Column(mainAxisSize: MainAxisSize.min, children: [
          Padding(
            padding: EdgeInsets.only(bottom: 8),
            child: Text(tr('Report a problem'), style: TextStyle(fontSize: 18, fontWeight: FontWeight.w600)),
          ),
          ListTile(
              leading: const Icon(Icons.chat, color: Color(0xFF25D366)),
              title: Text(tr('By WhatsApp')),
              onTap: () => Navigator.pop(ctx, 'wa')),
          ListTile(
              leading: const Icon(Icons.email_outlined),
              title: Text(tr('By email')),
              onTap: () => Navigator.pop(ctx, 'mail')),
        ]),
      ),
    );
    if (how == null) return;
    final text = 'Problem in Mediora:\n\n\n---\n$_deviceLine';
    if (how == 'wa') {
      _open('https://wa.me/$_whatsapp?text=${Uri.encodeComponent(text)}');
    } else {
      _open('mailto:$_email?subject=${Uri.encodeComponent('Mediora - problem report')}'
          '&body=${Uri.encodeComponent(text)}');
    }
  }

  /// Sends the app itself (its APK) to a friend.
  Future<void> _sendApp() async {
    try {
      final apk = await const MethodChannel('allinone/photo').invokeMethod<String>('ownApk');
      if (apk == null) return;
      final out = '${(await getTemporaryDirectory()).path}/Mediora.apk';
      await File(apk).copy(out);
      await SharePlus.instance.share(ShareParams(
        files: [XFile(out, mimeType: 'application/vnd.android.package-archive')],
        text: 'Mediora - music, videos, photos and files in one app.\n'
            'Download: https://github.com/Islamws/my-media-app/releases/download/apk/Mediora.apk',
      ));
    } catch (_) {
      if (mounted) {
        ScaffoldMessenger.of(context)
            .showSnackBar(SnackBar(content: Text(tr("Couldn't send the app"))));
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final t = Theme.of(context).textTheme;
    Widget section(String title, List<Widget> children) => Padding(
          padding: const EdgeInsets.fromLTRB(16, 8, 16, 8),
          child: Card(
            elevation: 0,
            color: cs.surfaceContainerHigh,
            shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
            clipBehavior: Clip.antiAlias,
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Padding(
                padding: const EdgeInsets.fromLTRB(16, 14, 16, 4),
                child: Text(tr(title), style: t.labelLarge?.copyWith(color: cs.primary)),
              ),
              ...children,
            ]),
          ),
        );

    return Scaffold(
      appBar: AppBar(
        actions: [
          const ReportAction(),
        ],title: Text(tr('About'))),
      body: ListView(
        padding: EdgeInsets.only(bottom: 24 + MediaQuery.paddingOf(context).bottom),
        children: [
          const SizedBox(height: 8),
          // App
          Center(
            child: Container(
              width: 88,
              height: 88,
              decoration: BoxDecoration(
                borderRadius: BorderRadius.circular(26),
                gradient: LinearGradient(
                  begin: Alignment.topLeft,
                  end: Alignment.bottomRight,
                  colors: [cs.primary, cs.tertiary],
                ),
              ),
              child: Icon(Icons.all_inclusive, size: 48, color: cs.onPrimary),
            ),
          ),
          const SizedBox(height: 12),
          Center(child: Text('Mediora', style: t.headlineSmall?.copyWith(fontWeight: FontWeight.w700))),
          const SizedBox(height: 4),
          Center(
            child: GestureDetector(
              onLongPress: () {
                perfPanelOpen.value = !perfPanelOpen.value;
                perfStats.reset();
              },
              child: Text(_version.isEmpty ? '' : 'Version $_version',
                  style: t.bodyMedium?.copyWith(color: cs.onSurfaceVariant)),
            ),
          ),
          const SizedBox(height: 8),
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 32),
            child: Text(tr('Music, videos, photos and files — all in one app.'),
              textAlign: TextAlign.center,
              style: t.bodyMedium,
            ),
          ),
          const SizedBox(height: 12),

          // Developer
          section(tr('Developer'), [
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 8, 16, 18),
              child: Row(children: [
                Container(
                  padding: const EdgeInsets.all(3),
                  decoration: BoxDecoration(
                    shape: BoxShape.circle,
                    gradient: LinearGradient(colors: [cs.primary, cs.tertiary]),
                  ),
                  child: ClipOval(
                    child: SizedBox.square(
                      dimension: 84,
                      child: Image.asset(
                        _photoAsset,
                        fit: BoxFit.cover,
                        errorBuilder: (_, __, ___) => Container(
                          color: cs.primaryContainer,
                          alignment: Alignment.center,
                          child: Text('إ',
                              style: TextStyle(fontSize: 32, fontWeight: FontWeight.w700, color: cs.onPrimaryContainer)),
                        ),
                      ),
                    ),
                  ),
                ),
                const SizedBox(width: 16),
                Expanded(
                  child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                    const Text(_devName, style: TextStyle(fontSize: 19, fontWeight: FontWeight.w700)),
                    const SizedBox(height: 2),
                    Text(_devNameEn, style: t.bodyMedium?.copyWith(color: cs.onSurfaceVariant)),
                    const SizedBox(height: 6),
                    Text(tr('Designed & developed the app'), style: t.bodySmall?.copyWith(color: cs.primary)),
                  ]),
                ),
              ]),
            ),
          ]),

          // Contact
          section(tr('Contact'), [
            ListTile(
              leading: const Icon(Icons.chat, color: Color(0xFF25D366)),
              title: Text(tr('WhatsApp')),
              subtitle: const Text(_whatsappShown),
              trailing: const Icon(Icons.open_in_new, size: 18),
              onTap: () => _open('https://wa.me/$_whatsapp'),
            ),
            ListTile(
              leading: const Icon(Icons.email_outlined),
              title: Text(tr('Email')),
              subtitle: const Text(_email),
              trailing: const Icon(Icons.open_in_new, size: 18),
              onTap: () => _open('mailto:$_email?subject=${Uri.encodeComponent('Mediora')}'),
            ),
          ]),

          // More
          section(tr('Language'), [
            ListTile(
              leading: const Icon(Icons.translate),
              title: Text(tr('Language')),
              subtitle: Text(languageChoiceLabel()),
              onTap: () => showLanguagePicker(context),
            ),
          ]),

          section(tr('More'), [
            ListTile(
              leading: const Icon(Icons.system_update_outlined),
              title: Text(tr('Check for updates')),
              subtitle: Text(tr('Verifies signature before installing')),
              onTap: () => AppUpdater.checkAndPrompt(context),
            ),
            ListTile(
              leading: const Icon(Icons.bug_report_outlined),
              title: Text(tr('Report a problem')),
              subtitle: Text(tr('Phone and app version are added for you')),
              onTap: _report,
            ),
            ListTile(
              leading: const Icon(Icons.send_outlined),
              title: Text(tr('Send the app to a friend')),
              onTap: _sendApp,
            ),
            ListTile(
              leading: const Icon(Icons.description_outlined),
              title: Text(tr('Open-source licenses')),
              onTap: () => showLicensePage(
                context: context,
                applicationName: 'Mediora',
                applicationVersion: _version,
                applicationLegalese: '© ${DateTime.now().year} $_devNameEn',
              ),
            ),
          ]),
          const SizedBox(height: 16),
          Center(
            child: Text('© ${DateTime.now().year} $_devNameEn',
                style: t.bodySmall?.copyWith(color: cs.onSurfaceVariant)),
          ),
          const SizedBox(height: 4),
          Center(
            child: Text(tr('Made with ❤️ in Egypt'),
                style: t.bodySmall?.copyWith(color: cs.onSurfaceVariant)),
          ),
        ],
      ),
    );
  }
}
