import 'package:flutter/material.dart';

import 'app_language.dart';
import 'diagnostics.dart' show appRestart;
import 'glass_sheet.dart';

/// Language: the phone's, English or Arabic. The whole app turns at once.
Future<void> showLanguagePicker(BuildContext context) async {
  final picked = await showGlassSheet<String>(
    context: context,
    showDragHandle: true,
    builder: (ctx) {
      Widget option(String value, String title, String? subtitle) => ListTile(
            title: Text(title),
            subtitle: subtitle == null ? null : Text(subtitle),
            trailing: appLanguage.choice == value ? const Icon(Icons.check) : null,
            onTap: () => Navigator.pop(ctx, value),
          );
      return SafeArea(
        child: Column(mainAxisSize: MainAxisSize.min, children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(24, 0, 24, 8),
            child: Text(tr('Language'), style: Theme.of(ctx).textTheme.titleLarge),
          ),
          option(AppLanguage.system, tr('Phone language'), tr('Arabic on an Arabic phone, English otherwise')),
          // Each language is written in itself, so it can be found whatever
          // the screen is in now.
          option(AppLanguage.arabic, 'العربية', null),
          option(AppLanguage.english, 'English', null),
          const SizedBox(height: 8),
        ]),
      );
    },
  );
  if (picked == null || picked == appLanguage.choice) return;
  await appLanguage.choose(picked);
  // A fresh tree, so the screens already open speak the new language too.
  appRestart.value++;
}

/// The line under "Language" in a menu: what is chosen now.
String languageChoiceLabel() => switch (appLanguage.choice) {
      AppLanguage.arabic => 'العربية',
      AppLanguage.english => 'English',
      _ => tr('Phone language'),
    };
