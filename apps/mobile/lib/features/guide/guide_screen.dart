import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/glass.dart';
import '../../core/theme.dart';
import '../../core/widgets.dart';
import '../notifications/notifications_screen.dart' show tabRoutes;
import 'guide_content.dart';
import 'welcome_sheet.dart';
import '../../core/i18n.dart';

/// Tutoriels visibles par cet utilisateur (un vendeur ne voit pas celui de l'équipe).
List<Guide> visibleGuides(WidgetRef ref) => [
  for (final g in guides)
    if (g.perm == null || ref.can(g.perm!)) g,
];

/// Ouvre l'écran d'un tutoriel (onglet du bas : go ; sinon empilé, retour possible).
void openGuideRoute(BuildContext context, String route) =>
    tabRoutes.contains(route) ? context.go(route) : context.push(route);

/// Guide d'utilisation : chaque fonctionnalité expliquée étape par étape, par famille.
class GuideScreen extends ConsumerStatefulWidget {
  const GuideScreen({super.key});

  @override
  ConsumerState<GuideScreen> createState() => _GuideScreenState();
}

class _GuideScreenState extends ConsumerState<GuideScreen> {
  final _q = TextEditingController();

  @override
  void dispose() {
    _q.dispose();
    super.dispose();
  }

  static String _plain(String s) => s
      .toLowerCase()
      .replaceAll(RegExp('[àâä]'), 'a')
      .replaceAll(RegExp('[éèêë]'), 'e')
      .replaceAll(RegExp('[îï]'), 'i')
      .replaceAll(RegExp('[ôö]'), 'o')
      .replaceAll(RegExp('[ùûü]'), 'u')
      .replaceAll('ç', 'c');

  bool _match(Guide g, String q) {
    if (q.isEmpty) return true;
    final text = _plain([g.title, g.summary, for (final s in g.steps) '${s.title} ${s.text}'].join(' '));
    return _plain(q).split(RegExp(r'\s+')).every(text.contains);
  }

  @override
  Widget build(BuildContext context) {
    final q = _q.text.trim();
    final all = visibleGuides(ref).where((g) => _match(g, q)).toList();
    return AuroraScaffold(
      appBar: AppBar(
        title: Text(tr('Guide d’utilisation'), style: TextStyle(fontWeight: FontWeight.w800)),
      ),
      body: ListView(
        padding: const EdgeInsets.fromLTRB(16, 4, 16, 32),
        children: [
          Glass(
            key: const Key('guide_welcome'),
            radius: 20,
            padding: const EdgeInsets.all(14),
            onTap: () => showWelcome(context, ref),
            child: Row(
              children: [
                Container(
                  width: 44,
                  height: 44,
                  decoration: BoxDecoration(color: AppColors.greenSoft, borderRadius: BorderRadius.circular(14)),
                  child: Icon(Icons.play_circle_rounded, color: AppColors.green),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(tr('Revoir la présentation de XIM'), style: TextStyle(fontWeight: FontWeight.w800)),
                      Text(
                        tr('Ce que fait l’application, en 1 minute'),
                        style: TextStyle(color: AppColors.muted, fontSize: 12.5),
                      ),
                    ],
                  ),
                ),
                Icon(Icons.chevron_right_rounded, color: AppColors.muted),
              ],
            ),
          ),
          const SizedBox(height: 12),
          TextField(
            key: const Key('guide_search'),
            controller: _q,
            onChanged: (_) => setState(() {}),
            decoration: InputDecoration(
              prefixIcon: Icon(Icons.search_rounded),
              hintText: tr('Chercher : crédit, facture, imprimer…'),
            ),
          ),
          if (all.isEmpty)
            Padding(
              padding: EdgeInsets.only(top: 24),
              child: EmptyHint(
                icon: Icons.menu_book_rounded,
                title: tr('Aucun tutoriel ne correspond'),
                text: tr('Essayez un autre mot, ou écrivez-nous depuis Profil → Suggestions.'),
              ),
            ),
          for (final (family, hint) in guideFamilies)
            if (all.any((g) => g.family == family)) ...[
              const SizedBox(height: 20),
              Text(tr(family), style: const TextStyle(fontSize: 17, fontWeight: FontWeight.w900)),
              Text(tr(hint), style: TextStyle(color: AppColors.muted, fontSize: 12.5)),
              const SizedBox(height: 8),
              for (final g in all.where((g) => g.family == family)) _GuideTile(g),
            ],
        ],
      ),
    );
  }
}

class _GuideTile extends StatelessWidget {
  const _GuideTile(this.g);
  final Guide g;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.only(bottom: 8),
    child: Glass(
      key: Key('guide_${g.id}'),
      radius: 18,
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
      onTap: () => context.push('/guide/${g.id}'),
      child: Row(
        children: [
          Container(
            width: 40,
            height: 40,
            decoration: BoxDecoration(color: g.color.withValues(alpha: 0.13), borderRadius: BorderRadius.circular(12)),
            child: Icon(g.icon, color: g.color, size: 22),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(g.title, style: const TextStyle(fontWeight: FontWeight.w800)),
                Text(g.summary, style: TextStyle(color: AppColors.muted, fontSize: 12.5)),
                Text(
                  tr('{0} étapes', [g.steps.length]),
                  style: TextStyle(color: g.color, fontSize: 11.5, fontWeight: FontWeight.w700),
                ),
              ],
            ),
          ),
          Icon(Icons.chevron_right_rounded, color: AppColors.muted),
        ],
      ),
    ),
  );
}

/// Un tutoriel : les étapes numérotées, puis « Essayer maintenant ».
class GuideDetailScreen extends ConsumerWidget {
  const GuideDetailScreen({super.key, required this.id});
  final String id;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final g = guideById(id);
    if (g == null) {
      return AuroraScaffold(
        appBar: AppBar(),
        body: EmptyHint(icon: Icons.menu_book_rounded, title: tr('Tutoriel introuvable'), text: ''),
      );
    }
    final allowed = g.perm == null || ref.can(g.perm!);
    final others = visibleGuides(ref).where((o) => o.family == g.family && o.id != g.id).take(3).toList();
    return AuroraScaffold(
      appBar: AppBar(
        title: Text(tr(g.family), style: const TextStyle(fontWeight: FontWeight.w800)),
      ),
      body: ListView(
        padding: const EdgeInsets.fromLTRB(16, 4, 16, 32),
        children: [
          Row(
            children: [
              Container(
                width: 52,
                height: 52,
                decoration: BoxDecoration(
                  color: g.color.withValues(alpha: 0.13),
                  borderRadius: BorderRadius.circular(16),
                ),
                child: Icon(g.icon, color: g.color, size: 28),
              ),
              const SizedBox(width: 14),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(g.title, style: const TextStyle(fontSize: 22, fontWeight: FontWeight.w900)),
                    Text(g.summary, style: TextStyle(color: AppColors.muted)),
                  ],
                ),
              ),
            ],
          ),
          const SizedBox(height: 18),
          for (final (i, s) in g.steps.indexed)
            _Step(index: i + 1, step: s, color: g.color, last: i == g.steps.length - 1),
          if (g.tip != null) ...[
            const SizedBox(height: 6),
            Container(
              key: const Key('guide_tip'),
              padding: const EdgeInsets.all(14),
              decoration: BoxDecoration(color: AppColors.greenSoft, borderRadius: BorderRadius.circular(16)),
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Icon(Icons.lightbulb_rounded, color: AppColors.green, size: 20),
                  const SizedBox(width: 10),
                  Expanded(
                    child: Text(
                      g.tip!,
                      style: TextStyle(color: AppColors.greenDark, fontWeight: FontWeight.w600),
                    ),
                  ),
                ],
              ),
            ),
          ],
          if (g.route != null && allowed) ...[
            const SizedBox(height: 18),
            FilledButton.icon(
              key: const Key('guide_try'),
              onPressed: () => openGuideRoute(context, g.route!),
              icon: const Icon(Icons.arrow_forward_rounded),
              label: Text(tr('Essayer maintenant')),
            ),
          ],
          if (others.isNotEmpty) ...[
            const SizedBox(height: 26),
            Text(tr('Dans « {0} »', [tr(g.family)]), style: const TextStyle(fontWeight: FontWeight.w900)),
            const SizedBox(height: 8),
            for (final o in others) _GuideTile(o),
          ],
        ],
      ),
    );
  }
}

/// Étape numérotée, reliée à la suivante par un trait.
class _Step extends StatelessWidget {
  const _Step({required this.index, required this.step, required this.color, required this.last});
  final int index;
  final GuideStep step;
  final Color color;
  final bool last;

  @override
  Widget build(BuildContext context) => IntrinsicHeight(
    child: Row(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        SizedBox(
          width: 36,
          child: Column(
            children: [
              CircleAvatar(
                radius: 15,
                backgroundColor: color,
                child: Text(
                  '$index',
                  style: const TextStyle(color: Colors.white, fontWeight: FontWeight.w900, fontSize: 13),
                ),
              ),
              if (!last) Expanded(child: Container(width: 2, color: color.withValues(alpha: 0.25))),
            ],
          ),
        ),
        const SizedBox(width: 10),
        Expanded(
          child: Padding(
            padding: const EdgeInsets.only(bottom: 18, top: 4),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    if (step.icon != null) ...[Icon(step.icon, size: 18, color: color), const SizedBox(width: 6)],
                    Expanded(
                      child: Text(step.title, style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 15)),
                    ),
                  ],
                ),
                const SizedBox(height: 3),
                Text(step.text, style: const TextStyle(height: 1.4)),
              ],
            ),
          ),
        ),
      ],
    ),
  );
}
