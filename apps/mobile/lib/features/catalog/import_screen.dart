import 'dart:typed_data';

import 'package:file_picker/file_picker.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';
import 'package:share_plus/share_plus.dart';

import '../../core/format.dart';
import '../../core/glass.dart';
import '../../core/models.dart';
import '../../core/providers.dart';
import '../../core/theme.dart';
import '../../core/widgets.dart';
import 'product_photo.dart' show PickedPhoto;
import '../../core/i18n.dart';

/// Choix du fichier Excel ou CSV (remplacé dans les tests).
final importFilePickerProvider = Provider<Future<PickedPhoto?> Function()>(
  (ref) => () async {
    final files = await FilePicker.pickFiles(type: FileType.custom, allowedExtensions: const ['xlsx', 'csv']);
    if (files.isEmpty) return null;
    return PickedPhoto(await files.first.readAsBytes(), files.first.name);
  },
);

/// Enregistre (ou partage, sur téléphone) le fichier modèle (remplacé dans les tests).
final importSaveTemplateProvider = Provider<Future<void> Function(List<int> bytes)>(
  (ref) =>
      (bytes) => SharePlus.instance.share(
        ShareParams(
          files: [
            XFile.fromData(
              Uint8List.fromList(bytes),
              mimeType: 'application/vnd.openxmlformats-officedocument.spreadsheetml.sheet',
              name: 'xim-articles.xlsx',
            ),
          ],
          fileNameOverrides: const ['xim-articles.xlsx'],
        ),
      ),
);

/// Importer beaucoup d'articles d'un coup : modèle Excel → remplir → aperçu → importer.
class ImportProductsScreen extends ConsumerStatefulWidget {
  const ImportProductsScreen({super.key});

  @override
  ConsumerState<ImportProductsScreen> createState() => _ImportProductsScreenState();
}

class _ImportProductsScreenState extends ConsumerState<ImportProductsScreen> {
  String? _busy; // template, pick, import
  PickedPhoto? _file;
  ImportSummary? _preview;

  Future<void> _run(String what, Future<void> Function() job) async {
    setState(() => _busy = what);
    try {
      await job();
    } catch (e) {
      if (mounted) showError(context, e);
    } finally {
      if (mounted) setState(() => _busy = null);
    }
  }

  Future<void> _template() => _run('template', () async {
    final bytes = await ref.read(repoProvider).importTemplate();
    await ref.read(importSaveTemplateProvider)(bytes);
  });

  Future<void> _pick() => _run('pick', () async {
    final f = await ref.read(importFilePickerProvider)();
    if (f == null) return;
    final summary = await ref.read(repoProvider).importProducts(f.bytes, f.filename, dryRun: true);
    setState(() {
      _file = f;
      _preview = summary;
    });
  });

  Future<void> _import() => _run('import', () async {
    final f = _file!;
    final done = await ref.read(repoProvider).importProducts(f.bytes, f.filename);
    refreshBusinessData(ref);
    ref.invalidate(categoriesProvider);
    if (!mounted) return;
    showInfo(
      context,
      (done.created > 1
          ? tr('{0} articles ajoutés au stock', [done.created])
          : tr('{0} article ajouté au stock', [done.created])),
    );
    context.canPop() ? context.pop() : context.go('/stock');
  });

  @override
  Widget build(BuildContext context) {
    final p = _preview;
    return AuroraScaffold(
      appBar: AppBar(
        title: Text(tr('Importer des articles'), style: TextStyle(fontWeight: FontWeight.w800)),
      ),
      body: ListView(
        padding: const EdgeInsets.fromLTRB(16, 8, 16, 32),
        children: [
          Text(
            tr('Pour ajouter beaucoup d’articles d’un coup : remplissez la liste dans Excel, puis donnez-la à XIM.'),
            style: TextStyle(color: AppColors.muted, fontWeight: FontWeight.w600),
          ),
          const SizedBox(height: 14),
          _Step(
            n: 1,
            title: tr('Téléchargez le modèle'),
            text: tr(
              'Un fichier Excel avec les bonnes colonnes : Nom, Prix de vente, Prix d’achat, Stock, Catégorie, Code-barres.',
            ),
            action: OutlinedButton.icon(
              key: const Key('import_template'),
              onPressed: _busy == null ? _template : null,
              icon: _busy == 'template' ? const _Spin() : const Icon(Icons.file_download_rounded),
              label: Text(tr('Télécharger le modèle Excel')),
            ),
          ),
          _Step(
            n: 2,
            title: tr('Remplissez-le'),
            text: tr(
              'Une ligne par article. Vous pouvez copier-coller votre liste existante (ancien logiciel, cahier recopié…). '
              'Les catégories qui n’existent pas encore seront créées.',
            ),
          ),
          _Step(
            n: 3,
            title: tr('Choisissez le fichier'),
            text: tr('Excel (.xlsx) ou CSV. XIM vous montre d’abord ce qui va être ajouté.'),
            action: FilledButton.icon(
              key: const Key('import_pick'),
              onPressed: _busy == null ? _pick : null,
              icon: _busy == 'pick' ? const _Spin(light: true) : const Icon(Icons.upload_file_rounded),
              label: Text(_file == null ? tr('Choisir le fichier') : tr('Choisir un autre fichier')),
            ),
          ),
          if (p != null) ...[
            const SizedBox(height: 8),
            Glass(
              key: const Key('import_preview'),
              radius: 20,
              padding: const EdgeInsets.all(16),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Text(_file!.filename, style: TextStyle(color: AppColors.muted, fontSize: 12.5)),
                  const SizedBox(height: 6),
                  Text(
                    plural(p.ready, '{0} article prêt', '{0} articles prêts') +
                        (p.errors.isEmpty
                            ? ''
                            : plural(p.errors.length, ' · {0} ligne à corriger', ' · {0} lignes à corriger')),
                    key: const Key('import_counts'),
                    style: const TextStyle(fontSize: 18, fontWeight: FontWeight.w800),
                  ),
                  if (p.ready > 0)
                    Text(
                      tr('{0} unités en stock de départ', [qty(p.stockUnits)]) +
                          (p.newCategories.isEmpty
                              ? ''
                              : tr(' · nouvelles catégories : {0}', [p.newCategories.join(', ')])),
                      style: TextStyle(color: AppColors.muted),
                    ),
                  if (p.errors.isNotEmpty) ...[
                    const SizedBox(height: 12),
                    Container(
                      key: const Key('import_errors'),
                      padding: const EdgeInsets.all(12),
                      decoration: BoxDecoration(
                        color: AppColors.warnBg,
                        border: Border.all(color: AppColors.warnLine),
                        borderRadius: BorderRadius.circular(14),
                      ),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            tr(
                              'Ces lignes ne seront pas importées (corrigez-les dans Excel puis rechoisissez le fichier) :',
                            ),
                            style: TextStyle(color: AppColors.warnText, fontWeight: FontWeight.w700),
                          ),
                          const SizedBox(height: 6),
                          for (final e in p.errors.take(30))
                            Padding(
                              padding: const EdgeInsets.only(top: 3),
                              child: Text(
                                'Ligne ${e.line}${e.name.isEmpty ? '' : ' (${e.name})'} : ${e.message}',
                                style: TextStyle(color: AppColors.warnText, fontSize: 13),
                              ),
                            ),
                          if (p.errors.length > 30)
                            Text(
                              tr('… et {0} autres', [p.errors.length - 30]),
                              style: TextStyle(color: AppColors.warnText, fontSize: 13),
                            ),
                        ],
                      ),
                    ),
                  ],
                  if (p.preview.isNotEmpty) ...[
                    const SizedBox(height: 12),
                    for (final a in p.preview.take(8))
                      Padding(
                        padding: const EdgeInsets.symmetric(vertical: 4),
                        child: Row(
                          children: [
                            Expanded(
                              child: Text(
                                a.name,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: const TextStyle(fontWeight: FontWeight.w700),
                              ),
                            ),
                            Text(
                              tr('{0} · {1} en stock', [moneyShort(a.price), qty(a.stock)]),
                              style: TextStyle(color: AppColors.muted, fontSize: 13),
                            ),
                          ],
                        ),
                      ),
                    if (p.ready > 8)
                      Text(
                        tr('… et {0} autres', [p.ready - 8]),
                        style: TextStyle(color: AppColors.muted, fontSize: 13),
                      ),
                  ],
                  const SizedBox(height: 14),
                  BusyButton(
                    key: const Key('import_confirm'),
                    label: p.ready == 0
                        ? tr('Rien à importer')
                        : (p.ready > 1
                              ? tr('Importer {0} articles', [p.ready])
                              : tr('Importer {0} article', [p.ready])),
                    busy: _busy == 'import',
                    onPressed: p.ready == 0 || _busy != null ? null : _import,
                  ),
                ],
              ),
            ),
          ],
        ],
      ),
    );
  }
}

class _Step extends StatelessWidget {
  const _Step({required this.n, required this.title, required this.text, this.action});
  final int n;
  final String title;
  final String text;
  final Widget? action;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.only(bottom: 12),
    child: Glass(
      radius: 20,
      padding: const EdgeInsets.all(16),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          CircleAvatar(
            radius: 15,
            backgroundColor: AppColors.green,
            child: Text(
              '$n',
              style: TextStyle(color: AppColors.onGreen, fontWeight: FontWeight.w800),
            ),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Text(title, style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w800)),
                const SizedBox(height: 4),
                Text(text, style: TextStyle(color: AppColors.muted)),
                if (action != null) ...[
                  const SizedBox(height: 10),
                  Align(alignment: Alignment.centerLeft, child: action),
                ],
              ],
            ),
          ),
        ],
      ),
    ),
  );
}

class _Spin extends StatelessWidget {
  const _Spin({this.light = false});
  final bool light;

  @override
  Widget build(BuildContext context) => SizedBox(
    width: 18,
    height: 18,
    child: CircularProgressIndicator(strokeWidth: 2.2, color: light ? Colors.white : null),
  );
}
