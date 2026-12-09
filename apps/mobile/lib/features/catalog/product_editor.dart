import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../auth/auth_controller.dart' show authProvider;
import '../auth/pin_screen.dart' show confirmSensitive;
import '../../core/api/api_client.dart';
import '../../core/format.dart';
import '../../core/glass.dart';
import '../../core/models.dart';
import '../../core/permissions.dart';
import '../../core/providers.dart';
import '../../core/theme.dart';
import '../../core/trades.dart';
import '../../core/widgets.dart';
import '../../core/op_key.dart';
import 'variants_screen.dart' show variantTitleFor;
import 'barcode_scanner.dart';
import 'categories_screen.dart' show pickOrCreateCategory;
import 'product_photo.dart';
import '../../core/i18n.dart';

/// Fiche produit complète : création ([productId] null) ou modification.
class ProductEditorScreen extends ConsumerStatefulWidget {
  const ProductEditorScreen({super.key, this.productId, this.initialBarcode, this.initialService = false});
  final String? productId;

  /// Code scanné inconnu : la fiche s'ouvre avec ce code déjà rempli.
  final String? initialBarcode;

  /// Nouvelle fiche de type « Service » (prestation).
  final bool initialService;

  @override
  ConsumerState<ProductEditorScreen> createState() => _ProductEditorScreenState();
}

class _ProductEditorScreenState extends ConsumerState<ProductEditorScreen> {
  final _op = OpKey(); // même clé à chaque essai : pas de doublon
  final _nameFocus = FocusNode();

  /// Saisie en rafale : articles ajoutés depuis l'ouverture de la fiche.
  int _added = 0;

  /// Le dernier code-barres venait du scanner : on rouvre le scanner pour l'article suivant.
  bool _scanned = false;

  /// « Ajouter et suivant » : seulement à la création depuis le stock (pas depuis un scan en caisse).
  bool get _canChain => !_editing && widget.initialBarcode == null;
  final _name = TextEditingController();
  final _price = TextEditingController();
  final _cost = TextEditingController();
  final _barcode = TextEditingController();
  final _sku = TextEditingController();
  final _threshold = TextEditingController(text: '5');
  final _wPrice = TextEditingController();
  final _wQty = TextEditingController();
  final _qty = TextEditingController(); // nouveau produit : quantité déjà en stock
  // Conditionnement : vendu ou acheté aussi au carton, au sac…
  bool _pack = false;
  String _packName = packNames.first;
  final _packSize = TextEditingController();
  final _packPrice = TextEditingController();
  // Selon le métier : suppléments (restaurant), péremption (alimentation), IMEI et garantie (téléphonie)
  final _extras = <ProductExtra>[];
  final _extraName = TextEditingController();
  final _extraPrice = TextEditingController();
  DateTime? _expires;
  bool _expiryChanged = false;
  bool _trackSerial = false;
  final _warranty = TextEditingController();
  bool _isService = false;

  /// « Plus d'options » ouvert : toujours en modification ; à la création, seulement si besoin.
  late bool _more = widget.productId != null || widget.initialBarcode != null || widget.initialService;
  int? _duration; // prestations : durée d'un rendez-vous
  String _unit = 'pièce';
  bool _trackStock = true;
  bool _published = true; // nouveau produit : visible dans la boutique en ligne
  final _webDesc = TextEditingController();
  final _comparePrice = TextEditingController();
  bool _featured = false;
  bool _wholesale = false;
  Category? _category;

  /// Galerie : photos en ligne (fileId) ou choisies, pas encore envoyées (picked). La première est la principale.
  List<GalleryPhoto> _photos = [];
  List<String> _serverPhotos = const [];
  bool _loaded = false;
  bool _busy = false;

  /// Fiche chargée (modification) : variante ou modèle à variantes.
  Product? _product;
  final _errors = <String, String>{};

  bool get _editing => widget.productId != null;

  /// Le propriétaire et ceux qui voient les coûts : prix d'achat demandé (et obligatoire pour un article).
  bool get _seesCosts => seesCosts(ref.watch(currentBusinessProvider).value?.permissions ?? const []);

  /// Métier où l'unité compte autant que le prix (mètre de câble, sac de ciment, kilo de riz).
  bool get _unitFirst {
    final c = ref.watch(authProvider).value?.business?.category;
    return c == 'quincaillerie' || c == 'alimentation';
  }

  @override
  void initState() {
    super.initState();
    _barcode.text = widget.initialBarcode ?? '';
    _isService = widget.initialService;
    if (!_editing) {
      _loaded = true;
      return;
    }
    Future(() async {
      final p = await ref.read(productProvider(widget.productId!).future);
      final cats = await ref.read(categoriesProvider.future);
      if (!mounted) return;
      setState(() {
        _product = p;
        _name.text = p.name;
        _price.text = '${p.price}';
        _cost.text = p.cost == 0 ? '' : '${p.cost}';
        _barcode.text = p.barcode ?? '';
        _sku.text = p.sku ?? '';
        _threshold.text = '${p.lowStockThreshold}';
        _isService = p.isService;
        _duration = p.durationMinutes;
        _unit = p.unit;
        _trackStock = p.trackStock;
        _wholesale = p.hasWholesale;
        _published = p.published;
        _webDesc.text = p.description ?? '';
        _comparePrice.text = p.comparePrice == null ? '' : '${p.comparePrice}';
        _featured = p.featured;
        _extras.addAll(p.extras);
        _expires = p.expiresOn;
        _trackSerial = p.trackSerial;
        _warranty.text = (p.warrantyMonths ?? 0) > 0 ? '${p.warrantyMonths}' : '';
        _pack = p.hasPack;
        if (p.hasPack) {
          _packName = p.packName!;
          _packSize.text = qty(p.packSize!);
          // Prix du carton : celui du prix de gros quand il démarre au carton
          if (p.hasWholesale && p.wholesaleMinQty == p.packSize) {
            _packPrice.text = '${(p.wholesalePrice! * p.packSize!).round()}';
          }
        }
        if (p.hasWholesale) {
          _wPrice.text = '${p.wholesalePrice}';
          _wQty.text = qty(p.wholesaleMinQty!);
        }
        _category = cats.where((c) => c.id == p.categoryId).firstOrNull;
        _serverPhotos = p.images.isEmpty && p.imageFileId != null ? [p.imageFileId!] : p.images;
        _photos = [for (final f in _serverPhotos) GalleryPhoto(fileId: f)];
        _loaded = true;
      });
    });
  }

  /// « -20 % affiché » quand l'ancien prix dépasse le prix de vente.
  String? _promoHint() {
    final was = int.tryParse(_comparePrice.text) ?? 0;
    final now = int.tryParse(_price.text.replaceAll(' ', '')) ?? 0;
    if (was == 0) return tr('Vide : pas de promo');
    if (now <= 0 || was <= now) return tr('Doit être plus élevé que le prix de vente');
    return tr('Les clients verront -{0} %', [((1 - now / was) * 100).round()]);
  }

  @override
  void dispose() {
    for (final c in [
      _webDesc,
      _comparePrice,
      _name,
      _price,
      _cost,
      _barcode,
      _sku,
      _threshold,
      _wPrice,
      _wQty,
      _qty,
      _packSize,
      _packPrice,
      _extraName,
      _extraPrice,
      _warranty,
    ]) {
      c.dispose();
    }
    _nameFocus.dispose();
    super.dispose();
  }

  int? _int(TextEditingController c) => int.tryParse(c.text.replaceAll(' ', ''));

  Future<void> _scan() async {
    final code = await ref.read(barcodeScannerProvider)(context);
    if (code != null) {
      setState(() {
        _barcode.text = code;
        _scanned = true;
        _more = true;
      });
    }
  }

  /// Fiche vidée pour l'article suivant ; la catégorie, l'unité et les réglages restent.
  void _resetForNext() {
    setState(() {
      for (final c in [_name, _price, _cost, _qty, _barcode, _sku, _wPrice, _wQty, _packSize, _packPrice, _warranty]) {
        c.clear();
      }
      _photos = [];
      _serverPhotos = const [];
      _extras.clear();
      _expires = null;
      _errors.clear();
      _busy = false;
    });
    _nameFocus.requestFocus();
  }

  Future<void> _save({bool thenVariants = false, bool thenNext = false}) async {
    final price = _int(_price);
    final cost = _int(_cost) ?? 0;
    var wPrice = _int(_wPrice);
    var wQty = double.tryParse(_wQty.text.replaceAll(',', '.').replaceAll(' ', ''));
    final packSize = double.tryParse(_packSize.text.replaceAll(',', '.').replaceAll(' ', ''));
    final packPrice = _int(_packPrice);
    var wholesale = _wholesale;
    // Prix du carton : devient le prix de gros à partir d'un carton
    if (_pack && packSize != null && packSize > 1 && packPrice != null) {
      wholesale = true;
      wPrice = (packPrice / packSize).round();
      wQty = packSize;
    }
    setState(() {
      _errors.clear();
      if (_category == null && !(_product?.isVariant ?? false)) _errors['category'] = tr('Choisissez une catégorie');
      if (_seesCosts && !_isService && (_int(_cost) ?? 0) <= 0) {
        _errors['cost'] = tr('Indiquez le prix d’achat : il sert à calculer vos bénéfices');
      }
      if (_name.text.trim().isEmpty) _errors['name'] = tr('Donnez un nom');
      if (price == null) _errors['price'] = tr('Indiquez le prix de vente');
      // Nouvel article suivi en stock : la quantité est obligatoire (0 si on n'en a pas encore)
      if (!_editing && !_isService && _trackStock) {
        final raw = _qty.text.replaceAll(',', '.').replaceAll(' ', '');
        final q = double.tryParse(raw);
        if (raw.isEmpty) {
          _errors['qty'] = tr('Obligatoire (0 si aucun)');
        } else if (q == null || q < 0) {
          _errors['qty'] = tr('Quantité invalide');
        }
      }
      if (_pack && !_isService && (packSize == null || packSize <= 1)) {
        _errors['packSize'] = tr('Plus de 1');
      }
      if (_pack && packSize != null && packPrice != null && price != null && packPrice >= price * packSize) {
        _errors['packPrice'] = tr('Moins cher que {0} (à la pièce)', [moneyShort((price * packSize).round())]);
      }
      if (wholesale && !(_pack && packPrice != null)) {
        if (wPrice == null) _errors['wPrice'] = tr('Prix de gros');
        if (wQty == null || wQty <= 0) _errors['wQty'] = tr('Quantité minimale');
        if (wPrice != null && price != null && wPrice >= price) {
          _errors['wPrice'] = tr('Doit être inférieur au prix normal');
        }
      }
    });
    if (_errors.isNotEmpty) {
      if (_errors.keys.any((k) => k.startsWith('w') || k.startsWith('pack'))) setState(() => _more = true);
      return;
    }
    final initialQty = _editing || _isService || !_trackStock
        ? 0.0
        : double.tryParse(_qty.text.replaceAll(',', '.').replaceAll(' ', '')) ?? 0;

    final draft = ProductDraft(
      name: _name.text,
      price: price!,
      cost: cost,
      categoryId: _category?.id,
      isService: _isService,
      durationMinutes: _duration,
      unit: _unit,
      barcode: _barcode.text,
      sku: _sku.text,
      trackStock: _trackStock,
      published: _published,
      description: _webDesc.text,
      comparePrice: int.tryParse(_comparePrice.text) ?? 0,
      featured: _featured,
      lowStockThreshold: _int(_threshold) ?? 5,
      wholesalePrice: wholesale ? wPrice : null,
      wholesaleMinQty: wholesale ? wQty : null,
      packName: _pack ? _packName : null,
      packSize: _pack ? packSize : null,
      extras: List.of(_extras),
      expiresOn: _expires,
      clearExpiry: _expiryChanged && _expires == null,
      warrantyMonths: _int(_warranty) ?? 0,
      trackSerial: _trackSerial,
    );
    setState(() => _busy = true);
    final repo = ref.read(repoProvider);
    try {
      final saved = await repo.saveProduct(
        draft,
        id: widget.productId,
        key: widget.productId == null ? _op.of(draft.toJson()) : null,
      );
      if (initialQty > 0 && !thenVariants) {
        try {
          await repo.addStock(saved.id, initialQty, unitCost: cost > 0 ? cost : null);
        } catch (_) {
          if (mounted) showInfo(context, tr('Produit ajouté, mais le stock n’a pas pu être enregistré'));
        }
      }
      try {
        await syncGallery(repo, saved.id, server: _serverPhotos, wanted: _photos);
      } catch (_) {
        if (mounted) showInfo(context, tr('Produit enregistré, mais les photos n’ont pas toutes été envoyées'));
      }
      refreshBusinessData(ref);
      ref.invalidate(categoriesProvider);
      if (_editing) ref.invalidate(productProvider(widget.productId!));
      if (!mounted) return;
      if (thenVariants) {
        // Nouveau produit : on enchaîne sur ses tailles, couleurs…
        context.pushReplacement('/products/${saved.id}/variants');
        return;
      }
      if (thenNext && _canChain) {
        _added++;
        showInfo(context, tr('« {0} » ajouté. Au suivant !', [saved.name]));
        final scanAgain = _scanned;
        _resetForNext();
        // Scan en continu : on scanne l'article suivant tout de suite
        if (scanAgain) await _scan();
        return;
      }
      showInfo(context, _editing ? tr('Fiche enregistrée') : tr('Produit ajouté'));
      _leave(saved);
    } on ApiException catch (e) {
      if (!mounted) return;
      setState(() => _busy = false);
      if (e.code == 'CONFLICT') {
        final d = e.details;
        final field = d is Map && d['field'] is String
            ? d['field'] as String
            : (e.message.startsWith('Ce code-barres') ? 'barcode' : 'sku');
        setState(() => _errors[field] = e.message);
      } else {
        showError(context, e);
      }
    }
  }

  void _addExtra() {
    final name = _extraName.text.trim();
    if (name.isEmpty) return;
    setState(() {
      _extras.removeWhere((e) => e.name.toLowerCase() == name.toLowerCase());
      _extras.add(ProductExtra(name, _int(_extraPrice) ?? 0));
      _extraName.clear();
      _extraPrice.clear();
    });
  }

  /// Catégories du commerce en pastilles, « + Nouvelle » pour en créer une sans quitter la fiche.
  Widget _categoryPicker() {
    final cats = ref.watch(categoriesProvider).value ?? const <Category>[];
    final error = _errors['category'];
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        const SizedBox(height: 12),
        Text(
          tr('Catégorie *'),
          style: TextStyle(fontWeight: FontWeight.w800, fontSize: 13.5, color: error != null ? AppColors.danger : null),
        ),
        const SizedBox(height: 6),
        Wrap(
          spacing: 6,
          runSpacing: 6,
          children: [
            for (final c in cats)
              Pill(
                key: Key('pCat_${c.id}'),
                label: c.name,
                selected: _category?.id == c.id,
                onTap: () => setState(() {
                  _category = c;
                  _errors.remove('category');
                }),
              ),
            Pill(
              key: const Key('pCat_new'),
              label: tr('Nouvelle'),
              icon: Icons.add_rounded,
              selected: false,
              onTap: () async {
                final c = await pickOrCreateCategory(context, ref, selected: _category);
                if (c != null && c.id.isNotEmpty) {
                  setState(() {
                    _category = c;
                    _errors.remove('category');
                  });
                }
              },
            ),
          ],
        ),
        if (error != null) ...[
          const SizedBox(height: 6),
          Text(
            error,
            key: const Key('pCat_error'),
            style: TextStyle(color: AppColors.danger, fontWeight: FontWeight.w600, fontSize: 12.5),
          ),
        ],
      ],
    );
  }

  /// Suppléments, péremption, IMEI et garantie : utiles selon le métier.
  Widget _tradeFields(List<TextInputFormatter> digits) {
    final business = ref.watch(currentBusinessProvider).value;
    final cat = business != null ? business.category : ref.watch(authProvider).value?.business?.category;
    // Champs du métier ; un champ déjà rempli reste visible (produit repris d'un autre métier)
    final extras = tradeShows(cat, TradeField.extras) || _extras.isNotEmpty;
    final expiry = tradeShows(cat, TradeField.expiry) || _expires != null;
    final serial = tradeShows(cat, TradeField.serial) || _trackSerial || _warranty.text.isNotEmpty;
    if (!extras && !expiry && !serial) return const SizedBox.shrink();
    final heading = TextStyle(fontWeight: FontWeight.w800, color: AppColors.ink);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (extras) ...[
          const SizedBox(height: 12),
          Text(
            cat == 'restaurant' ? tr('Suppléments et options') : tr('Suppléments et options (restaurant…)'),
            style: heading,
          ),
          const SizedBox(height: 6),
          if (_extras.isNotEmpty)
            Wrap(
              spacing: 6,
              runSpacing: 6,
              children: [
                for (final e in _extras)
                  InputChip(
                    label: Text('${e.name} · ${e.price == 0 ? 'offert' : '+${moneyShort(e.price)}'}'),
                    onDeleted: () => setState(() => _extras.remove(e)),
                  ),
              ],
            ),
          const SizedBox(height: 6),
          Row(
            children: [
              Expanded(
                flex: 3,
                child: TextField(
                  key: const Key('pExtraName'),
                  controller: _extraName,
                  textCapitalization: TextCapitalization.sentences,
                  onSubmitted: (_) => _addExtra(),
                  decoration: InputDecoration(labelText: tr('Ex. Œuf, Sauce, Grande portion'), isDense: true),
                ),
              ),
              const SizedBox(width: 8),
              Expanded(
                flex: 2,
                child: TextField(
                  key: const Key('pExtraPrice'),
                  controller: _extraPrice,
                  keyboardType: TextInputType.number,
                  inputFormatters: digits,
                  decoration: InputDecoration(labelText: tr('+ Prix'), suffixText: 'F', isDense: true),
                ),
              ),
              IconButton(
                key: const Key('pExtraAdd'),
                tooltip: tr('Ajouter le supplément'),
                onPressed: _addExtra,
                icon: Icon(Icons.add_circle_rounded, color: AppColors.green),
              ),
            ],
          ),
        ],
        if (expiry) ...[
          const SizedBox(height: 14),
          InkWell(
            key: const Key('pExpiry'),
            borderRadius: BorderRadius.circular(14),
            onTap: () async {
              final now = DateTime.now();
              final d = await showDatePicker(
                context: context,
                initialDate: _expires ?? now.add(const Duration(days: 30)),
                firstDate: now.subtract(const Duration(days: 365)),
                lastDate: now.add(const Duration(days: 365 * 10)),
                helpText: tr('Date de péremption'),
              );
              if (d != null) {
                setState(() {
                  _expires = d;
                  _expiryChanged = true;
                });
              }
            },
            child: InputDecorator(
              decoration: InputDecoration(
                labelText: tr('Date de péremption (alimentation…)'),
                prefixIcon: const Icon(Icons.event_busy_rounded),
                suffixIcon: _expires == null
                    ? null
                    : IconButton(
                        tooltip: tr('Retirer la date'),
                        icon: const Icon(Icons.close_rounded),
                        onPressed: () => setState(() {
                          _expires = null;
                          _expiryChanged = true;
                        }),
                      ),
              ),
              child: Text(_expires == null ? tr('Aucune') : longDate(_expires!)),
            ),
          ),
        ],
        if (serial) ...[
          const SizedBox(height: 6),
          SwitchListTile(
            key: const Key('pSerial'),
            contentPadding: EdgeInsets.zero,
            value: _trackSerial,
            onChanged: (v) => setState(() => _trackSerial = v),
            title: Text(tr('IMEI / numéro de série à la vente'), style: TextStyle(fontWeight: FontWeight.w700)),
            subtitle: Text(tr('Téléphones, appareils : le numéro est noté sur le reçu')),
          ),
          TextField(
            key: const Key('pWarranty'),
            controller: _warranty,
            keyboardType: TextInputType.number,
            inputFormatters: digits,
            decoration: InputDecoration(
              labelText: tr('Garantie (facultatif)'),
              suffixText: 'mois',
              prefixIcon: Icon(Icons.verified_user_rounded),
            ),
          ),
        ],
      ],
    );
  }

  /// Retour à l'écran précédent (ou au stock si la fiche a été ouverte directement).
  void _leave(Product? result) => context.canPop() ? context.pop(result) : context.go('/stock');

  Future<void> _delete() async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(tr('Supprimer « {0} » ?', [_name.text])),
        content: Text(
          tr('Il disparaît du catalogue et de la caisse. Les ventes et factures passées gardent son nom et son prix.'),
        ),
        actions: dialogActions([
          CancelButton(onPressed: () => Navigator.pop(ctx, false)),
          ConfirmButton(danger: true, label: tr('Supprimer'), onPressed: () => Navigator.pop(ctx, true)),
        ]),
      ),
    );
    if (ok != true || !mounted) return;
    if (!await confirmSensitive(context, ref, action: tr('Supprimer le produit'))) return;
    if (!mounted) return;
    setState(() => _busy = true);
    try {
      await ref.read(repoProvider).deleteProduct(widget.productId!);
      refreshBusinessData(ref);
      ref.invalidate(categoriesProvider);
      if (!mounted) return;
      showInfo(context, tr('Produit supprimé'));
      _leave(null);
    } catch (e) {
      if (mounted) {
        setState(() => _busy = false);
        showError(context, e);
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final price = _int(_price) ?? 0;
    final cost = _int(_cost) ?? 0;
    final margin = price - cost;
    final digits = [FilteringTextInputFormatter.digitsOnly];
    return AuroraScaffold(
      maxContentWidth: 760, // formulaire : largeur confortable sur grand écran
      appBar: AppBar(
        title: Text(
          _editing ? tr('Fiche produit') : tr('Nouveau produit'),
          style: const TextStyle(fontWeight: FontWeight.w800),
        ),
        actions: [
          if (_editing)
            IconButton(
              key: const Key('product_status'),
              tooltip: tr('Statut WhatsApp'),
              onPressed: () => context.push('/status?ids=${widget.productId}'),
              icon: const Icon(Icons.auto_awesome_rounded),
            ),
          if (_editing) TrashButton(tooltip: tr('Supprimer le produit'), onPressed: _busy ? null : _delete),
        ],
      ),
      body: !_loaded
          ? const Center(child: CircularProgressIndicator())
          : Column(
              children: [
                Expanded(
                  child: ListView(
                    padding: const EdgeInsets.fromLTRB(16, 0, 16, 16),
                    children: [
                      _Section(
                        title: _editing ? tr('Produit') : tr('L’essentiel'),
                        children: [
                          PhotoGallery(
                            name: _name.text,
                            photos: _photos,
                            onChanged: (list) => setState(() => _photos = list),
                          ),
                          const SizedBox(height: 12),
                          if (_product?.isVariant ?? false)
                            Padding(
                              padding: const EdgeInsets.only(bottom: 10),
                              child: OutlinedButton.icon(
                                key: const Key('open_parent'),
                                onPressed: () => context.push('/products/${_product!.parentId}/variants'),
                                icon: const Icon(Icons.style_rounded),
                                label: Text(
                                  tr('Variante « {0} » : voir toutes les variantes', [_product!.variantLabel]),
                                ),
                              ),
                            ),
                          // Beaucoup d'articles à créer : l'import Excel va plus vite
                          if (_canChain && _added == 0)
                            Padding(
                              padding: const EdgeInsets.only(bottom: 10),
                              child: InkWell(
                                key: const Key('pImportHint'),
                                borderRadius: BorderRadius.circular(12),
                                onTap: () => context.push('/products/import'),
                                child: Padding(
                                  padding: const EdgeInsets.symmetric(vertical: 4),
                                  child: Row(
                                    children: [
                                      Icon(Icons.upload_file_rounded, size: 18, color: AppColors.green),
                                      const SizedBox(width: 6),
                                      Expanded(
                                        child: Text(
                                          tr('Beaucoup d’articles ? Importez-les depuis Excel'),
                                          style: TextStyle(color: AppColors.green, fontWeight: FontWeight.w700),
                                        ),
                                      ),
                                    ],
                                  ),
                                ),
                              ),
                            ),
                          if (_added > 0)
                            Padding(
                              padding: const EdgeInsets.only(bottom: 10),
                              child: Text(
                                _added == 1
                                    ? tr('1 article ajouté. Le suivant :')
                                    : tr('{0} articles ajoutés. Le suivant :', [_added]),
                                key: const Key('pAddedCount'),
                                style: TextStyle(color: AppColors.green, fontWeight: FontWeight.w800),
                              ),
                            ),
                          TextField(
                            key: const Key('pName'),
                            controller: _name,
                            focusNode: _nameFocus,
                            textInputAction: TextInputAction.next,
                            // Le nom d'une variante suit celui de son modèle
                            enabled: !(_product?.isVariant ?? false),
                            textCapitalization: TextCapitalization.sentences,
                            decoration: InputDecoration(labelText: tr('Nom'), errorText: _errors['name']),
                          ),
                          const SizedBox(height: 10),
                          Row(
                            children: [
                              Expanded(
                                child: TextField(
                                  key: const Key('pPrice'),
                                  controller: _price,
                                  keyboardType: TextInputType.number,
                                  textInputAction: TextInputAction.next,
                                  inputFormatters: digits,
                                  onChanged: (_) => setState(() {}),
                                  decoration: InputDecoration(
                                    labelText: tr('Prix de vente'),
                                    suffixText: 'F',
                                    errorText: _errors['price'],
                                  ),
                                ),
                              ),
                              if (!_editing && !_isService && _trackStock) ...[
                                const SizedBox(width: 10),
                                Expanded(
                                  child: TextField(
                                    key: const Key('pQty'),
                                    controller: _qty,
                                    keyboardType: const TextInputType.numberWithOptions(decimal: true),
                                    textInputAction: _seesCosts ? TextInputAction.next : TextInputAction.done,
                                    // Sans prix d'achat à saisir, Entrée ajoute et passe au suivant
                                    onSubmitted: _seesCosts ? null : (_) => _save(thenNext: _canChain),
                                    onChanged: (_) =>
                                        _errors.containsKey('qty') ? setState(() => _errors.remove('qty')) : null,
                                    decoration: InputDecoration(
                                      labelText: tr('En stock *'),
                                      suffixText: _unit,
                                      hintText: tr('Ex. 10'),
                                      errorText: _errors['qty'],
                                      errorMaxLines: 2,
                                    ),
                                  ),
                                ),
                              ],
                            ],
                          ),
                          // Prix d'achat : obligatoire pour un article (sans lui, pas de bénéfice juste)
                          if (_seesCosts) ...[
                            const SizedBox(height: 10),
                            TextField(
                              key: const Key('pCost'),
                              controller: _cost,
                              keyboardType: TextInputType.number,
                              inputFormatters: digits,
                              textInputAction: TextInputAction.done,
                              // Entrée : ajoute et passe à l'article suivant (saisie rapide au clavier)
                              onSubmitted: (_) => _save(thenNext: _canChain),
                              onChanged: (_) => setState(() => _errors.remove('cost')),
                              decoration: InputDecoration(
                                labelText: _isService ? tr('Coût (facultatif)') : tr('Prix d’achat *'),
                                suffixText: 'F',
                                prefixIcon: const Icon(Icons.shopping_cart_checkout_rounded),
                                helperText: price > 0 && cost > 0
                                    ? null
                                    : tr('Ce que l’article vous coûte : XIM calcule vos bénéfices avec'),
                                helperMaxLines: 2,
                                errorText: _errors['cost'],
                              ),
                            ),
                            if (price > 0 && cost > 0)
                              Padding(
                                padding: const EdgeInsets.only(top: 8),
                                child: Text(
                                  margin >= 0
                                      ? 'Bénéfice : ${moneyShort(margin)} par ${_unit == 'pièce' ? 'pièce' : _unit} (${(margin * 100 / price).round()} %)'
                                      : tr('Attention : vendu à perte ({0})', [moneyShort(-margin)]),
                                  key: const Key('pMargin'),
                                  style: TextStyle(
                                    color: margin >= 0 ? AppColors.green : AppColors.danger,
                                    fontWeight: FontWeight.w800,
                                  ),
                                ),
                              ),
                          ],
                          // Catégorie obligatoire, à portée de main (boutique en ligne et caisse rangées)
                          if (!(_product?.isVariant ?? false)) _categoryPicker(),
                          // Quincaillerie, alimentation : on choisit tout de suite au mètre, au kilo, au sac…
                          if (!_isService && _unitFirst) ...[
                            const SizedBox(height: 10),
                            Text(tr('Vendu'), style: TextStyle(color: AppColors.muted, fontSize: 12.5)),
                            const SizedBox(height: 6),
                            Wrap(
                              spacing: 6,
                              runSpacing: 6,
                              children: [
                                for (final u in const ['pièce', 'mètre', 'kg', 'litre', 'sac', 'carton', 'rouleau'])
                                  Pill(
                                    key: Key('pUnit_$u'),
                                    label: u == 'pièce'
                                        ? tr('à la pièce')
                                        : u == 'kg'
                                        ? tr('au kilo')
                                        : tr('au {0}', [u]),
                                    selected: _unit == u,
                                    onTap: () => setState(() => _unit = u),
                                  ),
                              ],
                            ),
                          ],
                        ],
                      ),
                      if (!_isService && !(_product?.isVariant ?? false)) ...[
                        const SizedBox(height: 12),
                        _VariantsCard(
                          product: _product,
                          onTap: _editing
                              ? () async {
                                  await context.push('/products/${widget.productId}/variants');
                                  if (!mounted) return;
                                  final p = await ref.refresh(productProvider(widget.productId!).future);
                                  if (mounted) setState(() => _product = p);
                                }
                              : () => _save(thenVariants: true),
                        ),
                      ],
                      const SizedBox(height: 12),
                      // Le reste est replié à la création : un débutant n'a besoin que du nom et du prix.
                      Glass(
                        radius: 22,
                        padding: EdgeInsets.zero,
                        child: InkWell(
                          key: const Key('pMore'),
                          borderRadius: BorderRadius.circular(22),
                          onTap: () => setState(() => _more = !_more),
                          child: Padding(
                            padding: const EdgeInsets.fromLTRB(16, 14, 12, 14),
                            child: Row(
                              children: [
                                Icon(Icons.tune_rounded, color: AppColors.green),
                                const SizedBox(width: 12),
                                Expanded(
                                  child: Column(
                                    crossAxisAlignment: CrossAxisAlignment.start,
                                    children: [
                                      Text(
                                        tr('Plus d’options'),
                                        style: TextStyle(fontWeight: FontWeight.w800, fontSize: 15),
                                      ),
                                      Text(
                                        tr(
                                          'Prix d’achat, unité, carton, prix de gros, catégorie, code-barres, '
                                          'suppléments, péremption, IMEI…',
                                        ),
                                        style: TextStyle(color: AppColors.muted, fontSize: 12.5),
                                      ),
                                    ],
                                  ),
                                ),
                                AnimatedRotation(
                                  turns: _more ? 0.5 : 0,
                                  duration: const Duration(milliseconds: 200),
                                  child: Icon(Icons.expand_more_rounded, color: AppColors.muted),
                                ),
                              ],
                            ),
                          ),
                        ),
                      ),
                      if (_more) ...[
                        const SizedBox(height: 12),
                        _Section(
                          title: tr('Vente et unité'),
                          children: [
                            InputDecorator(
                              decoration: InputDecoration(labelText: tr('Vendu par')),
                              child: DropdownButtonHideUnderline(
                                child: DropdownButton<String>(
                                  isDense: true,
                                  isExpanded: true,
                                  value: productUnits.contains(_unit) ? _unit : 'pièce',
                                  items: [for (final u in productUnits) colorItem(u)],
                                  onChanged: (u) => setState(() => _unit = u ?? 'pièce'),
                                ),
                              ),
                            ),
                            SwitchListTile(
                              contentPadding: EdgeInsets.zero,
                              value: _wholesale,
                              onChanged: (v) => setState(() => _wholesale = v),
                              title: Text(tr('Prix de gros'), style: TextStyle(fontWeight: FontWeight.w700)),
                              subtitle: Text(tr('Un prix plus bas à partir d’une certaine quantité')),
                            ),
                            if (_wholesale)
                              Row(
                                children: [
                                  Expanded(
                                    child: TextField(
                                      key: const Key('pWPrice'),
                                      controller: _wPrice,
                                      keyboardType: TextInputType.number,
                                      inputFormatters: digits,
                                      decoration: InputDecoration(
                                        labelText: tr('Prix de gros'),
                                        suffixText: 'F',
                                        errorText: _errors['wPrice'],
                                        errorMaxLines: 2,
                                      ),
                                    ),
                                  ),
                                  const SizedBox(width: 10),
                                  Expanded(
                                    child: TextField(
                                      key: const Key('pWQty'),
                                      controller: _wQty,
                                      keyboardType: const TextInputType.numberWithOptions(decimal: true),
                                      decoration: InputDecoration(
                                        labelText: tr('À partir de'),
                                        suffixText: _unit,
                                        errorText: _errors['wQty'],
                                      ),
                                    ),
                                  ),
                                ],
                              ),
                            if (!_isService) ...[
                              SwitchListTile(
                                key: const Key('pPack'),
                                contentPadding: EdgeInsets.zero,
                                value: _pack,
                                onChanged: (v) => setState(() => _pack = v),
                                title: Text(
                                  tr('Vendu aussi au carton, au sac…'),
                                  style: TextStyle(fontWeight: FontWeight.w700),
                                ),
                                subtitle: Text(tr('Le stock reste compté à l’unité ; la caisse propose « 1 carton »')),
                              ),
                              if (_pack) ...[
                                Row(
                                  children: [
                                    Expanded(
                                      child: InputDecorator(
                                        decoration: InputDecoration(labelText: tr('Conditionnement')),
                                        child: DropdownButtonHideUnderline(
                                          child: DropdownButton<String>(
                                            key: const Key('pPackName'),
                                            isDense: true,
                                            isExpanded: true,
                                            value: packNames.contains(_packName) ? _packName : packNames.first,
                                            items: [for (final n in packNames) colorItem(n)],
                                            onChanged: (n) => setState(() => _packName = n ?? packNames.first),
                                          ),
                                        ),
                                      ),
                                    ),
                                    const SizedBox(width: 10),
                                    Expanded(
                                      child: TextField(
                                        key: const Key('pPackSize'),
                                        controller: _packSize,
                                        keyboardType: const TextInputType.numberWithOptions(decimal: true),
                                        onChanged: (_) => setState(() {}),
                                        decoration: InputDecoration(
                                          labelText: tr('Contient'),
                                          suffixText: _unit,
                                          errorText: _errors['packSize'],
                                        ),
                                      ),
                                    ),
                                  ],
                                ),
                                const SizedBox(height: 10),
                                TextField(
                                  key: const Key('pPackPrice'),
                                  controller: _packPrice,
                                  keyboardType: TextInputType.number,
                                  inputFormatters: digits,
                                  onChanged: (_) => setState(() {}),
                                  decoration: InputDecoration(
                                    labelText: tr('Prix du {0} (facultatif)', [_packName.toLowerCase()]),
                                    suffixText: 'F',
                                    errorText: _errors['packPrice'],
                                    errorMaxLines: 2,
                                    helperText: () {
                                      final size = double.tryParse(_packSize.text.replaceAll(',', '.'));
                                      final unitPrice = _int(_price);
                                      if (size == null || size <= 1 || unitPrice == null) return null;
                                      final pp = _int(_packPrice);
                                      return pp == null
                                          ? tr('Sinon : {0} × {1} = {2}', [
                                              qty(size),
                                              moneyShort(unitPrice),
                                              moneyShort((unitPrice * size).round()),
                                            ])
                                          : 'Soit ${moneyShort((pp / size).round())} ${_unit == 'pièce' ? 'la pièce' : 'le $_unit'}';
                                    }(),
                                  ),
                                ),
                              ],
                            ],
                          ],
                        ),
                        const SizedBox(height: 12),
                        _Section(
                          title: tr('Rangement'),
                          children: [
                            Row(
                              children: [
                                for (final (service, label) in [(false, tr('Article')), (true, tr('Service'))])
                                  Expanded(
                                    child: Padding(
                                      padding: EdgeInsets.only(right: service ? 0 : 8),
                                      child: Pill(
                                        label: label,
                                        selected: _isService == service,
                                        onTap: () => setState(() => _isService = service),
                                      ),
                                    ),
                                  ),
                              ],
                            ),
                            if (_isService) ...[
                              const SizedBox(height: 12),
                              Text(
                                tr('Durée d’un rendez-vous'),
                                style: TextStyle(color: AppColors.muted, fontWeight: FontWeight.w700, fontSize: 13),
                              ),
                              const SizedBox(height: 6),
                              Wrap(
                                spacing: 6,
                                runSpacing: 6,
                                children: [
                                  for (final m in const [15, 30, 45, 60, 90, 120, 180])
                                    Pill(
                                      key: Key('pDuration$m'),
                                      label: m < 60
                                          ? tr('{0} min', [m])
                                          : '${m ~/ 60} h${m % 60 == 0 ? '' : ' ${m % 60}'}',
                                      selected: (_duration ?? 30) == m,
                                      onTap: () => setState(() => _duration = m),
                                    ),
                                ],
                              ),
                            ],
                            if (!_isService) _tradeFields(digits),
                            SwitchListTile(
                              key: const Key('pPublished'),
                              contentPadding: EdgeInsets.zero,
                              value: _published,
                              onChanged: (v) => setState(() => _published = v),
                              title: Text(
                                tr('Visible dans la boutique en ligne'),
                                style: TextStyle(fontWeight: FontWeight.w700),
                              ),
                            ),
                            if (_published) ...[
                              TextField(
                                key: const Key('pWebDesc'),
                                controller: _webDesc,
                                minLines: 2,
                                maxLines: 6,
                                maxLength: 2000,
                                textCapitalization: TextCapitalization.sentences,
                                decoration: InputDecoration(
                                  labelText: tr('Description en ligne (facultatif)'),
                                  hintText: tr('Matière, taille, conseils d’utilisation…'),
                                ),
                              ),
                              TextField(
                                key: const Key('pComparePrice'),
                                controller: _comparePrice,
                                keyboardType: TextInputType.number,
                                inputFormatters: digits,
                                onChanged: (_) => setState(() {}),
                                decoration: InputDecoration(
                                  labelText: tr('Ancien prix barré (promo)'),
                                  suffixText: 'F',
                                  helperText: _promoHint(),
                                ),
                              ),
                              SwitchListTile(
                                key: const Key('pFeatured'),
                                contentPadding: EdgeInsets.zero,
                                value: _featured,
                                onChanged: (v) => setState(() => _featured = v),
                                title: Text(tr('Coup de cœur'), style: TextStyle(fontWeight: FontWeight.w700)),
                                subtitle: Text(
                                  tr('Mis en avant en haut de la boutique'),
                                  style: TextStyle(fontSize: 12),
                                ),
                              ),
                            ],
                          ],
                        ),
                        const SizedBox(height: 12),
                        _Section(
                          title: tr('Codes'),
                          children: [
                            TextField(
                              key: const Key('pBarcode'),
                              controller: _barcode,
                              keyboardType: TextInputType.number,
                              decoration: InputDecoration(
                                labelText: tr('Code-barres'),
                                errorText: _errors['barcode'],
                                errorMaxLines: 2,
                                suffixIcon: IconButton(
                                  tooltip: tr('Scanner le code-barres'),
                                  onPressed: _scan,
                                  icon: const Icon(Icons.qr_code_scanner_rounded),
                                ),
                              ),
                            ),
                            const SizedBox(height: 10),
                            TextField(
                              key: const Key('pSku'),
                              controller: _sku,
                              textCapitalization: TextCapitalization.characters,
                              decoration: InputDecoration(
                                labelText: tr('Référence interne (facultatif)'),
                                hintText: tr('Ex. RIZ-5'),
                                errorText: _errors['sku'],
                                errorMaxLines: 2,
                              ),
                            ),
                          ],
                        ),
                        if (!_isService) ...[
                          const SizedBox(height: 12),
                          _Section(
                            title: tr('Stock'),
                            children: [
                              SwitchListTile(
                                contentPadding: EdgeInsets.zero,
                                value: _trackStock,
                                onChanged: (v) => setState(() => _trackStock = v),
                                title: Text(tr('Suivre le stock'), style: TextStyle(fontWeight: FontWeight.w700)),
                                subtitle: Text(tr('Les ventes diminuent la quantité en stock')),
                              ),
                              if (_trackStock)
                                TextField(
                                  key: const Key('pThreshold'),
                                  controller: _threshold,
                                  keyboardType: TextInputType.number,
                                  inputFormatters: digits,
                                  decoration: InputDecoration(
                                    labelText: tr('Me prévenir quand il reste'),
                                    suffixText: _unit,
                                    helperText: tr('Alerte « stock bas » sur l’accueil'),
                                  ),
                                ),
                            ],
                          ),
                        ],
                      ],
                    ],
                  ),
                ),
                Padding(
                  padding: EdgeInsets.fromLTRB(10, 4, 10, 8 + MediaQuery.paddingOf(context).bottom),
                  child: Glass(
                    radius: 28,
                    padding: const EdgeInsets.all(14),
                    child: _canChain
                        ? Row(
                            children: [
                              Expanded(
                                child: SizedBox(
                                  height: 54,
                                  child: OutlinedButton.icon(
                                    key: const Key('product_save_next'),
                                    onPressed: _busy ? null : () => _save(thenNext: true),
                                    icon: const Icon(Icons.playlist_add_rounded),
                                    label: Text(tr('Ajouter et suivant'), maxLines: 1),
                                  ),
                                ),
                              ),
                              const SizedBox(width: 10),
                              Expanded(
                                child: BusyButton(label: tr('Ajouter le produit'), busy: _busy, onPressed: _save),
                              ),
                            ],
                          )
                        : BusyButton(
                            label: _editing ? tr('Enregistrer la fiche') : tr('Ajouter le produit'),
                            busy: _busy,
                            onPressed: _save,
                          ),
                  ),
                ),
              ],
            ),
    );
  }
}

class _Section extends StatelessWidget {
  const _Section({required this.title, required this.children});
  final String title;
  final List<Widget> children;

  @override
  Widget build(BuildContext context) => Glass(
    radius: 22,
    padding: const EdgeInsets.fromLTRB(14, 12, 14, 14),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Semantics(
          header: true,
          child: Text(title, style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 15)),
        ),
        const SizedBox(height: 10),
        ...children,
      ],
    ),
  );
}

/// « Tailles, couleurs… » : ouvre les variantes du produit (à la création, enregistre d'abord).
class _VariantsCard extends ConsumerWidget {
  const _VariantsCard({required this.product, required this.onTap});
  final Product? product;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final axes = product?.variantAxes ?? const <VariantAxis>[];
    final count = axes.fold(1, (n, a) => n * a.values.length);
    return Glass(
      radius: 22,
      padding: EdgeInsets.zero,
      child: InkWell(
        key: const Key('pVariants'),
        borderRadius: BorderRadius.circular(22),
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.fromLTRB(14, 12, 10, 12),
          child: Row(
            children: [
              Container(
                width: 40,
                height: 40,
                decoration: BoxDecoration(
                  color: AppColors.softOf(const Color(0xFFF3E8FF), const Color(0xFF7C3AED)),
                  borderRadius: BorderRadius.circular(12),
                ),
                child: const Icon(Icons.style_rounded, color: Color(0xFF7C3AED)),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      axes.isEmpty
                          ? variantTitleFor(ref.watch(currentBusinessProvider).value?.category)
                          : tr('Variantes · {0}', [count]),
                      style: const TextStyle(fontWeight: FontWeight.w800),
                    ),
                    Text(
                      axes.isEmpty
                          ? tr('Le même article en plusieurs versions, chacune avec son stock')
                          : axes.map((a) => '${a.name} : ${a.values.join(', ')}').join(' · '),
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(color: AppColors.muted, fontSize: 12.5),
                    ),
                  ],
                ),
              ),
              Icon(Icons.chevron_right_rounded, color: AppColors.muted),
            ],
          ),
        ),
      ),
    );
  }
}
