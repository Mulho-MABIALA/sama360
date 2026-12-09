import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:image_picker/image_picker.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/format.dart';
import '../../core/glass.dart';
import '../../core/models.dart';
import '../../core/providers.dart';
import '../../core/theme.dart';
import '../../core/widgets.dart';
import '../catalog/product_photo.dart';
import '../sales/pay_qr_sheet.dart' show payAccountsRoute;
import 'shop_cover.dart';
import '../../core/i18n.dart';

/// Réglages de la boutique : ouverture, présentation, livraison, retrait, minimum.
class ShopSettingsScreen extends ConsumerStatefulWidget {
  const ShopSettingsScreen({super.key, this.opening = false});

  /// Ouvert depuis « Ouvrir ma boutique » : l'interrupteur est déjà activé.
  final bool opening;

  @override
  ConsumerState<ShopSettingsScreen> createState() => _ShopSettingsScreenState();
}

class _ShopSettingsScreenState extends ConsumerState<ShopSettingsScreen> {
  final _title = TextEditingController();
  final _tagline = TextEditingController();
  final _description = TextEditingController();
  String? _coverFileId;
  String? _city;
  bool _coverBusy = false;
  final _whatsapp = TextEditingController();
  final _fee = TextEditingController();
  final _zone = TextEditingController();
  final _min = TextEditingController();
  // Boutique complète
  final _announcement = TextEditingController();
  final _pauseMsg = TextEditingController();
  final _delay = TextEditingController();
  final _freeFrom = TextEditingController();
  final _policy = TextEditingController();
  final _social = {
    for (final k in const ['instagram', 'facebook', 'tiktok']) k: TextEditingController(),
  };
  final _zones = <({TextEditingController name, TextEditingController fee})>[];
  bool _zoned = false;
  bool _paused = false;
  bool _hideOut = false;
  final _pay = <String>{'cash'};
  Set<PayMethod> _accounts = {};
  Map<String, ({String open, String close})?>? _hours;
  String _slug = '';
  bool _enabled = false;
  bool _pickup = true;
  bool _delivery = true;
  bool _publishAll = false;
  bool _loaded = false;
  bool _busy = false;
  String? _phoneError;

  @override
  void initState() {
    super.initState();
    Future(() async {
      try {
        final o = await ref.read(shopProvider.future);
        final b = await ref.read(currentBusinessProvider.future);
        final s = o.settings;
        _enabled = s.enabled || widget.opening;
        _title.text = s.title ?? b.name;
        _tagline.text = s.tagline ?? '';
        _coverFileId = s.coverFileId;
        _city = b.city;
        _description.text = s.description ?? '';
        final wa = s.whatsapp ?? b.phone;
        _whatsapp.text = wa == null ? '' : editablePhone(wa.replaceAll(' ', ''), b.country);
        _pickup = s.pickup;
        _delivery = s.delivery;
        _fee.text = s.deliveryFee == 0 ? '' : '${s.deliveryFee}';
        _zone.text = s.deliveryZone ?? (b.city ?? '');
        _min.text = s.minOrder == 0 ? '' : '${s.minOrder}';
        _announcement.text = s.announcement ?? '';
        _pauseMsg.text = s.pauseMessage ?? '';
        _delay.text = s.deliveryDelay ?? '';
        _freeFrom.text = s.freeDeliveryFrom == null ? '' : '${s.freeDeliveryFrom}';
        _policy.text = s.policy ?? '';
        for (final e in _social.entries) {
          e.value.text = s.socials[e.key] ?? '';
        }
        _zoned = s.zones.isNotEmpty;
        for (final z in s.zones) {
          _zones.add((
            name: TextEditingController(text: z.name),
            fee: TextEditingController(text: z.fee == 0 ? '' : '${z.fee}'),
          ));
        }
        _paused = s.paused;
        _hideOut = s.hideOutOfStock;
        _pay
          ..clear()
          ..addAll(s.payMethods);
        _accounts = b.payAccounts.keys.toSet();
        _hours = s.hours == null ? null : Map.of(s.hours!);
        _slug = o.slug;
        // Première ouverture sans produit en ligne : proposer de tout publier
        _publishAll = widget.opening && o.publishedProducts == 0 && o.totalProducts > 0;
      } catch (e) {
        if (mounted) showError(context, e);
      }
      if (mounted) setState(() => _loaded = true);
    });
  }

  @override
  void dispose() {
    for (final c in [
      _title,
      _tagline,
      _description,
      _whatsapp,
      _fee,
      _zone,
      _min,
      _announcement,
      _pauseMsg,
      _delay,
      _freeFrom,
      _policy,
      ..._social.values,
      for (final z in _zones) ...[z.name, z.fee],
    ]) {
      c.dispose();
    }
    super.dispose();
  }

  Future<void> _save() async {
    setState(() => _phoneError = null);
    final phone = _whatsapp.text.trim().isEmpty ? null : localPhone(_whatsapp.text, ref.read(countryProvider));
    if (_whatsapp.text.trim().isNotEmpty && phone == null) {
      setState(() => _phoneError = invalidPhone(ref.read(countryProvider)));
      return;
    }
    if (!_pickup && !_delivery) return showInfo(context, tr('Proposez au moins le retrait ou la livraison'));
    final zones = [
      for (final z in _zones)
        if (z.name.text.trim().isNotEmpty) (name: z.name.text.trim(), fee: int.tryParse(z.fee.text) ?? 0),
    ];
    if (_delivery && _zoned && zones.isEmpty) return showInfo(context, tr('Ajoutez au moins une zone de livraison'));
    setState(() => _busy = true);
    try {
      final repo = ref.read(repoProvider);
      await repo.saveShopSettings(
        ShopSettings(
          enabled: _enabled,
          title: _title.text.trim(),
          tagline: _tagline.text.trim(),
          description: _description.text.trim(),
          whatsapp: phone,
          pickup: _pickup,
          delivery: _delivery,
          deliveryFee: _delivery ? int.tryParse(_fee.text) ?? 0 : 0,
          deliveryZone: _zone.text.trim(),
          minOrder: int.tryParse(_min.text) ?? 0,
          zones: _delivery && _zoned ? zones : const [],
          freeDeliveryFrom: _delivery ? int.tryParse(_freeFrom.text) : null,
          deliveryDelay: _delay.text.trim(),
          hours: _hours,
          paused: _paused,
          pauseMessage: _pauseMsg.text.trim(),
          payMethods: [
            for (final m in _payChoices())
              if (_pay.contains(m.api)) m.api,
          ],
          policy: _policy.text.trim(),
          socials: {for (final e in _social.entries) e.key: e.value.text.trim()},
          announcement: _announcement.text.trim(),
          hideOutOfStock: _hideOut,
        ),
      );
      if (_publishAll) await repo.publishProducts(published: true);
      refreshShop(ref);
      ref.invalidate(productsProvider);
      if (!mounted) return;
      showInfo(context, widget.opening ? tr('Votre boutique est en ligne !') : tr('Réglages enregistrés'));
      context.canPop() ? context.pop() : context.go('/shop');
    } catch (e) {
      if (mounted) {
        setState(() => _busy = false);
        showError(context, e);
      }
    }
  }

  /// Choisir, remplacer ou retirer la photo de couverture (envoyée tout de suite).
  Future<void> _pickCover() async {
    final action = await showModalBottomSheet<String>(
      context: context,
      useRootNavigator: true,
      showDragHandle: true,
      builder: (ctx) => SafeArea(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            ListTile(
              leading: Icon(Icons.photo_library_rounded, color: AppColors.green),
              title: Text(tr('Choisir dans la galerie')),
              onTap: () => Navigator.pop(ctx, 'gallery'),
            ),
            ListTile(
              leading: Icon(Icons.photo_camera_rounded, color: AppColors.green),
              title: Text(tr('Prendre une photo')),
              onTap: () => Navigator.pop(ctx, 'camera'),
            ),
            if (_coverFileId != null)
              ListTile(
                leading: Icon(Icons.delete_rounded, color: AppColors.danger),
                title: Text(tr('Retirer la photo'), style: TextStyle(color: AppColors.danger)),
                onTap: () => Navigator.pop(ctx, 'remove'),
              ),
            const SizedBox(height: 8),
          ],
        ),
      ),
    );
    if (action == null || !mounted) return;
    final repo = ref.read(repoProvider);
    try {
      ShopSettings saved;
      if (action == 'remove') {
        setState(() => _coverBusy = true);
        saved = await repo.deleteShopCover();
      } else {
        final photo = await ref.read(coverPhotoPickerProvider)(
          action == 'camera' ? ImageSource.camera : ImageSource.gallery,
        );
        if (photo == null) return;
        setState(() => _coverBusy = true);
        saved = await repo.uploadShopCover(photo.bytes, filename: photo.filename);
      }
      refreshShop(ref);
      if (mounted) setState(() => _coverFileId = saved.coverFileId);
    } catch (e) {
      if (mounted) showError(context, e);
    } finally {
      if (mounted) setState(() => _coverBusy = false);
    }
  }

  Widget _vitrine() {
    final headline = _tagline.text.trim().isNotEmpty
        ? _tagline.text.trim()
        : (_title.text.trim().isEmpty ? tr('Ma boutique') : _title.text.trim());
    return _Section(
      title: tr('Votre vitrine'),
      subtitle: tr('Le haut de votre page, ce que vos clients voient en premier'),
      children: [
        Stack(
          children: [
            ShopCover(
              key: const Key('shopCoverPreview'),
              headline: headline,
              coverFileId: _coverFileId,
              kicker: _city ?? _title.text.trim(),
              subtitle: _description.text.trim(),
              height: 250,
              radius: 20,
              bottom: ShopCoverButton(label: tr('Découvrir la boutique')),
            ),
            if (_coverBusy)
              const Positioned.fill(
                child: ColoredBox(
                  color: Color(0x66000000),
                  child: Center(child: CircularProgressIndicator(color: Colors.white)),
                ),
              ),
          ],
        ),
        const SizedBox(height: 10),
        Row(
          children: [
            Expanded(
              child: FilledButton.icon(
                key: const Key('shopCoverPick'),
                style: accentButtonStyle().copyWith(minimumSize: const WidgetStatePropertyAll(Size.fromHeight(46))),
                onPressed: _coverBusy ? null : _pickCover,
                icon: Icon(_coverFileId == null ? Icons.add_photo_alternate_rounded : Icons.photo_rounded),
                label: Text(_coverFileId == null ? tr('Ajouter une photo de couverture') : tr('Changer la photo')),
              ),
            ),
          ],
        ),
        if (_coverFileId == null)
          Padding(
            padding: const EdgeInsets.only(top: 6),
            child: Text(
              tr('Une belle photo de vos produits ou de votre boutique, en largeur.'),
              style: TextStyle(color: AppColors.muted, fontSize: 12),
            ),
          ),
        const SizedBox(height: 14),
        TextField(
          key: const Key('shopTagline'),
          controller: _tagline,
          maxLength: 120,
          textCapitalization: TextCapitalization.sentences,
          onChanged: (_) => setState(() {}),
          decoration: InputDecoration(
            labelText: tr('Phrase d’accroche'),
            hintText: tr('Ex. Des soins naturels pour chaque peau'),
            prefixIcon: Icon(Icons.format_quote_rounded),
          ),
        ),
        const SizedBox(height: 4),
        TextField(
          key: const Key('shopDescription'),
          controller: _description,
          minLines: 2,
          maxLines: 4,
          textCapitalization: TextCapitalization.sentences,
          onChanged: (_) => setState(() {}),
          decoration: InputDecoration(
            labelText: tr('Petit texte (facultatif)'),
            hintText: tr('Ex. Cosmétiques naturels, livrés partout à Dakar en 24 h'),
          ),
        ),
      ],
    );
  }

  /// Espèces + mobile money du pays.
  List<PayMethod> _payChoices() => [PayMethod.cash, ...ref.read(countryProvider).mobileMoney];

  void _addZone([String name = '', String fee = '']) =>
      _zones.add((name: TextEditingController(text: name), fee: TextEditingController(text: fee)));

  List<Widget> _zoneRows(List<TextInputFormatter> digits) => [
    for (final (i, z) in _zones.indexed)
      Padding(
        padding: const EdgeInsets.only(bottom: 8),
        child: Row(
          children: [
            Expanded(
              flex: 3,
              child: TextField(
                key: Key('zoneName$i'),
                controller: z.name,
                textCapitalization: TextCapitalization.words,
                decoration: InputDecoration(labelText: tr('Zone'), hintText: tr('Ex. Plateau')),
              ),
            ),
            const SizedBox(width: 8),
            Expanded(
              flex: 2,
              child: TextField(
                key: Key('zoneFee$i'),
                controller: z.fee,
                keyboardType: TextInputType.number,
                inputFormatters: digits,
                decoration: InputDecoration(labelText: tr('Prix'), suffixText: 'F', hintText: tr('0 = offerte')),
              ),
            ),
            IconButton(
              tooltip: tr('Retirer cette zone'),
              onPressed: () => setState(() {
                final removed = _zones.removeAt(i);
                removed.name.dispose();
                removed.fee.dispose();
              }),
              icon: const Icon(Icons.close_rounded),
            ),
          ],
        ),
      ),
    Align(
      alignment: Alignment.centerLeft,
      child: TextButton.icon(
        key: const Key('zoneAdd'),
        onPressed: () => setState(_addZone),
        icon: const Icon(Icons.add_rounded, size: 18),
        label: Text(tr('Ajouter une zone')),
      ),
    ),
  ];

  Widget _paymentSection() => _Section(
    title: tr('Paiement'),
    subtitle: tr('Ce que le client peut choisir en commandant'),
    children: [
      Wrap(
        spacing: 6,
        runSpacing: 6,
        children: [
          for (final m in _payChoices())
            FilterChip(
              key: Key('shopPay_${m.api}'),
              label: Text(m.label),
              selected: _pay.contains(m.api),
              onSelected: (v) => setState(() {
                v ? _pay.add(m.api) : _pay.remove(m.api);
                if (_pay.isEmpty) _pay.add('cash');
              }),
            ),
        ],
      ),
      if (_payChoices().any((m) => m != PayMethod.cash && _pay.contains(m.api) && !_accounts.contains(m))) ...[
        const SizedBox(height: 8),
        InkWell(
          key: const Key('shopPayAccounts'),
          onTap: () async {
            await context.push(payAccountsRoute);
            ref.invalidate(currentBusinessProvider);
            final b = await ref.read(currentBusinessProvider.future);
            if (mounted) setState(() => _accounts = b.payAccounts.keys.toSet());
          },
          child: Text(
            tr('Ajoutez vos numéros {0} pour que le client puisse payer d’avance →', [
              _payChoices()
                  .where((m) => m != PayMethod.cash && _pay.contains(m.api) && !_accounts.contains(m))
                  .map((m) => m.label)
                  .join(', '),
            ]),
            style: TextStyle(color: AppColors.green, fontWeight: FontWeight.w700, fontSize: 13),
          ),
        ),
      ],
    ],
  );

  Future<void> _pickTime(String day, bool open) async {
    final cur = _hours?[day] ?? (open: '08:00', close: '20:00');
    final parts = (open ? cur.open : cur.close).split(':');
    final t = await showTimePicker(
      context: context,
      initialTime: TimeOfDay(hour: int.parse(parts[0]), minute: int.parse(parts[1])),
      builder: (ctx, child) =>
          MediaQuery(data: MediaQuery.of(ctx).copyWith(alwaysUse24HourFormat: true), child: child!),
    );
    if (t == null) return;
    final v = '${t.hour.toString().padLeft(2, '0')}:${t.minute.toString().padLeft(2, '0')}';
    setState(() => _hours![day] = open ? (open: v, close: cur.close) : (open: cur.open, close: v));
  }

  Widget _hoursSection() => _Section(
    title: tr('Horaires'),
    subtitle: tr('Les clients voient « Ouvert maintenant » ou « Fermé »'),
    children: [
      SwitchListTile(
        key: const Key('shopHours'),
        contentPadding: EdgeInsets.zero,
        value: _hours != null,
        onChanged: (v) => setState(
          () => _hours = v
              ? {for (final d in ShopSettings.days) d: d == 'sun' ? null : (open: '08:00', close: '20:00')}
              : null,
        ),
        title: Text(tr('Afficher mes horaires'), style: TextStyle(fontWeight: FontWeight.w700)),
      ),
      if (_hours != null)
        for (final (i, d) in ShopSettings.days.indexed)
          Row(
            key: Key('hours_$d'),
            children: [
              SizedBox(
                width: 96,
                child: Text(ShopSettings.dayLabels[i], style: const TextStyle(fontWeight: FontWeight.w700)),
              ),
              Switch(
                key: Key('hoursOpen_$d'),
                value: _hours![d] != null,
                onChanged: (v) => setState(() => _hours![d] = v ? (open: '08:00', close: '20:00') : null),
              ),
              const SizedBox(width: 6),
              if (_hours![d] == null)
                Text(tr('Fermé'), style: TextStyle(color: AppColors.muted))
              else ...[
                TextButton(onPressed: () => _pickTime(d, true), child: Text(_hours![d]!.open)),
                const Text('–'),
                TextButton(onPressed: () => _pickTime(d, false), child: Text(_hours![d]!.close)),
              ],
            ],
          ),
    ],
  );

  Widget _infosSection() => _Section(
    title: tr('Infos pour les clients'),
    children: [
      TextField(
        key: const Key('shopAnnouncement'),
        controller: _announcement,
        maxLength: 160,
        decoration: InputDecoration(
          labelText: tr('Annonce en haut de la boutique'),
          hintText: tr('Ex. -10 % sur tout ce week-end'),
        ),
      ),
      TextField(
        key: const Key('shopPolicy'),
        controller: _policy,
        minLines: 2,
        maxLines: 6,
        maxLength: 3000,
        decoration: InputDecoration(
          labelText: tr('Conditions (retours, échanges)'),
          hintText: tr('Ex. Échange possible sous 7 jours avec le ticket.'),
        ),
      ),
      for (final (k, label, hint) in [
        ('instagram', tr('Instagram'), 'awa.beaute'),
        ('facebook', tr('Facebook'), tr('Lien ou nom de la page')),
        ('tiktok', tr('TikTok'), 'awa.beaute'),
      ])
        Padding(
          padding: const EdgeInsets.only(top: 8),
          child: TextField(
            key: Key('shopSocial_$k'),
            controller: _social[k],
            decoration: InputDecoration(labelText: label, hintText: hint, prefixText: k == 'facebook' ? null : '@'),
          ),
        ),
    ],
  );

  /// Changer l'adresse de la boutique : les anciens liens partagés ne marcheront plus.
  Future<void> _editAddress() async {
    final c = TextEditingController(text: _slug);
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(tr('Adresse de la boutique')),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            TextField(
              key: const Key('shopSlug'),
              controller: c,
              autofocus: true,
              decoration: const InputDecoration(prefixText: '…/s/', hintText: 'awa-beaute'),
            ),
            const SizedBox(height: 10),
            Text(
              tr('Attention : les liens déjà partagés (et vos QR codes imprimés) ne marcheront plus.'),
              style: TextStyle(color: AppColors.danger, fontSize: 12.5),
            ),
          ],
        ),
        actions: dialogActions([
          CancelButton(onPressed: () => Navigator.pop(ctx, false)),
          ConfirmButton(label: tr('Changer'), onPressed: () => Navigator.pop(ctx, true)),
        ]),
      ),
    );
    if (ok != true || c.text.trim() == _slug || !mounted) return;
    try {
      final slug = await ref.read(repoProvider).setShopAddress(c.text.trim());
      refreshShop(ref);
      if (mounted) {
        setState(() => _slug = slug);
        showInfo(context, tr('Nouvelle adresse : …/s/{0}', [slug]));
      }
    } catch (e) {
      if (mounted) showError(context, e);
    }
  }

  @override
  Widget build(BuildContext context) {
    final digits = [FilteringTextInputFormatter.digitsOnly];
    return AuroraScaffold(
      appBar: AppBar(
        title: Text(
          widget.opening ? tr('Ouvrir ma boutique') : tr('Réglages de la boutique'),
          style: const TextStyle(fontWeight: FontWeight.w800),
        ),
      ),
      body: !_loaded
          ? const Center(child: CircularProgressIndicator())
          : Column(
              children: [
                Expanded(
                  child: ListView(
                    padding: const EdgeInsets.fromLTRB(16, 0, 16, 16),
                    children: [
                      _vitrine(),
                      const SizedBox(height: 12),
                      _Section(
                        title: tr('Boutique'),
                        children: [
                          SwitchListTile(
                            key: const Key('shopEnabled'),
                            contentPadding: EdgeInsets.zero,
                            value: _enabled,
                            onChanged: (v) => setState(() => _enabled = v),
                            title: Text(tr('Boutique ouverte'), style: TextStyle(fontWeight: FontWeight.w700)),
                            subtitle: Text(
                              tr('Fermée, la page n’est plus visible et personne ne peut commander'),
                              style: TextStyle(fontSize: 12),
                            ),
                          ),
                          if (widget.opening && _publishAll)
                            CheckboxListTile(
                              key: const Key('publishAll'),
                              contentPadding: EdgeInsets.zero,
                              value: _publishAll,
                              onChanged: (v) => setState(() => _publishAll = v ?? false),
                              title: Text(tr('Mettre tous mes produits en ligne')),
                              subtitle: Text(tr('Vous pourrez en retirer ensuite'), style: TextStyle(fontSize: 12)),
                            ),
                          const SizedBox(height: 6),
                          TextField(
                            key: const Key('shopTitle'),
                            controller: _title,
                            textCapitalization: TextCapitalization.words,
                            onChanged: (_) => setState(() {}),
                            decoration: InputDecoration(labelText: tr('Nom affiché')),
                          ),
                          const SizedBox(height: 12),
                          TextField(
                            key: const Key('shopWhatsapp'),
                            controller: _whatsapp,
                            keyboardType: TextInputType.phone,
                            decoration: InputDecoration(
                              labelText: tr('Numéro WhatsApp des clients'),
                              prefixText: '+${ref.watch(countryProvider).dial} ',
                              errorText: _phoneError,
                            ),
                          ),
                          const SizedBox(height: 6),
                          ListTile(
                            key: const Key('shopAddress'),
                            contentPadding: EdgeInsets.zero,
                            leading: const Icon(Icons.link_rounded),
                            title: Text(tr('Adresse de la boutique'), style: TextStyle(fontWeight: FontWeight.w700)),
                            subtitle: Text('…/s/$_slug', style: TextStyle(color: AppColors.muted)),
                            trailing: TextButton(onPressed: _editAddress, child: Text(tr('Modifier'))),
                          ),
                          SwitchListTile(
                            key: const Key('shopPaused'),
                            contentPadding: EdgeInsets.zero,
                            value: _paused,
                            onChanged: (v) => setState(() => _paused = v),
                            title: Text(tr('Pause (congés, rupture)'), style: TextStyle(fontWeight: FontWeight.w700)),
                            subtitle: Text(
                              tr('La page reste visible, mais personne ne peut commander'),
                              style: TextStyle(fontSize: 12),
                            ),
                          ),
                          if (_paused)
                            TextField(
                              key: const Key('shopPauseMsg'),
                              controller: _pauseMsg,
                              maxLength: 200,
                              decoration: InputDecoration(
                                labelText: tr('Message aux clients'),
                                hintText: tr('Ex. En congés, de retour le 15 janvier'),
                              ),
                            ),
                          SwitchListTile(
                            key: const Key('shopHideOut'),
                            contentPadding: EdgeInsets.zero,
                            value: _hideOut,
                            onChanged: (v) => setState(() => _hideOut = v),
                            title: Text(
                              tr('Masquer les produits épuisés'),
                              style: TextStyle(fontWeight: FontWeight.w700),
                            ),
                            subtitle: Text(
                              tr('Sinon ils restent visibles avec « Rupture de stock »'),
                              style: TextStyle(fontSize: 12),
                            ),
                          ),
                        ],
                      ),
                      const SizedBox(height: 12),
                      _Section(
                        title: tr('Livraison et retrait'),
                        children: [
                          SwitchListTile(
                            key: const Key('shopPickup'),
                            contentPadding: EdgeInsets.zero,
                            value: _pickup,
                            onChanged: (v) => setState(() => _pickup = v),
                            title: Text(tr('Retrait en boutique'), style: TextStyle(fontWeight: FontWeight.w700)),
                          ),
                          SwitchListTile(
                            key: const Key('shopDelivery'),
                            contentPadding: EdgeInsets.zero,
                            value: _delivery,
                            onChanged: (v) => setState(() => _delivery = v),
                            title: Text(tr('Livraison'), style: TextStyle(fontWeight: FontWeight.w700)),
                          ),
                          if (_delivery) ...[
                            const SizedBox(height: 6),
                            Wrap(
                              spacing: 6,
                              children: [
                                Pill(
                                  key: const Key('shopOnePrice'),
                                  label: tr('Un seul prix'),
                                  selected: !_zoned,
                                  onTap: () => setState(() => _zoned = false),
                                ),
                                Pill(
                                  key: const Key('shopByZone'),
                                  label: tr('Prix par zone'),
                                  selected: _zoned,
                                  onTap: () => setState(() {
                                    _zoned = true;
                                    if (_zones.isEmpty) _addZone(_zone.text.trim(), _fee.text);
                                  }),
                                ),
                              ],
                            ),
                            const SizedBox(height: 8),
                            if (_zoned)
                              ..._zoneRows(digits)
                            else
                              Row(
                                children: [
                                  Expanded(
                                    child: TextField(
                                      key: const Key('shopFee'),
                                      controller: _fee,
                                      keyboardType: TextInputType.number,
                                      inputFormatters: digits,
                                      decoration: InputDecoration(
                                        labelText: tr('Frais de livraison'),
                                        suffixText: 'F',
                                        helperText: tr('Vide : offerte'),
                                      ),
                                    ),
                                  ),
                                  const SizedBox(width: 10),
                                  Expanded(
                                    child: TextField(
                                      key: const Key('shopZone'),
                                      controller: _zone,
                                      decoration: InputDecoration(labelText: tr('Zone'), hintText: tr('Ex. Dakar')),
                                    ),
                                  ),
                                ],
                              ),
                            const SizedBox(height: 12),
                            Row(
                              children: [
                                Expanded(
                                  child: TextField(
                                    key: const Key('shopFreeFrom'),
                                    controller: _freeFrom,
                                    keyboardType: TextInputType.number,
                                    inputFormatters: digits,
                                    decoration: InputDecoration(
                                      labelText: tr('Livraison offerte dès'),
                                      suffixText: 'F',
                                      helperText: tr('Facultatif'),
                                    ),
                                  ),
                                ),
                                const SizedBox(width: 10),
                                Expanded(
                                  child: TextField(
                                    key: const Key('shopDelay'),
                                    controller: _delay,
                                    decoration: InputDecoration(
                                      labelText: tr('Délai'),
                                      hintText: tr('Ex. Livré en 24 h'),
                                    ),
                                  ),
                                ),
                              ],
                            ),
                          ],
                          const SizedBox(height: 12),
                          TextField(
                            key: const Key('shopMin'),
                            controller: _min,
                            keyboardType: TextInputType.number,
                            inputFormatters: digits,
                            decoration: InputDecoration(
                              labelText: tr('Commande minimum (facultatif)'),
                              suffixText: 'F',
                            ),
                          ),
                        ],
                      ),
                      const SizedBox(height: 12),
                      _paymentSection(),
                      const SizedBox(height: 12),
                      _hoursSection(),
                      const SizedBox(height: 12),
                      _infosSection(),
                    ],
                  ),
                ),
                Padding(
                  padding: EdgeInsets.fromLTRB(10, 4, 10, 8 + MediaQuery.paddingOf(context).bottom),
                  child: Glass(
                    radius: 28,
                    padding: const EdgeInsets.all(14),
                    child: BusyButton(
                      label: widget.opening ? tr('Mettre ma boutique en ligne') : tr('Enregistrer'),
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
  const _Section({required this.title, required this.children, this.subtitle});
  final String title;
  final String? subtitle;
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
        if (subtitle != null) Text(subtitle!, style: TextStyle(color: AppColors.muted, fontSize: 12)),
        const SizedBox(height: 8),
        ...children,
      ],
    ),
  );
}

/// Produits visibles en ligne : un interrupteur par produit, tout publier ou tout retirer.
class ShopProductsScreen extends ConsumerStatefulWidget {
  const ShopProductsScreen({super.key});
  @override
  ConsumerState<ShopProductsScreen> createState() => _ShopProductsScreenState();
}

class _ShopProductsScreenState extends ConsumerState<ShopProductsScreen> {
  final _overrides = <String, bool>{}; // changements en cours (affichage immédiat)
  String _q = '';

  Future<void> _set(List<String>? ids, bool published, {List<Product>? all}) async {
    setState(() {
      for (final id in ids ?? all!.map((p) => p.id)) {
        _overrides[id] = published;
      }
    });
    try {
      await ref.read(repoProvider).publishProducts(productIds: ids, published: published);
      ref.invalidate(productsProvider);
      ref.invalidate(shopProvider);
    } catch (e) {
      if (mounted) {
        setState(() => _overrides.clear());
        showError(context, e);
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final products = ref.watch(catalogProductsProvider);
    final canWrite = ref.watch(canProvider('catalog:write'));
    return AuroraScaffold(
      appBar: AppBar(
        title: Text(tr('Produits en ligne'), style: TextStyle(fontWeight: FontWeight.w800)),
      ),
      body: AsyncView<List<Product>>(
        value: products,
        onRetry: () => ref.invalidate(productsProvider),
        data: (all) {
          bool on(Product p) => _overrides[p.id] ?? p.published;
          final shown = all.where((p) => _q.isEmpty || p.name.toLowerCase().contains(_q)).toList();
          final count = all.where(on).length;
          return ListView(
            padding: const EdgeInsets.fromLTRB(16, 0, 16, 24),
            children: [
              Text(
                (count > 1
                    ? tr('{0} produits sur {1} visibles dans la boutique', [count, all.length])
                    : tr('{0} produit sur {1} visible dans la boutique', [count, all.length])),
                style: TextStyle(color: AppColors.muted),
              ),
              const SizedBox(height: 10),
              TextField(
                decoration: InputDecoration(hintText: tr('Rechercher'), prefixIcon: Icon(Icons.search), isDense: true),
                onChanged: (v) => setState(() => _q = v.trim().toLowerCase()),
              ),
              if (canWrite) ...[
                const SizedBox(height: 10),
                Row(
                  children: [
                    Expanded(
                      child: OutlinedButton(
                        onPressed: () => _set(null, true, all: all),
                        child: Text(tr('Tout publier')),
                      ),
                    ),
                    const SizedBox(width: 8),
                    Expanded(
                      child: OutlinedButton(
                        onPressed: () => _set(null, false, all: all),
                        child: Text(tr('Tout retirer')),
                      ),
                    ),
                  ],
                ),
              ],
              const SizedBox(height: 10),
              Card(
                child: Column(
                  children: [
                    for (final (i, p) in shown.indexed) ...[
                      SwitchListTile(
                        key: Key('pub_${p.id}'),
                        value: on(p),
                        onChanged: canWrite ? (v) => _set([p.id], v) : null,
                        secondary: ProductThumb(name: p.name, fileId: p.imageFileId, size: 44),
                        title: Text(p.name, style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 14)),
                        subtitle: Text(
                          moneyShort(p.price),
                          style: TextStyle(fontSize: 13, color: AppColors.green, fontWeight: FontWeight.w800),
                        ),
                      ),
                      if (i < shown.length - 1) const Divider(height: 1, indent: 14, endIndent: 14),
                    ],
                  ],
                ),
              ),
            ],
          );
        },
      ),
    );
  }
}
