import 'dart:async';

import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:intl/intl.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/celebrate.dart';
import '../../core/format.dart';
import '../../core/glass.dart';
import '../../core/models.dart';
import '../../core/providers.dart';
import '../../core/theme.dart';
import '../../core/widgets.dart';
import 'package:url_launcher/url_launcher.dart';

import '../auth/auth_controller.dart' show authProvider;
import '../sales/receipt_screen.dart' show receiptActionsProvider, whatsAppUri;
import '../../core/i18n.dart';

DateFormat get _day => DateFormat('d MMMM yyyy', appLocale);

/// Dégradé de l'en-tête Pro : ambre foncé, pour un texte blanc lisible (contraste ≥ 4,5:1).
const proGold = [Color(0xFFB45309), Color(0xFF9A3412)];
const _gold = proGold;

/// Texte du badge « PRO » sur fond blanc.
const proBadgeText = Color(0xFF9A3412);

/// Ce qui reste gratuit, pour rassurer.
String freeFeatures(ProStatus s) => tr(
  'ventes, caisse, stock (jusqu’à {0} produits), clients et crédits, dépenses, factures, '
  'rapports des {1} derniers jours, {2} vendeur',
  [s.freeProducts, s.freeHistoryDays, s.freeSellers],
);

/// Message de parrainage envoyé sur WhatsApp.
String referralMessage({required String business, required String code, required String link}) => tr(
  'Salut ! Je gère {0} avec XIM : ventes, stock, crédits clients, boutique en ligne… '
  'Essaie XIM Pro gratuitement pendant 15 jours : inscris-toi avec mon code *{1}*.\n'
  '👉 {2}',
  [business, code, link],
);

/// Lien d'inscription avec le code (version web servie par l'API).
String referralLink(String apiBase, String code) =>
    '${apiBase.replaceAll(RegExp(r'/+$'), '')}/app/?ref=${Uri.encodeComponent(code)}';

String proHeadline(ProStatus s) => switch (s.state) {
  ProState.trial => tr('Essai Pro offert · {0}', [_daysText(s.daysLeft)]),
  ProState.active =>
    proEndLabel(s.endsAt!) == tr('à vie')
        ? tr('Pro actif à vie')
        : tr('Pro actif jusqu’au {0}', [_day.format(s.endsAt!.toLocal())]),
  ProState.expired => tr('Votre XIM Pro est terminé'),
  ProState.free => tr('Vous êtes sur l’offre gratuite'),
};

/// Ouvre la page de paiement. Sur le web, dans le même onglet : Chariow ramène ensuite dans l'app.
final checkoutLauncherProvider = Provider<Future<bool> Function(Uri)>(
  (ref) =>
      (uri) => launchUrl(
        uri,
        mode: kIsWeb ? LaunchMode.platformDefault : LaunchMode.externalApplication,
        webOnlyWindowName: kIsWeb ? '_self' : null,
      ),
);

final _emailRe = RegExp(r'^[^@\s]+@[^@\s]+\.[^@\s]+$');

/// Pro à vie (offert par l'équipe) : ni prix ni paiement à montrer.
bool _lifetime(ProStatus s) => s.state == ProState.active && s.endsAt != null && proEndLabel(s.endsAt!) == tr('à vie');

String _daysText(int d) => d <= 1 ? tr('dernier jour') : tr('{0} jours restants', [d]);

// ───────────────────────────────────────────────────────────── Offre Pro

class ProScreen extends ConsumerStatefulWidget {
  const ProScreen({super.key, this.feature, this.paidId});

  /// Fonction qui a amené ici (tuile verrouillée, erreur PRO_REQUIRED).
  final ProFeature? feature;

  /// Retour de la page de paiement en ligne : paiement à suivre.
  final String? paidId;

  @override
  ConsumerState<ProScreen> createState() => _ProScreenState();
}

class _ProScreenState extends ConsumerState<ProScreen> with WidgetsBindingObserver {
  String _cycle = 'monthly';
  final _email = TextEditingController();
  final _emailFocus = FocusNode();
  final _payCard = GlobalKey(debugLabel: 'pay_online_card');
  bool _onlineBusy = false;
  String? _onlineError;

  /// Paiement en ligne suivi (ouvert ici, ou retour de la page de paiement)
  String? _waitingId;
  bool _paid = false;
  Timer? _poll;
  int _tries = 0;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _email.text = ref.read(authProvider).value?.me?.email ?? '';
    if (widget.paidId != null) _watch(widget.paidId!);
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _poll?.cancel();
    _email.dispose();
    _emailFocus.dispose();
    super.dispose();
  }

  /// Retour dans l'app après le paiement (téléphone) : on regarde tout de suite.
  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed && _waitingId != null && !_paid) _check();
  }

  void _watch(String id) {
    _poll?.cancel();
    _tries = 0;
    setState(() => _waitingId = id);
    _check();
    // Chariow prévient le serveur en quelques secondes ; on regarde pendant 3 minutes
    _poll = Timer.periodic(const Duration(seconds: 4), (_) {
      if (++_tries > 45) {
        _poll?.cancel();
      } else {
        _check();
      }
    });
  }

  Future<void> _check() async {
    final id = _waitingId;
    if (id == null || _paid) return;
    try {
      final p = await ref.read(repoProvider).onlinePayment(id);
      if (!mounted || !p.paid) return;
      _poll?.cancel();
      setState(() => _paid = true);
      ref.invalidate(subscriptionProvider);
      ref.invalidate(currentBusinessProvider);
    } catch (_) {
      // Réseau : on réessaie au prochain tour
    }
  }

  /// Bouton du bas : paie tout de suite si l'e-mail est prêt, sinon amène au formulaire.
  Future<void> _goPay() async {
    if (_emailRe.hasMatch(_email.text.trim())) return _payOnline();
    final ctx = _payCard.currentContext;
    if (ctx != null) {
      await Scrollable.ensureVisible(ctx, duration: const Duration(milliseconds: 350), alignment: 0.2);
    }
    if (mounted) _emailFocus.requestFocus();
  }

  Future<void> _payOnline() async {
    final email = _email.text.trim();
    if (!_emailRe.hasMatch(email)) {
      setState(() => _onlineError = tr('Entrez une adresse e-mail valide : Chariow y envoie votre reçu'));
      return;
    }
    setState(() {
      _onlineBusy = true;
      _onlineError = null;
    });
    try {
      final p = await ref.read(repoProvider).startProCheckout(cycle: _cycle, email: email);
      if (!mounted) return;
      _watch(p.id);
      final opened = await ref.read(checkoutLauncherProvider)(Uri.parse(p.checkoutUrl!));
      if (!opened && mounted) setState(() => _onlineError = tr('La page de paiement ne s’est pas ouverte. Réessayez.'));
    } catch (e) {
      if (mounted) showError(context, e);
    } finally {
      if (mounted) setState(() => _onlineBusy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final sub = ref.watch(subscriptionProvider);
    final canPay = ref.can('business:update');
    return AuroraScaffold(
      appBar: AppBar(
        title: Text(tr('XIM Pro'), style: TextStyle(fontWeight: FontWeight.w800)),
      ),
      bottomNavigationBar: switch (sub.value) {
        final ProStatus s
            when canPay &&
                s.state != ProState.active &&
                s.pending == null &&
                s.promo == null &&
                s.online &&
                s.onlineCycles.contains(_cycle) &&
                _waitingId == null &&
                !_paid =>
          _StickyCta(
            label: s.state == ProState.trial
                ? tr('Garder Pro · {0}', [moneyShort(s.priceOf(_cycle))])
                : tr('Passer à Pro · {0}', [moneyShort(s.priceOf(_cycle))]),
            busy: _onlineBusy,
            onPressed: _goPay,
          ),
        _ => null,
      },
      body: AsyncView<ProStatus>(
        value: sub,
        onRetry: () => ref.invalidate(subscriptionProvider),
        data: (s) => RefreshIndicator(
          onRefresh: () async {
            ref.invalidate(subscriptionProvider);
            ref.invalidate(currentBusinessProvider);
          },
          child: ListView(
            padding: const EdgeInsets.fromLTRB(16, 0, 16, 32),
            children: [
              _Hero(status: s, feature: widget.feature),
              const SizedBox(height: 14),
              _Benefits(status: s, feature: widget.feature),
              const SizedBox(height: 14),
              if (!_lifetime(s)) ...[
                IntrinsicHeight(
                  child: Row(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      for (final (i, c) in [
                        ('weekly', tr('Semaine'), tr('par semaine')),
                        ('monthly', tr('Mois'), tr('{0} par jour', [moneyShort(s.perDay)])),
                        ('yearly', tr('Année'), tr('2 mois offerts')),
                      ].indexed) ...[
                        if (i > 0) const SizedBox(width: 8),
                        Expanded(
                          child: _PriceCard(
                            key: Key('cycle_${c.$1}'),
                            title: c.$2,
                            price: moneyShort(s.priceOf(c.$1)),
                            sub: c.$3,
                            selected: _cycle == c.$1,
                            tag: c.$1 == 'monthly' ? tr('Conseillé') : null,
                            onTap: () => setState(() => _cycle = c.$1),
                          ),
                        ),
                      ],
                    ],
                  ),
                ),
                const SizedBox(height: 8),
                Text(
                  tr('Un prix fixe, tout compris. Aucune commission sur vos ventes.'),
                  key: const Key('pro_fixed_price'),
                  textAlign: TextAlign.center,
                  style: TextStyle(color: AppColors.muted, fontSize: 12.5, fontWeight: FontWeight.w600),
                ),
                const SizedBox(height: 10),
                const _Reassurance(),
              ],
              const SizedBox(height: 14),
              if (_paid) const _OnlineDone() else if (_waitingId != null) _OnlineWaiting(onCheck: _check),
              if (_paid || _waitingId != null) const SizedBox(height: 14),
              if (_lifetime(s))
                // Pro à vie : rien à payer
                const SizedBox.shrink()
              else if (s.pending != null)
                _Pending(request: s.pending!)
              else if (!canPay)
                Glass(
                  radius: 20,
                  padding: const EdgeInsets.all(16),
                  child: Text(
                    tr('Seul le propriétaire peut payer l’abonnement. Demandez-lui de passer à Pro.'),
                    style: TextStyle(color: AppColors.muted),
                  ),
                )
              else if (s.promo != null)
                _PromoPay(status: s, cycle: _cycle)
              else if (s.online && s.onlineCycles.contains(_cycle)) ...[
                if (!_paid) _onlineForm(s),
              ] else
                // Tout se paie en ligne par Chariow ; cette durée n'y est pas encore proposée
                Glass(
                  key: const Key('pay_unavailable'),
                  radius: 20,
                  padding: const EdgeInsets.all(16),
                  child: Text(
                    s.online
                        ? tr('Cette durée n’est pas encore payable en ligne. Choisissez le mois ou l’année.')
                        : tr('Le paiement en ligne revient dans quelques instants. Réessayez un peu plus tard.'),
                    style: TextStyle(color: AppColors.muted),
                  ),
                ),
              if (canPay && !_lifetime(s) && s.promo == null) ...[const SizedBox(height: 10), const _PromoEntry()],
              const SizedBox(height: 14),
              _Included(status: s, feature: widget.feature),
              const SizedBox(height: 14),
              Glass(
                key: const Key('open_referral'),
                radius: 18,
                padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
                onTap: () => context.push('/referral'),
                child: Row(
                  children: [
                    const Icon(Icons.card_giftcard_rounded, color: Color(0xFFDB2777)),
                    const SizedBox(width: 10),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(tr('Des mois gratuits'), style: TextStyle(fontWeight: FontWeight.w800)),
                          Text(
                            tr('4 commerçants invités qui s’abonnent : 1 mois Pro offert'),
                            style: TextStyle(fontSize: 12.5),
                          ),
                        ],
                      ),
                    ),
                    Icon(Icons.chevron_right_rounded, color: AppColors.muted),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _onlineForm(ProStatus s) {
    final amount = moneyShort(s.priceOf(_cycle));
    return Glass(
      key: _payCard,
      radius: 22,
      padding: const EdgeInsets.all(16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(tr('Payer en ligne'), style: TextStyle(fontWeight: FontWeight.w800, fontSize: 16)),
          const SizedBox(height: 10),
          // Moyens acceptés : logos du pays + carte bancaire
          Wrap(
            key: const Key('pay_online_methods'),
            spacing: 8,
            runSpacing: 8,
            children: [
              for (final m in ref.watch(countryProvider).mobileMoney)
                _MethodChip(logo: PayLogo(m, size: 22), label: m.label),
              _MethodChip(
                logo: Icon(Icons.credit_card_rounded, size: 20, color: AppColors.ink),
                label: tr('Carte'),
              ),
            ],
          ),
          const SizedBox(height: 10),
          Text(
            tr('Pro s’active tout seul dès que le paiement passe.'),
            style: TextStyle(color: AppColors.muted, fontSize: 13.5),
          ),
          const SizedBox(height: 12),
          TextField(
            key: const Key('pay_email'),
            controller: _email,
            focusNode: _emailFocus,
            keyboardType: TextInputType.emailAddress,
            autocorrect: false,
            autofillHints: const [AutofillHints.email],
            decoration: InputDecoration(
              labelText: tr('Votre e-mail *'),
              hintText: tr('ex. awa@gmail.com'),
              prefixIcon: Icon(Icons.mail_rounded),
              helperText: tr('Obligatoire : Chariow vous y envoie le reçu du paiement'),
            ),
          ),
          if (_onlineError != null) ...[
            const SizedBox(height: 8),
            Text(_onlineError!, style: TextStyle(color: AppColors.danger, fontSize: 13)),
          ],
          const SizedBox(height: 14),
          SizedBox(
            width: double.infinity,
            height: 52,
            child: BusyButton(
              key: const Key('pay_online'),
              accent: true,
              label: tr('Payer {0}', [amount]),
              busy: _onlineBusy,
              onPressed: _payOnline,
            ),
          ),
          const SizedBox(height: 8),
          Row(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              Icon(Icons.lock_rounded, size: 14, color: AppColors.muted),
              const SizedBox(width: 4),
              Text(tr('Paiement sécurisé par Chariow'), style: TextStyle(color: AppColors.muted, fontSize: 12)),
            ],
          ),
        ],
      ),
    );
  }
}

class _Hero extends StatelessWidget {
  const _Hero({required this.status, this.feature});
  final ProStatus status;
  final ProFeature? feature;

  @override
  Widget build(BuildContext context) => Container(
    padding: const EdgeInsets.all(18),
    decoration: BoxDecoration(
      gradient: const LinearGradient(colors: _gold, begin: Alignment.topLeft, end: Alignment.bottomRight),
      borderRadius: BorderRadius.circular(24),
      boxShadow: [BoxShadow(color: proGold.last.withValues(alpha: 0.25), blurRadius: 24, offset: const Offset(0, 10))],
    ),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          children: [
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
              decoration: BoxDecoration(color: Colors.white, borderRadius: BorderRadius.circular(8)),
              child: const Text(
                'PRO',
                style: TextStyle(color: proBadgeText, fontWeight: FontWeight.w900, fontSize: 12),
              ),
            ),
            const SizedBox(width: 8),
            const Text(
              'XIM',
              style: TextStyle(color: Colors.white, fontWeight: FontWeight.w800, fontSize: 16),
            ),
          ],
        ),
        const SizedBox(height: 12),
        if (status.pro && status.state == ProState.active) ...[
          Text(
            proHeadline(status),
            key: const Key('pro_headline'),
            style: const TextStyle(color: Colors.white, fontWeight: FontWeight.w800, fontSize: 20, height: 1.2),
          ),
          const SizedBox(height: 6),
          Text(
            tr('Tout pour vendre plus : en boutique, en ligne et sur WhatsApp.'),
            style: TextStyle(color: Colors.white.withValues(alpha: 0.92), fontSize: 13.5),
          ),
        ] else ...[
          // Où en est le commerçant, puis pourquoi passer à Pro
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
            decoration: BoxDecoration(
              color: Colors.white.withValues(alpha: 0.18),
              borderRadius: BorderRadius.circular(20),
            ),
            child: Text(
              proHeadline(status),
              key: const Key('pro_headline'),
              style: const TextStyle(color: Colors.white, fontWeight: FontWeight.w700, fontSize: 12.5),
            ),
          ),
          const SizedBox(height: 10),
          Text(
            status.state == ProState.trial ? tr('Continuez à vendre plus avec Pro') : tr('Vendez plus, partout'),
            key: const Key('pro_pitch'),
            style: const TextStyle(color: Colors.white, fontWeight: FontWeight.w900, fontSize: 24, height: 1.15),
          ),
          const SizedBox(height: 6),
          Text(
            feature != null && !status.pro
                ? tr('« {0} » fait partie de XIM Pro.', [feature!.label])
                : tr('En boutique, en ligne et sur WhatsApp, avec toute votre équipe.'),
            style: TextStyle(color: Colors.white.withValues(alpha: 0.95), fontSize: 14, fontWeight: FontWeight.w600),
          ),
          const SizedBox(height: 12),
          Row(
            children: [
              const Icon(Icons.local_offer_rounded, color: Colors.white, size: 18),
              const SizedBox(width: 6),
              Expanded(
                child: Text(
                  tr('{0} par jour, sans commission sur vos ventes', [moneyShort(status.perDay)]),
                  key: const Key('pro_per_day'),
                  style: const TextStyle(color: Colors.white, fontWeight: FontWeight.w800, fontSize: 13.5),
                ),
              ),
            ],
          ),
        ],
      ],
    ),
  );
}

class _PriceCard extends StatelessWidget {
  const _PriceCard({
    super.key,
    required this.title,
    required this.price,
    required this.sub,
    required this.selected,
    required this.onTap,
    this.tag,
  });
  final String? tag;
  final String title;
  final String price;
  final String sub;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) => Semantics(
    button: true,
    selected: selected,
    child: GestureDetector(
      onTap: onTap,
      child: AnimatedContainer(
        duration: const Duration(milliseconds: 180),
        padding: const EdgeInsets.all(12),
        decoration: BoxDecoration(
          color: selected ? AppColors.ink : AppColors.surface(0.8),
          borderRadius: BorderRadius.circular(18),
          border: Border.all(color: selected ? AppColors.ink : AppColors.glassLine, width: 1.4),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            if (tag != null)
              Container(
                margin: const EdgeInsets.only(bottom: 4),
                padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 1),
                decoration: BoxDecoration(color: const Color(0xFFFFB020), borderRadius: BorderRadius.circular(6)),
                child: Text(
                  tag!,
                  style: const TextStyle(color: Color(0xFF3B2300), fontSize: 10.5, fontWeight: FontWeight.w900),
                ),
              ),
            Text(title, style: TextStyle(color: selected ? AppColors.ground : AppColors.muted, fontSize: 13)),
            const SizedBox(height: 4),
            FittedBox(
              fit: BoxFit.scaleDown,
              alignment: Alignment.centerLeft,
              child: Text(
                price,
                style: TextStyle(
                  color: selected ? AppColors.ground : AppColors.ink,
                  fontWeight: FontWeight.w900,
                  fontSize: 20,
                ),
              ),
            ),
            Text(
              sub,
              style: TextStyle(
                color: selected ? const Color(0xFFFFB020) : AppColors.muted,
                fontSize: 12,
                fontWeight: FontWeight.w700,
              ),
            ),
          ],
        ),
      ),
    ),
  );
}

class _OnlineWaiting extends StatelessWidget {
  const _OnlineWaiting({required this.onCheck});
  final VoidCallback onCheck;

  @override
  Widget build(BuildContext context) => Glass(
    key: const Key('pay_online_waiting'),
    radius: 22,
    padding: const EdgeInsets.all(16),
    child: Row(
      children: [
        const SizedBox(width: 26, height: 26, child: CircularProgressIndicator(strokeWidth: 3)),
        const SizedBox(width: 14),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(tr('Paiement en cours'), style: TextStyle(fontWeight: FontWeight.w800)),
              const SizedBox(height: 3),
              Text(
                tr('Terminez le paiement sur la page Chariow. Pro s’active ici dès qu’il est confirmé.'),
                style: TextStyle(color: AppColors.muted, fontSize: 13),
              ),
            ],
          ),
        ),
        TextButton(onPressed: onCheck, child: Text(tr('Vérifier'))),
      ],
    ),
  );
}

class _OnlineDone extends StatelessWidget {
  const _OnlineDone();

  @override
  Widget build(BuildContext context) => Glass(
    key: const Key('pay_online_done'),
    radius: 22,
    padding: const EdgeInsets.all(16),
    child: Row(
      children: [
        const SuccessCheck(size: 40),
        const SizedBox(width: 14),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(tr('Paiement reçu, merci !'), style: TextStyle(fontWeight: FontWeight.w800, fontSize: 16)),
              const SizedBox(height: 3),
              Text(tr('XIM Pro est activé.'), style: TextStyle(color: AppColors.muted, fontSize: 13)),
            ],
          ),
        ),
      ],
    ),
  );
}

class _Pending extends StatelessWidget {
  const _Pending({required this.request});
  final PaymentRequest request;

  @override
  Widget build(BuildContext context) => Glass(
    key: const Key('pay_pending'),
    radius: 22,
    padding: const EdgeInsets.all(16),
    child: Row(
      children: [
        const Icon(Icons.hourglass_top_rounded, color: Color(0xFFFF7A00), size: 30),
        const SizedBox(width: 12),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(tr('Paiement en cours de vérification'), style: TextStyle(fontWeight: FontWeight.w800)),
              const SizedBox(height: 3),
              Text(
                tr(
                  '{0} · {1} · réf. {2}\n'
                  'Pro sera activé dès que nous aurons retrouvé le paiement.',
                  [moneyShort(request.amount), request.method.label, request.reference],
                ),
                style: TextStyle(color: AppColors.muted, fontSize: 13),
              ),
            ],
          ),
        ),
      ],
    ),
  );
}

// ───────────────────────────────────────────────────────────── Parrainage

class ReferralScreen extends ConsumerWidget {
  const ReferralScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final info = ref.watch(referralsProvider);
    final business = ref.watch(currentBusinessProvider).value;
    return AuroraScaffold(
      appBar: AppBar(
        title: Text(tr('Parrainage'), style: TextStyle(fontWeight: FontWeight.w800)),
      ),
      body: AsyncView<ReferralInfo>(
        value: info,
        onRetry: () => ref.invalidate(referralsProvider),
        data: (r) {
          final link = referralLink(ref.watch(apiBaseUrlProvider), r.code);
          final message = referralMessage(business: business?.name ?? tr('ma boutique'), code: r.code, link: link);
          return ListView(
            padding: const EdgeInsets.fromLTRB(16, 0, 16, 32),
            children: [
              Container(
                padding: const EdgeInsets.all(18),
                decoration: BoxDecoration(
                  gradient: const LinearGradient(colors: [Color(0xFFDB2777), Color(0xFF7A5AF8)]),
                  borderRadius: BorderRadius.circular(24),
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      tr('Invitez {0} commerçants,\ngagnez 1 mois Pro', [r.perBonus]),
                      style: const TextStyle(
                        color: Colors.white,
                        fontWeight: FontWeight.w800,
                        fontSize: 20,
                        height: 1.2,
                      ),
                    ),
                    const SizedBox(height: 8),
                    Text(
                      tr(
                        'Ils s’inscrivent avec votre code. Quand {0} d’entre eux ont payé leur premier '
                        'abonnement, vous recevez {1} jours de Pro. Et ainsi de suite : '
                        '{2} de plus, un mois de plus.',
                        [r.perBonus, r.bonusDays, r.perBonus],
                      ),
                      style: TextStyle(color: Colors.white.withValues(alpha: 0.92), fontSize: 13.5),
                    ),
                    const SizedBox(height: 14),
                    // Progression vers le prochain mois : ● ● ○ ○
                    Row(
                      key: const Key('referral_progress'),
                      children: [
                        for (var i = 0; i < r.perBonus; i++)
                          Expanded(
                            child: Container(
                              height: 8,
                              margin: EdgeInsets.only(right: i == r.perBonus - 1 ? 0 : 6),
                              decoration: BoxDecoration(
                                color: Colors.white.withValues(alpha: i < r.progress ? 1 : 0.3),
                                borderRadius: BorderRadius.circular(4),
                              ),
                            ),
                          ),
                      ],
                    ),
                    const SizedBox(height: 6),
                    Text(
                      r.untilBonus == 1
                          ? tr('Plus qu’un filleul abonné avant votre mois offert !')
                          : tr('{0} sur {1} : encore {2} filleuls abonnés pour un mois offert', [
                              r.progress,
                              r.perBonus,
                              r.untilBonus,
                            ]),
                      style: const TextStyle(color: Colors.white, fontWeight: FontWeight.w700, fontSize: 13),
                    ),
                    const SizedBox(height: 16),
                    Row(
                      children: [
                        Expanded(
                          child: Container(
                            padding: const EdgeInsets.symmetric(vertical: 12),
                            decoration: BoxDecoration(color: Colors.white, borderRadius: BorderRadius.circular(16)),
                            alignment: Alignment.center,
                            child: Text(
                              r.code,
                              key: const Key('referral_code'),
                              style: const TextStyle(
                                fontSize: 26,
                                fontWeight: FontWeight.w900,
                                letterSpacing: 4,
                                color: Color(0xFF7A1F5C),
                              ),
                            ),
                          ),
                        ),
                        const SizedBox(width: 8),
                        IconButton.filled(
                          key: const Key('copy_code'),
                          tooltip: tr('Copier le code'),
                          style: IconButton.styleFrom(backgroundColor: Colors.white.withValues(alpha: 0.25)),
                          onPressed: () async {
                            await Clipboard.setData(ClipboardData(text: r.code));
                            if (context.mounted) showInfo(context, tr('Code copié'));
                          },
                          icon: const Icon(Icons.copy_rounded, color: Colors.white),
                        ),
                      ],
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 12),
              SizedBox(
                height: 52,
                child: FilledButton.icon(
                  key: const Key('share_referral'),
                  style: FilledButton.styleFrom(
                    backgroundColor: AppColors.whatsapp,
                    foregroundColor: AppColors.onWhatsapp,
                  ),
                  onPressed: () => ref.read(receiptActionsProvider).openWhatsApp(whatsAppUri(message)),
                  icon: const Icon(Icons.chat_rounded),
                  label: Text(tr('Inviter sur WhatsApp')),
                ),
              ),
              const SizedBox(height: 14),
              Row(
                children: [
                  Expanded(
                    child: _Stat(value: '${r.referrals.length}', label: 'inscrits'),
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: _Stat(value: '${r.subscribed}', label: tr('abonnés')),
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: _Stat(value: '${(r.daysEarned / 30).floor()}', label: tr('mois gagnés')),
                  ),
                ],
              ),
              const SizedBox(height: 14),
              if (r.referrals.isEmpty)
                Glass(
                  radius: 20,
                  padding: const EdgeInsets.all(18),
                  child: Text(
                    tr('Personne encore. Pensez à vos voisins de marché, vos fournisseurs, vos amis commerçants.'),
                    textAlign: TextAlign.center,
                    style: TextStyle(color: AppColors.muted),
                  ),
                )
              else
                Glass(
                  radius: 20,
                  padding: const EdgeInsets.symmetric(vertical: 6),
                  child: Column(
                    children: [
                      for (final x in r.referrals)
                        ListTile(
                          leading: CircleAvatar(
                            backgroundColor: (x.rewarded ? AppColors.green : AppColors.muted).withValues(alpha: 0.14),
                            child: Icon(
                              x.rewarded ? Icons.verified_rounded : Icons.storefront_rounded,
                              color: x.rewarded ? AppColors.green : AppColors.muted,
                            ),
                          ),
                          title: Text(x.name, style: const TextStyle(fontWeight: FontWeight.w700)),
                          subtitle: Text(
                            [
                              if (x.city != null) x.city!,
                              tr('inscrit le {0}', [_day.format(x.joinedAt.toLocal())]),
                            ].join(' · '),
                          ),
                          trailing: Text(
                            x.rewarded ? tr('Abonné') : tr('Pas encore abonné'),
                            style: TextStyle(
                              color: x.rewarded ? AppColors.green : AppColors.muted,
                              fontWeight: FontWeight.w800,
                            ),
                          ),
                        ),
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

class _Stat extends StatelessWidget {
  const _Stat({required this.value, required this.label});
  final String value;
  final String label;

  @override
  Widget build(BuildContext context) => Glass(
    radius: 18,
    padding: const EdgeInsets.symmetric(vertical: 12),
    child: Column(
      children: [
        Text(value, style: const TextStyle(fontSize: 22, fontWeight: FontWeight.w900)),
        Text(label, style: TextStyle(color: AppColors.muted, fontSize: 12.5)),
      ],
    ),
  );
}

// ───────────────────────────────────────────────────────────── Équipe XIM

/// Moyen de paiement accepté (logo + nom).
class _MethodChip extends StatelessWidget {
  const _MethodChip({required this.logo, required this.label});
  final Widget logo;
  final String label;

  @override
  Widget build(BuildContext context) => Container(
    padding: const EdgeInsets.fromLTRB(6, 5, 11, 5),
    decoration: BoxDecoration(
      color: AppColors.surface(0.85),
      borderRadius: BorderRadius.circular(20),
      border: Border.all(color: AppColors.line),
    ),
    child: Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        logo,
        const SizedBox(width: 6),
        Text(label, style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 12.5)),
      ],
    ),
  );
}

/// « J'ai un code promo » : jours offerts tout de suite, ou remise sur le prochain paiement.
class _PromoEntry extends ConsumerStatefulWidget {
  const _PromoEntry();

  @override
  ConsumerState<_PromoEntry> createState() => _PromoEntryState();
}

class _PromoEntryState extends ConsumerState<_PromoEntry> {
  final _code = TextEditingController();
  bool _open = false;
  bool _busy = false;

  @override
  void dispose() {
    _code.dispose();
    super.dispose();
  }

  Future<void> _apply() async {
    final code = _code.text.trim().toUpperCase();
    if (code.length < 3) return;
    setState(() => _busy = true);
    try {
      final r = await ref.read(repoProvider).redeemPromo(code);
      ref.invalidate(subscriptionProvider);
      ref.invalidate(currentBusinessProvider);
      if (!mounted) return;
      showInfo(
        context,
        r.kind == 'days'
            ? tr('{0} jours de Pro offerts. Merci !', [r.days])
            : tr('Remise de {0} % sur votre prochain paiement', [r.percent]),
      );
      setState(() => _open = false);
    } catch (e) {
      if (mounted) showError(context, e);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    if (!_open) {
      return Center(
        child: TextButton.icon(
          key: const Key('promo_open'),
          onPressed: () => setState(() => _open = true),
          icon: const Icon(Icons.local_offer_rounded, size: 18),
          label: Text(tr('J’ai un code promo')),
        ),
      );
    }
    return Glass(
      key: const Key('promo_card'),
      radius: 20,
      padding: const EdgeInsets.fromLTRB(14, 8, 8, 8),
      child: Row(
        children: [
          Expanded(
            child: TextField(
              key: const Key('promo_code'),
              controller: _code,
              autofocus: true,
              textCapitalization: TextCapitalization.characters,
              onSubmitted: (_) => _apply(),
              decoration: InputDecoration(labelText: tr('Code promo'), hintText: tr('ex. TABASKI30')),
            ),
          ),
          const SizedBox(width: 8),
          SizedBox(
            width: 110,
            child: FilledButton(
              key: const Key('promo_apply'),
              onPressed: _busy ? null : _apply,
              child: Text(_busy ? '…' : tr('Valider')),
            ),
          ),
        ],
      ),
    );
  }
}

/// Remise d'un code promo : payée par Wave / Orange Money, vérifiée par l'équipe XIM.
class _PromoPay extends ConsumerStatefulWidget {
  const _PromoPay({required this.status, required this.cycle});
  final ProStatus status;
  final String cycle;

  @override
  ConsumerState<_PromoPay> createState() => _PromoPayState();
}

class _PromoPayState extends ConsumerState<_PromoPay> {
  final _ref = TextEditingController();
  PayMethod? _method;
  bool _busy = false;

  @override
  void dispose() {
    _ref.dispose();
    super.dispose();
  }

  Future<void> _send() async {
    final method = _method ?? widget.status.methods.firstOrNull;
    if (method == null || _ref.text.trim().length < 4) {
      showInfo(context, tr('Entrez la référence de la transaction (reçue par SMS)'));
      return;
    }
    setState(() => _busy = true);
    try {
      await ref.read(repoProvider).requestProPayment(cycle: widget.cycle, method: method, reference: _ref.text.trim());
      ref.invalidate(subscriptionProvider);
      if (mounted) showInfo(context, tr('Paiement envoyé : l’équipe XIM le vérifie, en général dans l’heure'));
    } catch (e) {
      if (mounted) showError(context, e);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final s = widget.status;
    final promo = s.promo!;
    return Glass(
      key: const Key('promo_pay_card'),
      radius: 22,
      padding: const EdgeInsets.all(16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              const Icon(Icons.local_offer_rounded, color: Color(0xFFDB2777)),
              const SizedBox(width: 8),
              Expanded(
                child: Text(
                  tr('Code {0} : -{1} %', [promo.code, promo.percent]),
                  style: const TextStyle(fontWeight: FontWeight.w900, fontSize: 16),
                ),
              ),
            ],
          ),
          if (promo.label.isNotEmpty) Text(promo.label, style: TextStyle(color: AppColors.muted)),
          const SizedBox(height: 10),
          Text.rich(
            TextSpan(
              children: [
                TextSpan(text: tr('À payer : ')),
                TextSpan(
                  text: moneyShort(s.priceOf(widget.cycle)),
                  style: const TextStyle(fontWeight: FontWeight.w900),
                ),
              ],
            ),
            key: const Key('promo_amount'),
          ),
          if (s.payTo != null) ...[
            const SizedBox(height: 6),
            Text(tr('Envoyez le montant : {0}', [s.payTo]), style: TextStyle(color: AppColors.muted)),
          ],
          const SizedBox(height: 10),
          Wrap(
            spacing: 6,
            runSpacing: 6,
            children: [
              for (final m in s.methods)
                ChoiceChip(
                  label: Text(m.label),
                  selected: (_method ?? s.methods.firstOrNull) == m,
                  onSelected: (_) => setState(() => _method = m),
                ),
            ],
          ),
          const SizedBox(height: 8),
          TextField(
            key: const Key('promo_reference'),
            controller: _ref,
            decoration: InputDecoration(
              labelText: tr('Référence de la transaction'),
              hintText: tr('Reçue par SMS après le paiement'),
            ),
          ),
          const SizedBox(height: 12),
          BusyButton(key: const Key('promo_paid'), label: tr('J’ai payé'), busy: _busy, accent: true, onPressed: _send),
        ],
      ),
    );
  }
}

/// Pourquoi Pro : quatre gains concrets, puis tout ce qui est inclus.
class _Benefits extends StatelessWidget {
  const _Benefits({required this.status, this.feature});
  final ProStatus status;
  final ProFeature? feature;

  static const _groups = <(IconData, Color, String, String, List<ProFeature>)>[
    (
      Icons.storefront_rounded,
      Color(0xFF0E7C4A),
      'Vendez aussi en ligne',
      'Votre boutique à partager sur WhatsApp, Facebook et TikTok. Les clients commandent même quand vous êtes fermé.',
      [ProFeature.shop, ProFeature.delivery, ProFeature.bookingOnline],
    ),
    (
      Icons.groups_rounded,
      Color(0xFF2563EB),
      'Faites-vous aider, gardez le contrôle',
      'Gérants et vendeurs avec chacun ses accès, plusieurs points de vente. Vous voyez tout, même à distance.',
      [ProFeature.team, ProFeature.multiShop],
    ),
    (
      Icons.insights_rounded,
      Color(0xFF9333EA),
      'Sachez ce qui rapporte vraiment',
      'Tout l’historique, le rapport de la semaine, les heures de pointe et les produits qui dorment.',
      [ProFeature.history, ProFeature.insights],
    ),
    (
      Icons.bolt_rounded,
      Color(0xFFB45309),
      'Gagnez du temps chaque jour',
      'Produits illimités, facture fournisseur en photo, assistant, documents rangés, reçus à votre nom.',
      [ProFeature.catalog, ProFeature.invoiceScan, ProFeature.assistant, ProFeature.documents, ProFeature.branding],
    ),
  ];

  @override
  Widget build(BuildContext context) {
    // La fonction qui a amené ici passe en premier
    final groups = [..._groups]..sort((a, b) => (b.$5.contains(feature) ? 1 : 0) - (a.$5.contains(feature) ? 1 : 0));
    return Glass(
      key: const Key('pro_benefits'),
      radius: 22,
      padding: const EdgeInsets.fromLTRB(16, 16, 16, 2),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(tr('Ce que Pro vous apporte'), style: TextStyle(fontWeight: FontWeight.w900, fontSize: 17)),
          const SizedBox(height: 12),
          for (final g in groups)
            Padding(
              padding: const EdgeInsets.only(bottom: 14),
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Container(
                    width: 40,
                    height: 40,
                    decoration: BoxDecoration(
                      color: g.$2.withValues(alpha: 0.12),
                      borderRadius: BorderRadius.circular(12),
                    ),
                    child: Icon(g.$1, color: g.$2, size: 22),
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(tr(g.$3), style: TextStyle(fontWeight: FontWeight.w800, fontSize: 15)),
                        const SizedBox(height: 2),
                        Text(tr(g.$4), style: TextStyle(color: AppColors.muted, fontSize: 13, height: 1.3)),
                      ],
                    ),
                  ),
                ],
              ),
            ),
        ],
      ),
    );
  }
}

/// Tout ce que Pro contient, et ce qui reste gratuit.
class _Included extends StatelessWidget {
  const _Included({required this.status, this.feature});
  final ProStatus status;
  final ProFeature? feature;

  @override
  Widget build(BuildContext context) => Glass(
    key: const Key('pro_included'),
    radius: 22,
    padding: const EdgeInsets.fromLTRB(16, 14, 16, 14),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(tr('Tout est inclus'), style: TextStyle(fontWeight: FontWeight.w800, fontSize: 13.5)),
        const SizedBox(height: 8),
        Wrap(
          spacing: 6,
          runSpacing: 6,
          children: [
            for (final f in ProFeature.values)
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 5),
                decoration: BoxDecoration(
                  color: f == feature ? const Color(0xFFFFF1DC) : AppColors.surface(0.7),
                  borderRadius: BorderRadius.circular(20),
                  border: Border.all(color: f == feature ? const Color(0xFFFF7A00) : AppColors.glassLine),
                ),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Icon(
                      Icons.check_rounded,
                      size: 15,
                      color: f == feature ? const Color(0xFFFF7A00) : AppColors.green,
                    ),
                    const SizedBox(width: 4),
                    Flexible(
                      child: Text(
                        f.label,
                        style: TextStyle(fontSize: 12.5, fontWeight: f == feature ? FontWeight.w800 : FontWeight.w600),
                      ),
                    ),
                  ],
                ),
              ),
          ],
        ),
        const Divider(height: 22),
        Text(
          tr('Toujours gratuit : {0}.', [freeFeatures(status)]),
          style: TextStyle(color: AppColors.muted, fontSize: 12.5),
        ),
      ],
    ),
  );
}

/// Ce qui rassure avant de payer.
class _Reassurance extends StatelessWidget {
  const _Reassurance();

  @override
  Widget build(BuildContext context) => Wrap(
    key: const Key('pro_reassurance'),
    alignment: WrapAlignment.center,
    spacing: 14,
    runSpacing: 6,
    children: [
      for (final t in [
        tr('Sans engagement'),
        tr('Aucun prélèvement automatique'),
        tr('Vos données restent si vous arrêtez'),
      ])
        Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(Icons.verified_rounded, size: 15, color: AppColors.green),
            const SizedBox(width: 4),
            Flexible(
              child: Text(
                t,
                style: TextStyle(fontSize: 12, fontWeight: FontWeight.w700, color: AppColors.ink),
              ),
            ),
          ],
        ),
    ],
  );
}

/// Bouton toujours visible en bas de l'offre.
class _StickyCta extends StatelessWidget {
  const _StickyCta({required this.label, required this.busy, required this.onPressed});
  final String label;
  final bool busy;
  final VoidCallback onPressed;

  @override
  Widget build(BuildContext context) => SafeArea(
    top: false,
    child: Padding(
      padding: const EdgeInsets.fromLTRB(16, 8, 16, 10),
      child: SizedBox(
        height: 54,
        child: BusyButton(key: const Key('pro_cta'), accent: true, label: label, busy: busy, onPressed: onPressed),
      ),
    ),
  );
}
