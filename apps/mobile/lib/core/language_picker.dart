import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import 'i18n.dart';
import 'theme.dart';

/// Choix de la langue (Profil → Langue) : français ou anglais, appliqué tout de suite.
Future<void> showLanguagePicker(BuildContext context, WidgetRef ref) => showModalBottomSheet<void>(
  context: context,
  useRootNavigator: true,
  showDragHandle: true,
  builder: (ctx) {
    final current = ref.read(languageProvider);
    return SafeArea(
      child: Padding(
        padding: const EdgeInsets.fromLTRB(20, 0, 20, 16),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(tr('Langue de l’application'), style: const TextStyle(fontSize: 18, fontWeight: FontWeight.w800)),
            const SizedBox(height: 4),
            Text(
              tr('Les menus, les messages et les reçus s’affichent dans cette langue.'),
              style: TextStyle(color: AppColors.muted, fontSize: 13),
            ),
            const SizedBox(height: 12),
            for (final MapEntry(key: code, value: name) in appLanguages.entries)
              ListTile(
                key: Key('lang_$code'),
                contentPadding: EdgeInsets.zero,
                leading: Text(_flags[code] ?? '', style: const TextStyle(fontSize: 24)),
                title: Text(name, style: const TextStyle(fontWeight: FontWeight.w700)),
                trailing: code == current ? Icon(Icons.check_circle_rounded, color: AppColors.green) : null,
                onTap: () {
                  Navigator.pop(ctx);
                  ref.read(languageProvider.notifier).set(code);
                },
              ),
          ],
        ),
      ),
    );
  },
);

const _flags = {'fr': '🇫🇷', 'en': '🇬🇧'};

/// Petit sélecteur « FR · EN » pour les écrans de connexion : on choisit sa langue dès le début.
class LanguageToggle extends ConsumerWidget {
  const LanguageToggle({super.key, this.onDark = false});

  /// Sur un fond foncé (en-tête de la connexion).
  final bool onDark;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final lang = ref.watch(languageProvider);
    return Semantics(
      label: tr('Langue'),
      child: Container(
        padding: const EdgeInsets.all(3),
        decoration: BoxDecoration(
          color: onDark ? Colors.white.withValues(alpha: 0.16) : AppColors.muted.withValues(alpha: 0.12),
          borderRadius: BorderRadius.circular(20),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            for (final code in appLanguages.keys)
              GestureDetector(
                key: Key('lang_toggle_$code'),
                onTap: () => ref.read(languageProvider.notifier).set(code),
                child: AnimatedContainer(
                  duration: const Duration(milliseconds: 180),
                  padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
                  decoration: BoxDecoration(
                    color: code != lang ? Colors.transparent : (onDark ? Colors.white : AppColors.green),
                    borderRadius: BorderRadius.circular(16),
                  ),
                  child: Text(
                    code.toUpperCase(),
                    style: TextStyle(
                      fontWeight: FontWeight.w800,
                      fontSize: 12.5,
                      color: code == lang
                          ? (onDark ? const Color(0xFF0A6B45) : AppColors.onGreen)
                          : (onDark ? Colors.white70 : AppColors.muted),
                    ),
                  ),
                ),
              ),
          ],
        ),
      ),
    );
  }
}
