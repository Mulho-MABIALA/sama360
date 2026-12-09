import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/api/api_client.dart';
import '../../core/glass.dart';
import '../../core/models.dart';
import '../../core/providers.dart';
import '../../core/theme.dart';
import '../../core/widgets.dart';
import '../../core/i18n.dart';

/// Demande un nom de catégorie (création ou renommage).
Future<String?> _askName(BuildContext context, {String? initial, required String title}) {
  final ctrl = TextEditingController(text: initial);
  return showDialog<String>(
    context: context,
    builder: (ctx) => AlertDialog(
      title: Text(title),
      content: TextField(
        key: const Key('categoryName'),
        controller: ctrl,
        autofocus: true,
        textCapitalization: TextCapitalization.sentences,
        decoration: InputDecoration(hintText: tr('Ex. Cosmétiques, Épicerie…')),
        onSubmitted: (v) => Navigator.pop(ctx, v.trim()),
      ),
      actions: dialogActions([
        CancelButton(onPressed: () => Navigator.pop(ctx)),
        ConfirmButton(label: tr('Valider'), onPressed: () => Navigator.pop(ctx, ctrl.text.trim())),
      ]),
    ),
  );
}

/// Choisir une catégorie, en créer une, ou « Sans catégorie » (renvoie une catégorie d'identifiant vide).
Future<Category?> pickOrCreateCategory(BuildContext context, WidgetRef ref, {Category? selected}) async {
  final result = await showModalBottomSheet<Object>(
    useRootNavigator: true,
    context: context,
    isScrollControlled: true,
    showDragHandle: true,
    builder: (ctx) => Consumer(
      builder: (ctx, ref, _) {
        final cats = ref.watch(categoriesProvider);
        return SizedBox(
          height: MediaQuery.sizeOf(ctx).height * 0.6,
          child: AsyncView<List<Category>>(
            value: cats,
            onRetry: () => ref.invalidate(categoriesProvider),
            data: (list) => ListView(
              children: [
                ListTile(
                  leading: Icon(Icons.add_circle_outline_rounded, color: AppColors.green),
                  title: Text(tr('Nouvelle catégorie'), style: TextStyle(fontWeight: FontWeight.w700)),
                  onTap: () => Navigator.pop(ctx, 'new'),
                ),
                ListTile(
                  leading: const Icon(Icons.label_off_outlined),
                  title: Text(tr('Sans catégorie')),
                  trailing: selected == null ? Icon(Icons.check_rounded, color: AppColors.green) : null,
                  onTap: () => Navigator.pop(ctx, const Category(id: '', name: '')),
                ),
                for (final c in list)
                  ListTile(
                    leading: const Icon(Icons.label_outline_rounded),
                    title: Text(c.name),
                    trailing: selected?.id == c.id ? Icon(Icons.check_rounded, color: AppColors.green) : null,
                    onTap: () => Navigator.pop(ctx, c),
                  ),
              ],
            ),
          ),
        );
      },
    ),
  );
  if (result is Category) return result;
  if (result == 'new' && context.mounted) {
    final name = await _askName(context, title: tr('Nouvelle catégorie'));
    if (name == null || name.isEmpty) return null;
    try {
      final c = await ref.read(repoProvider).createCategory(name);
      ref.invalidate(categoriesProvider);
      return c;
    } catch (e) {
      if (context.mounted) showError(context, e);
    }
  }
  return null;
}

/// Gestion des catégories : ajouter, renommer, supprimer.
class CategoriesScreen extends ConsumerWidget {
  const CategoriesScreen({super.key});

  Future<void> _run(BuildContext context, WidgetRef ref, Future<void> Function() action, String done) async {
    try {
      await action();
      ref.invalidate(categoriesProvider);
      ref.invalidate(productsProvider);
      if (context.mounted) showInfo(context, done);
    } on ApiException catch (e) {
      if (context.mounted) showError(context, e);
    }
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final cats = ref.watch(categoriesProvider);
    final canWrite = ref.can('catalog:write');
    final repo = ref.read(repoProvider);
    return AuroraScaffold(
      appBar: AppBar(
        title: Text(tr('Catégories'), style: TextStyle(fontWeight: FontWeight.w800)),
      ),
      floatingActionButton: canWrite
          ? FloatingActionButton.extended(
              backgroundColor: AppColors.green,
              foregroundColor: Colors.white,
              onPressed: () async {
                final name = await _askName(context, title: tr('Nouvelle catégorie'));
                if (name == null || name.isEmpty || !context.mounted) return;
                await _run(context, ref, () => repo.createCategory(name), tr('Catégorie ajoutée'));
              },
              icon: const Icon(Icons.add_rounded),
              label: Text(tr('Ajouter'), style: TextStyle(fontWeight: FontWeight.w800)),
            )
          : null,
      body: AsyncView<List<Category>>(
        value: cats,
        onRetry: () => ref.invalidate(categoriesProvider),
        data: (list) => ListView(
          padding: const EdgeInsets.fromLTRB(16, 0, 16, 100),
          children: [
            Padding(
              padding: EdgeInsets.only(bottom: 12),
              child: Text(
                tr('Les catégories rangent vos produits dans la caisse et le stock.'),
                style: TextStyle(color: AppColors.muted),
              ),
            ),
            for (final c in list)
              Padding(
                padding: const EdgeInsets.only(bottom: 10),
                child: Glass(
                  radius: 18,
                  blur: 10,
                  padding: const EdgeInsets.fromLTRB(14, 6, 6, 6),
                  child: Row(
                    children: [
                      Icon(Icons.label_rounded, color: AppColors.green),
                      const SizedBox(width: 12),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(c.name, style: const TextStyle(fontWeight: FontWeight.w800)),
                            Text(
                              c.productCount == 0
                                  ? tr('Aucun produit')
                                  : (c.productCount > 1
                                        ? tr('{0} produits', [c.productCount])
                                        : tr('{0} produit', [c.productCount])),
                              style: TextStyle(fontSize: 12.5, color: AppColors.muted),
                            ),
                          ],
                        ),
                      ),
                      if (canWrite) ...[
                        IconButton(
                          tooltip: tr('Renommer {0}', [c.name]),
                          onPressed: () async {
                            final name = await _askName(context, initial: c.name, title: tr('Renommer la catégorie'));
                            if (name == null || name.isEmpty || name == c.name || !context.mounted) return;
                            await _run(context, ref, () => repo.renameCategory(c.id, name), tr('Catégorie renommée'));
                          },
                          icon: const Icon(Icons.edit_outlined),
                        ),
                        IconButton(
                          style: IconButton.styleFrom(backgroundColor: AppColors.danger.withValues(alpha: 0.18)),
                          tooltip: tr('Supprimer {0}', [c.name]),
                          onPressed: () async {
                            final ok = await showDialog<bool>(
                              context: context,
                              builder: (ctx) => AlertDialog(
                                title: Text(tr('Supprimer « {0} » ?', [c.name])),
                                content: Text(
                                  c.productCount == 0
                                      ? tr('Cette catégorie est vide.')
                                      : tr('Ses {0} produit(s) restent dans le catalogue, sans catégorie.', [
                                          c.productCount,
                                        ]),
                                ),
                                actions: dialogActions([
                                  CancelButton(onPressed: () => Navigator.pop(ctx, false)),
                                  ConfirmButton(
                                    danger: true,
                                    label: tr('Supprimer'),
                                    onPressed: () => Navigator.pop(ctx, true),
                                  ),
                                ]),
                              ),
                            );
                            if (ok != true || !context.mounted) return;
                            await _run(context, ref, () => repo.deleteCategory(c.id), tr('Catégorie supprimée'));
                          },
                          icon: Icon(Icons.delete_rounded, color: AppColors.danger),
                        ),
                      ],
                    ],
                  ),
                ),
              ),
          ],
        ),
      ),
    );
  }
}
