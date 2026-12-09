import 'package:flutter/foundation.dart' show kIsWeb;
import '../guide/welcome_sheet.dart' show welcomePendingProvider;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/format.dart' show intlPhone;
import '../../core/glass.dart';
import '../../core/models.dart';
import '../../core/providers.dart';
import '../../core/theme.dart';
import '../../core/trades.dart';
import '../../core/widgets.dart';
import '../auth/auth_controller.dart';
import '../profile/closure_screens.dart' show DeletedBusinessesList;
import '../../core/i18n.dart';

/// Ce que la boutique vend surtout : adapte l'accueil et les premiers pas.
const focusLabels = {'products': 'Des produits', 'services': 'Des services', 'both': 'Les deux'};

/// Activité proposée d'après le type d'entreprise (modifiable).
String focusFor(String category) => switch (category) {
  'salon' || 'prestataire' => 'services',
  'restaurant' => 'products',
  'boutique' || 'mode' || 'cosmetique' || 'quincaillerie' || 'alimentation' || 'telephonie' => 'products',
  _ => 'both',
};

/// Choisir une entreprise ou en créer une.
class BusinessScreen extends ConsumerStatefulWidget {
  const BusinessScreen({super.key});
  @override
  ConsumerState<BusinessScreen> createState() => _BusinessScreenState();
}

class _BusinessScreenState extends ConsumerState<BusinessScreen> {
  final _name = TextEditingController();
  late Country _country;
  late final TextEditingController _city;

  /// Code de parrainage : repris du lien d'invitation (…/app/?ref=CODE) sur la version web.
  final _referral = TextEditingController(text: kIsWeb ? (Uri.base.queryParameters['ref'] ?? '') : '');

  /// Métier : obligatoire, rien de choisi d'avance
  String? _category;
  String _focus = 'both';
  String? _nameError, _tradeError;
  late bool _showReferral = _referral.text.isNotEmpty;
  bool _otherCity = false;
  bool _creating = false;
  bool _busy = false;

  /// Nouveau compte sans entreprise : « owner » (j'ouvre mon espace), « staff » (je travaille chez
  /// quelqu'un), « trial » (je découvre). null : on ne sait pas encore, on demande.
  String? _role;
  bool _checking = false;

  /// Employé : le propriétaire l'a-t-il ajouté ? On recharge la session.
  Future<void> _checkInvited() async {
    setState(() => _checking = true);
    await ref.read(authProvider.notifier).reload();
    if (!mounted) return;
    setState(() => _checking = false);
    final list = ref.read(authProvider).value?.me?.businesses ?? const [];
    if (list.isEmpty) showInfo(context, tr('Pas encore ajouté : demandez au propriétaire de le faire dans Équipe'));
  }

  @override
  void initState() {
    super.initState();
    // Lu ici (et pas paresseusement) : sinon dispose() créerait le champ avec un ref déjà démonté
    _country = ref.read(loginCountryProvider);
    _city = TextEditingController(text: _country.cities.first);
  }

  @override
  void dispose() {
    _name.dispose();
    _city.dispose();
    _referral.dispose();
    super.dispose();
  }

  Future<void> _create() async {
    setState(() {
      _nameError = _name.text.trim().length < 2 ? tr('Entrez le nom de votre entreprise') : null;
      _tradeError = _category == null ? tr('Choisissez votre métier') : null;
    });
    if (_nameError != null || _tradeError != null) return;
    setState(() => _busy = true);
    try {
      await ref
          .read(authProvider.notifier)
          .createBusiness(
            name: _name.text,
            category: _category,
            city: _city.text.trim().isEmpty ? null : _city.text.trim(),
            focus: _focus,
            referralCode: _referral.text.trim().isEmpty ? null : _referral.text.trim().toUpperCase(),
            country: _country.code,
          );
      // Nouvelle boutique : la présentation de XIM s'ouvre sur l'accueil
      ref.read(welcomePendingProvider.notifier).set(true);
      if (mounted) context.go('/');
    } catch (e) {
      if (mounted) showError(context, e);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final auth = ref.watch(authProvider).value;
    final list = auth?.me?.businesses ?? const [];
    final showForm = _creating || (list.isEmpty && (_role == 'owner' || _role == 'trial'));
    final askRole = list.isEmpty && !_creating && _role == null;
    final staff = list.isEmpty && !_creating && _role == 'staff';

    return AuroraScaffold(
      appBar: AppBar(
        title: Text(
          list.isEmpty ? tr('Votre activité') : tr('Mes entreprises'),
          style: const TextStyle(fontWeight: FontWeight.w800),
        ),
        automaticallyImplyLeading: auth?.businessId != null,
      ),
      body: SafeArea(
        child: ListView(
          padding: const EdgeInsets.fromLTRB(20, 4, 20, 24),
          children: [
            if (askRole) ...[
              _RoleChoice(
                onPick: (role) => setState(() {
                  _role = role;
                  if (role == 'trial') {
                    // Espace d'essai : tout est prêt, on peut le supprimer après
                    _name.text = tr('Ma boutique d’essai');
                    _category ??= tradeLabels.keys.first;
                    _focus = focusFor(_category!);
                  }
                }),
              ),
              // Une entreprise supprimée il y a peu peut encore être restaurée
              const DeletedBusinessesList(),
            ] else if (staff) ...[
              _StaffWaiting(
                phone: auth?.me?.phone ?? '',
                checking: _checking,
                onCheck: _checkInvited,
                onBack: () => setState(() => _role = null),
              ),
            ] else if (!showForm) ...[
              _MultiBusinessIntro(count: list.length),
              const SizedBox(height: 18),
              for (final group in [
                (label: tr('Vous travaillez dans'), items: list.where((b) => b.id == auth?.businessId)),
                (
                  label: list.length > 2 ? tr('Vos autres entreprises') : tr('Votre autre entreprise'),
                  items: list.where((b) => b.id != auth?.businessId),
                ),
              ])
                if (group.items.isNotEmpty) ...[
                  _GroupLabel(group.label),
                  for (final b in group.items)
                    _BusinessTile(
                      business: b,
                      current: b.id == auth?.businessId,
                      onTap: () async {
                        await ref.read(authProvider.notifier).selectBusiness(b.id);
                        if (context.mounted) context.go('/');
                      },
                    ),
                  const SizedBox(height: 8),
                ],
              const SizedBox(height: 6),
              _AddBusinessCard(onCreate: () => setState(() => _creating = true)),
              const DeletedBusinessesList(),
            ] else ...[
              if (list.isEmpty)
                Align(
                  alignment: Alignment.centerLeft,
                  child: TextButton.icon(
                    key: const Key('role_back'),
                    onPressed: () => setState(() => _role = null),
                    icon: const Icon(Icons.arrow_back_rounded, size: 18),
                    label: Text(tr('Changer de choix')),
                  ),
                ),
              Text(
                _role == 'trial'
                    ? tr(
                        'Un espace d’essai pour tout découvrir : ajoutez quelques articles, faites une vente. '
                        'Vous pourrez le renommer ou le supprimer ensuite.',
                      )
                    : tr(
                        'Vous êtes le propriétaire : créez votre espace (boutique, restaurant, salon…). '
                        'Vous pourrez ensuite ajouter vos vendeurs et gérants dans Équipe.',
                      ),
                style: TextStyle(color: AppColors.muted),
              ),
              const SizedBox(height: 20),
              TextField(
                key: const Key('businessName'),
                controller: _name,
                textCapitalization: TextCapitalization.words,
                decoration: InputDecoration(
                  labelText: tr("Nom de l'entreprise *"),
                  hintText: tr('Ex. Awa Beauté'),
                  prefixIcon: const Icon(Icons.store_mall_directory_rounded),
                  errorText: _nameError,
                ),
                onChanged: (_) => _nameError == null ? null : setState(() => _nameError = null),
              ),
              const SizedBox(height: 18),
              Text(tr('Votre métier *'), style: TextStyle(fontWeight: FontWeight.w800, fontSize: 15)),
              const SizedBox(height: 2),
              Text(
                tr('XIM vous montre les outils de votre métier. Vous pourrez en ajouter ensuite.'),
                style: TextStyle(color: AppColors.muted, fontSize: 12.5),
              ),
              const SizedBox(height: 8),
              Wrap(
                spacing: 8,
                runSpacing: 8,
                children: [
                  for (final e in tradeLabels.entries)
                    Pill(
                      key: Key('trade_${e.key}'),
                      label: e.value,
                      icon: tradeIcons[e.key],
                      selected: _category == e.key,
                      onTap: () => setState(() {
                        _category = e.key;
                        _focus = focusFor(e.key);
                        _tradeError = null;
                      }),
                    ),
                ],
              ),
              if (_tradeError != null) ...[
                const SizedBox(height: 8),
                Text(
                  _tradeError!,
                  key: const Key('trade_error'),
                  style: TextStyle(color: AppColors.danger, fontWeight: FontWeight.w600, fontSize: 13),
                ),
              ],
              const SizedBox(height: 16),
              Text(tr('Pays'), style: TextStyle(color: AppColors.muted, fontSize: 12.5)),
              const SizedBox(height: 8),
              CountryPills(
                value: _country,
                onChanged: (c) => setState(() {
                  // Ville par défaut du pays précédent : on prend celle du nouveau
                  if (_city.text.trim().isEmpty || Country.values.any((o) => o.cities.contains(_city.text.trim()))) {
                    _city.text = c.cities.first;
                    _otherCity = false;
                  }
                  _country = c;
                }),
              ),
              const SizedBox(height: 16),
              Text(tr('Ville'), style: TextStyle(color: AppColors.muted, fontSize: 12.5)),
              const SizedBox(height: 8),
              Wrap(
                spacing: 6,
                runSpacing: 6,
                children: [
                  for (final city in _country.cities.take(5))
                    Pill(
                      label: city,
                      selected: !_otherCity && _city.text == city,
                      onTap: () => setState(() {
                        _otherCity = false;
                        _city.text = city;
                      }),
                    ),
                  Pill(
                    key: const Key('other_city'),
                    label: tr('Autre…'),
                    selected: _otherCity,
                    onTap: () => setState(() {
                      _otherCity = true;
                      _city.clear();
                    }),
                  ),
                ],
              ),
              if (_otherCity) ...[
                const SizedBox(height: 10),
                TextField(
                  key: const Key('businessCity'),
                  controller: _city,
                  autofocus: true,
                  textCapitalization: TextCapitalization.words,
                  decoration: InputDecoration(labelText: tr('Votre ville')),
                ),
              ],
              const SizedBox(height: 12),
              if (_showReferral)
                TextField(
                  key: const Key('referralCode'),
                  controller: _referral,
                  textCapitalization: TextCapitalization.characters,
                  decoration: InputDecoration(
                    labelText: tr('Code (parrainage, promo ou commercial XIM)'),
                    hintText: tr('ex. AWA7K2'),
                    helperText: tr('Facultatif : le code qu’on vous a donné (commerçant, promo, agent XIM).'),
                  ),
                )
              else
                Align(
                  alignment: Alignment.centerLeft,
                  child: TextButton.icon(
                    key: const Key('show_referral'),
                    onPressed: () => setState(() => _showReferral = true),
                    icon: const Icon(Icons.card_giftcard_rounded, size: 18),
                    label: Text(tr('J’ai un code (parrainage, promo…)')),
                  ),
                ),
              const SizedBox(height: 20),
              BusyButton(accent: true, label: tr("Créer l'entreprise"), busy: _busy, onPressed: _create),
              Padding(
                padding: const EdgeInsets.only(top: 8),
                child: Text(
                  tr('Logo, téléphone et le reste se règlent plus tard dans « Ma boutique ».'),
                  textAlign: TextAlign.center,
                  style: TextStyle(color: AppColors.muted, fontSize: 12),
                ),
              ),
              if (list.isNotEmpty) ...[
                const SizedBox(height: 12),
                CancelButton(onPressed: () => setState(() => _creating = false)),
              ],
              if (list.isEmpty) ...[
                const DeletedBusinessesList(),
                const SizedBox(height: 12),
                TextButton(
                  key: const Key('open_delete_account'),
                  style: TextButton.styleFrom(foregroundColor: AppColors.danger),
                  onPressed: () => context.push('/account/delete'),
                  child: Text(tr('Supprimer mon compte')),
                ),
              ],
            ],
          ],
        ),
      ),
    );
  }
}

/// En haut de « Mes entreprises » : ce qu'est une entreprise dans XIM et comment passer de l'une à l'autre.
class _MultiBusinessIntro extends StatelessWidget {
  const _MultiBusinessIntro({required this.count});
  final int count;

  @override
  Widget build(BuildContext context) => Container(
    padding: const EdgeInsets.all(14),
    decoration: BoxDecoration(color: AppColors.greenSoft, borderRadius: BorderRadius.circular(16)),
    child: Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Icon(Icons.storefront_rounded, color: AppColors.green),
        const SizedBox(width: 12),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                count == 1 ? tr('Vous avez 1 entreprise') : tr('Vous avez {0} entreprises', [count]),
                style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 15),
              ),
              const SizedBox(height: 4),
              Text(
                tr(
                  'Chaque entreprise a sa propre caisse, son stock, ses clients, son équipe et sa boutique en ligne. '
                  'Touchez une entreprise pour travailler dessus : vous pouvez changer à tout moment.',
                ),
                style: TextStyle(color: AppColors.muted, fontSize: 13, height: 1.35),
              ),
            ],
          ),
        ),
      ],
    ),
  );
}

class _GroupLabel extends StatelessWidget {
  const _GroupLabel(this.text);
  final String text;
  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.only(left: 4, bottom: 8),
    child: Text(
      text.toUpperCase(),
      style: TextStyle(color: AppColors.muted, fontSize: 11.5, fontWeight: FontWeight.w800, letterSpacing: .6),
    ),
  );
}

class _BusinessTile extends StatelessWidget {
  const _BusinessTile({required this.business, required this.current, required this.onTap});
  final BusinessLink business;
  final bool current;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final b = business;
    final trade = tradeLabels[b.category];
    return Padding(
      padding: const EdgeInsets.only(bottom: 10),
      child: Card(
        shape: current
            ? RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(16),
                side: BorderSide(color: AppColors.green, width: 1.6),
              )
            : null,
        child: ListTile(
          contentPadding: const EdgeInsets.symmetric(horizontal: 14, vertical: 6),
          leading: Avatar(name: b.name, bg: AppColors.greenSoft, fg: AppColors.green),
          title: Text(b.name, style: const TextStyle(fontWeight: FontWeight.w800)),
          subtitle: Text(trade == null ? b.roleName : '$trade · ${b.roleName}'),
          trailing: current
              ? Container(
                  padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
                  decoration: BoxDecoration(color: AppColors.green, borderRadius: BorderRadius.circular(20)),
                  child: Text(
                    tr('Ouverte'),
                    style: TextStyle(color: Colors.white, fontWeight: FontWeight.w800, fontSize: 12),
                  ),
                )
              : Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Text(
                      tr('Ouvrir'),
                      style: TextStyle(color: AppColors.green, fontWeight: FontWeight.w800),
                    ),
                    Icon(Icons.chevron_right, color: AppColors.green),
                  ],
                ),
          onTap: onTap,
        ),
      ),
    );
  }
}

/// Créer une autre entreprise, avec ce que ça veut dire (et quand préférer un point de vente).
class _AddBusinessCard extends StatelessWidget {
  const _AddBusinessCard({required this.onCreate});
  final VoidCallback onCreate;

  @override
  Widget build(BuildContext context) => Card(
    child: Padding(
      padding: const EdgeInsets.all(16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Icon(Icons.add_business_rounded, color: AppColors.green),
              const SizedBox(width: 10),
              Expanded(
                child: Text(
                  tr('Vous avez une autre activité ?'),
                  style: TextStyle(fontWeight: FontWeight.w800, fontSize: 15),
                ),
              ),
            ],
          ),
          const SizedBox(height: 6),
          Text(
            tr(
              'Une deuxième boutique, un restaurant, un salon… Créez une nouvelle entreprise : '
              'elle démarre vide, avec ses propres produits, ventes et vendeurs. '
              'Vos entreprises restent séparées, et vous les retrouvez toutes ici.',
            ),
            style: TextStyle(color: AppColors.muted, fontSize: 13, height: 1.35),
          ),
          const SizedBox(height: 12),
          SizedBox(
            width: double.infinity,
            child: FilledButton.icon(
              onPressed: onCreate,
              icon: const Icon(Icons.add),
              label: Text(tr('Créer une entreprise')),
            ),
          ),
          const SizedBox(height: 10),
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Icon(Icons.lightbulb_outline_rounded, size: 16, color: AppColors.muted),
              const SizedBox(width: 6),
              Expanded(
                child: Text(
                  tr(
                    'Même boutique dans un autre quartier, avec le même stock et les mêmes produits ? '
                    'Ajoutez plutôt un point de vente dans « Ma boutique ».',
                  ),
                  style: TextStyle(color: AppColors.muted, fontSize: 12, height: 1.3),
                ),
              ),
            ],
          ),
        ],
      ),
    ),
  );
}

/// Premier pas d'un nouveau compte : qui êtes-vous ?
class _RoleChoice extends StatelessWidget {
  const _RoleChoice({required this.onPick});
  final void Function(String role) onPick;

  @override
  Widget build(BuildContext context) => Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: [
      Text(tr('Bienvenue sur XIM'), style: TextStyle(fontSize: 22, fontWeight: FontWeight.w800)),
      const SizedBox(height: 4),
      Text(tr('Pour bien commencer, dites-nous qui vous êtes.'), style: TextStyle(color: AppColors.muted)),
      const SizedBox(height: 18),
      _RoleCard(
        key: const Key('role_owner'),
        icon: Icons.storefront_rounded,
        color: AppColors.green,
        title: tr('J’ai une boutique ou une activité'),
        text: tr('Je suis le propriétaire. Je crée mon espace, puis j’ajoute mon équipe si j’en ai une.'),
        onTap: () => onPick('owner'),
      ),
      _RoleCard(
        key: const Key('role_staff'),
        icon: Icons.badge_rounded,
        color: const Color(0xFF2F6FDB),
        title: tr('Je travaille dans une boutique'),
        text: tr('Je suis vendeur, caissier ou gérant. Le propriétaire m’ajoute avec mon numéro.'),
        onTap: () => onPick('staff'),
      ),
      _RoleCard(
        key: const Key('role_trial'),
        icon: Icons.explore_rounded,
        color: const Color(0xFFD9822B),
        title: tr('Je veux juste découvrir XIM'),
        text: tr('Un espace d’essai pour tout tester, sans engagement. Je pourrai le supprimer.'),
        onTap: () => onPick('trial'),
      ),
    ],
  );
}

class _RoleCard extends StatelessWidget {
  const _RoleCard({
    super.key,
    required this.icon,
    required this.color,
    required this.title,
    required this.text,
    required this.onTap,
  });
  final IconData icon;
  final Color color;
  final String title;
  final String text;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.only(bottom: 12),
    child: Glass(
      radius: 22,
      padding: const EdgeInsets.all(16),
      onTap: onTap,
      child: Row(
        children: [
          Container(
            width: 52,
            height: 52,
            decoration: BoxDecoration(color: color.withValues(alpha: 0.14), borderRadius: BorderRadius.circular(16)),
            child: Icon(icon, color: color, size: 28),
          ),
          const SizedBox(width: 14),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(title, style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w800)),
                const SizedBox(height: 3),
                Text(text, style: TextStyle(color: AppColors.muted, fontSize: 13, height: 1.3)),
              ],
            ),
          ),
          Icon(Icons.chevron_right_rounded, color: AppColors.muted),
        ],
      ),
    ),
  );
}

/// Employé pas encore ajouté : quoi demander au propriétaire, puis vérifier.
class _StaffWaiting extends StatelessWidget {
  const _StaffWaiting({required this.phone, required this.checking, required this.onCheck, required this.onBack});
  final String phone;
  final bool checking;
  final VoidCallback onCheck;
  final VoidCallback onBack;

  @override
  Widget build(BuildContext context) => Column(
    key: const Key('staff_waiting'),
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: [
      Align(
        alignment: Alignment.centerLeft,
        child: TextButton.icon(
          key: const Key('role_back'),
          onPressed: onBack,
          icon: const Icon(Icons.arrow_back_rounded, size: 18),
          label: Text(tr('Changer de choix')),
        ),
      ),
      Text(tr('Demandez au propriétaire de vous ajouter'), style: TextStyle(fontSize: 20, fontWeight: FontWeight.w800)),
      const SizedBox(height: 10),
      Glass(
        radius: 20,
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text(tr('Donnez-lui votre numéro :'), style: TextStyle(color: AppColors.muted)),
            const SizedBox(height: 4),
            SelectableText(
              phone.isEmpty ? '' : intlPhone(phone),
              key: const Key('staff_phone'),
              style: const TextStyle(fontSize: 22, fontWeight: FontWeight.w800, letterSpacing: 0.5),
            ),
            const SizedBox(height: 12),
            Text(
              tr(
                'Sur son téléphone : Accueil → Équipe → Ajouter, avec ce numéro et votre rôle (vendeur, gérant…). '
                'Il choisit aussi ce que vous pouvez faire.',
              ),
              style: TextStyle(color: AppColors.muted, height: 1.35),
            ),
          ],
        ),
      ),
      const SizedBox(height: 16),
      BusyButton(label: tr('C’est fait, vérifier'), busy: checking, onPressed: onCheck),
      const SizedBox(height: 8),
      Text(
        tr('Une fois ajouté, vous entrez directement dans la boutique, avec les droits de votre rôle.'),
        textAlign: TextAlign.center,
        style: TextStyle(color: AppColors.muted, fontSize: 12.5),
      ),
    ],
  );
}
