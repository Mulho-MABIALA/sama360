import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/format.dart';
import '../../core/glass.dart';
import '../../core/models.dart';
import '../../core/providers.dart';
import '../../core/theme.dart';
import '../../core/trades.dart';
import '../../core/widgets.dart';
import '../auth/auth_controller.dart';
import '../profile/profile_screen.dart' show SettingsRow, SettingsSection;
import '../shop/shop_screen.dart' show shopUrl;
import 'business_logo.dart';
import '../../core/i18n.dart';

/// Page « Ma boutique » : tous les réglages de la boutique, rangés par thème.
/// (Ce qui concerne la personne — nom, code secret, déconnexion — est dans « Mon compte ».)
class BusinessSettingsScreen extends ConsumerStatefulWidget {
  const BusinessSettingsScreen({super.key});
  @override
  ConsumerState<BusinessSettingsScreen> createState() => _BusinessSettingsScreenState();
}

class _BusinessSettingsScreenState extends ConsumerState<BusinessSettingsScreen> {
  /// Pays de l'entreprise : indicatif des numéros, paiements mobiles, identifiant fiscal.
  Future<void> _changeCountry(CurrentBusiness b) async {
    var picked = b.country;
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setState) => AlertDialog(
          title: Text(tr('Pays de l’entreprise')),
          content: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              CountryPills(value: picked, onChanged: (c) => setState(() => picked = c)),
              const SizedBox(height: 12),
              Text(
                picked == Country.ci
                    ? tr(
                        'Les numéros tapés sans indicatif seront lus comme des numéros ivoiriens. Les numéros déjà enregistrés ne changent pas.',
                      )
                    : picked == Country.cg
                    ? tr(
                        'Les numéros tapés sans indicatif seront lus comme des numéros congolais. Les numéros déjà enregistrés ne changent pas.',
                      )
                    : tr(
                        'Les numéros tapés sans indicatif seront lus comme des numéros sénégalais. Les numéros déjà enregistrés ne changent pas.',
                      ),
                style: TextStyle(color: AppColors.muted, fontSize: 13),
              ),
            ],
          ),
          actions: dialogActions([
            CancelButton(onPressed: () => Navigator.pop(ctx, false)),
            ConfirmButton(label: tr('Enregistrer'), onPressed: () => Navigator.pop(ctx, true)),
          ]),
        ),
      ),
    );
    if (ok != true || picked == b.country) return;
    try {
      await ref.read(repoProvider).updateCountry(picked.code);
      ref.invalidate(currentBusinessProvider);
      if (mounted) showInfo(context, tr('Pays : {0}', [picked.name]));
    } catch (e) {
      if (mounted) showError(context, e);
    }
  }

  Future<void> _setRequireOpenCash(bool v) async {
    try {
      await ref.read(repoProvider).updateRequireOpenCash(v);
      ref.invalidate(currentBusinessProvider);
      if (mounted) {
        showInfo(
          context,
          v ? tr('Les ventes demandent maintenant une caisse ouverte') : tr('Vente possible caisse fermée'),
        );
      }
    } catch (e) {
      if (mounted) showError(context, e);
    }
  }

  Future<void> _setSupport(bool allow) async {
    try {
      await ref.read(repoProvider).setSupportAccess(allow);
      ref.invalidate(currentBusinessProvider);
      if (mounted) {
        showInfo(
          context,
          allow ? tr('L’équipe XIM peut regarder votre boutique pendant 24 h') : tr('Accès de l’équipe XIM retiré'),
        );
      }
    } catch (e) {
      if (mounted) showError(context, e);
    }
  }

  @override
  Widget build(BuildContext context) {
    final auth = ref.watch(authProvider).value;
    final link = auth?.business;
    final me = auth?.me;
    final canEdit = ref.can('business:update');
    return AuroraScaffold(
      appBar: AppBar(
        title: Text(tr('Ma boutique'), style: TextStyle(fontWeight: FontWeight.w800)),
      ),
      body: AsyncView<CurrentBusiness>(
        value: ref.watch(currentBusinessProvider),
        onRetry: () => ref.invalidate(currentBusinessProvider),
        data: (b) {
          List<Widget> gap(List<Widget> w) => [
            for (var i = 0; i < w.length; i++) ...[if (i > 0) const SizedBox(height: 16), w[i]],
          ];
          return ListView(
            padding: const EdgeInsets.fromLTRB(16, 4, 16, 32),
            children: gap([
              // En-tête : logo (touchable pour le changer), nom, rôle
              Glass(
                radius: 24,
                padding: const EdgeInsets.all(16),
                child: Row(
                  children: [
                    InkWell(
                      key: const Key('business_logo_header'),
                      borderRadius: BorderRadius.circular(16),
                      onTap: canEdit ? () => changeBusinessLogo(context, ref, b) : null,
                      child: BusinessLogo(business: b, size: 60, radius: 16),
                    ),
                    const SizedBox(width: 14),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(b.name, style: const TextStyle(fontSize: 19, fontWeight: FontWeight.w900)),
                          Text(
                            [?link?.roleName, ?b.city].join(' · '),
                            style: TextStyle(color: AppColors.muted, fontSize: 13),
                          ),
                        ],
                      ),
                    ),
                    if ((me?.businesses.length ?? 0) > 1)
                      TextButton(
                        style: TextButton.styleFrom(minimumSize: const Size(0, 40)),
                        onPressed: () => context.push('/business'),
                        child: Text(tr('Changer')),
                      ),
                  ],
                ),
              ),
              if (canEdit)
                SettingsSection(
                  title: tr('Identité'),
                  children: [
                    SettingsRow(
                      key: const Key('trade_row'),
                      icon: Icons.storefront_rounded,
                      color: const Color(0xFF0A8453),
                      label: tr('Métier et services'),
                      value: tradeLabels[b.category] ?? tr('Non précisé'),
                      hint: tr('Les outils montrés sur l’accueil'),
                      onTap: () => context.push('/business/services'),
                    ),
                    SettingsRow(
                      key: const Key('logo_row'),
                      icon: Icons.image_rounded,
                      color: const Color(0xFF7A5AF8),
                      label: tr('Logo'),
                      value: b.logoFileId == null ? tr('Ajouter un logo') : tr('Changer le logo'),
                      hint: tr('Sur vos reçus, factures et devis'),
                      onTap: () => changeBusinessLogo(context, ref, b),
                    ),
                    SettingsRow(
                      icon: Icons.palette_rounded,
                      color: const Color(0xFFDB2777),
                      label: tr('Couleur'),
                      value: tr('Couleur de la boutique'),
                      hint: tr('Boutons, reçus, boutique en ligne'),
                      onTap: () => context.push('/settings/display'),
                    ),
                    SettingsRow(
                      key: const Key('country_row'),
                      icon: Icons.public_rounded,
                      color: const Color(0xFF1D7AF0),
                      label: tr('Pays'),
                      value: b.country.name,
                      hint:
                          '+${b.country.dial} · FCFA (${b.country.currency}) · '
                          '${b.country.mobileMoney.map((m) => m.label).join(', ')}',
                      trailing: CountryFlag(b.country, width: 28),
                      onTap: () => _changeCountry(b),
                    ),
                  ],
                ),
              if (canEdit)
                SettingsSection(
                  title: tr('Encaisser'),
                  children: [
                    SettingsRow(
                      key: const Key('pay_accounts_row'),
                      icon: Icons.qr_code_2_rounded,
                      color: const Color(0xFF0E9384),
                      label: tr('Paiement mobile'),
                      value: b.payAccounts.isEmpty
                          ? tr('À configurer')
                          : b.payAccounts.keys.map((m) => m.label).join(', '),
                      hint: tr('Votre QR et votre numéro, montrés au client à la caisse'),
                      onTap: () => context.push('/business/pay-accounts'),
                    ),
                    SettingsRow(
                      key: const Key('require_cash_row'),
                      icon: Icons.point_of_sale_rounded,
                      color: const Color(0xFFD9822B),
                      label: tr('Caisse obligatoire'),
                      value: b.requireOpenCash ? tr('Activée') : tr('Désactivée'),
                      hint: tr('Obliger à ouvrir la caisse avant de vendre'),
                      trailing: Switch(value: b.requireOpenCash, onChanged: _setRequireOpenCash),
                      onTap: () => _setRequireOpenCash(!b.requireOpenCash),
                    ),
                  ],
                ),
              SettingsSection(
                title: tr('Vendre en ligne'),
                children: [
                  SettingsRow(
                    icon: Icons.language_rounded,
                    color: const Color(0xFF1D7AF0),
                    label: tr('Boutique en ligne'),
                    value: shopUrl(
                      ref.watch(apiBaseUrlProvider),
                      '/s/${b.slug}',
                    ).replaceFirst(RegExp(r'^https?://'), ''),
                    hint: tr('Commandes, produits publiés, partage'),
                    onTap: () => context.push('/shop'),
                  ),
                  if (canEdit)
                    SettingsRow(
                      icon: Icons.event_available_rounded,
                      color: const Color(0xFF7A5AF8),
                      label: tr('Réservation en ligne'),
                      value: tr('Rendez-vous'),
                      hint: tr('Vos clients réservent un service depuis leur téléphone'),
                      onTap: () => context.push('/booking/settings'),
                    ),
                ],
              ),
              if (ref.can('members:read') || canEdit)
                SettingsSection(
                  title: tr('Équipe'),
                  children: [
                    if (ref.can('members:read'))
                      SettingsRow(
                        icon: Icons.groups_rounded,
                        color: const Color(0xFFDB2777),
                        label: tr('Équipe'),
                        value: tr('Mon équipe'),
                        hint: ref.can('members:invite') ? tr('Inviter un vendeur ou un gérant') : null,
                        onTap: () => context.push('/team'),
                      ),
                    if (canEdit)
                      SettingsRow(
                        key: const Key('locations_row'),
                        icon: Icons.place_rounded,
                        color: const Color(0xFF2E90FA),
                        label: tr('Points de vente'),
                        value: switch (ref.watch(locationsProvider).value?.list.length) {
                          null => '',
                          1 => tr('1 boutique'),
                          final n => tr('{0} boutiques', [n]),
                        },
                        hint: tr('Plusieurs boutiques : un stock et une caisse chacune'),
                        onTap: () => context.push('/locations'),
                      ),
                  ],
                ),
              SettingsSection(
                title: tr('Abonnement'),
                children: [
                  SettingsRow(
                    key: const Key('pro_row'),
                    icon: Icons.workspace_premium_rounded,
                    color: const Color(0xFFFF7A00),
                    label: tr('XIM Pro'),
                    value: !b.isPro
                        ? tr('Offre gratuite')
                        : b.trial
                        ? tr('Essai · {0}', [proEndLabel(b.proUntil!)])
                        : tr('Actif · {0}', [proEndLabel(b.proUntil!)]),
                    hint: b.isPro
                        ? tr('Boutique en ligne, vendeurs, livraisons, assistant…')
                        : tr('Passez à Pro pour la boutique en ligne, les vendeurs, les livraisons…'),
                    onTap: () => context.push('/pro'),
                  ),
                  SettingsRow(
                    key: const Key('referral_row'),
                    icon: Icons.card_giftcard_rounded,
                    color: const Color(0xFFDB2777),
                    label: tr('Parrainage'),
                    value: tr('1 mois offert'),
                    hint: tr('4 commerçants invités qui s’abonnent : 1 mois Pro pour vous'),
                    onTap: () => context.push('/referral'),
                  ),
                ],
              ),
              if (link?.role == 'owner')
                SettingsSection(
                  title: tr('Aide de XIM'),
                  children: [
                    SettingsRow(
                      key: const Key('support_row'),
                      icon: Icons.support_agent_rounded,
                      color: const Color(0xFF2E90FA),
                      label: tr('Autoriser l’aide de XIM'),
                      value: b.supportAllowed ? tr('Autorisé jusqu’au {0}', [dateTime(b.supportUntil!)]) : tr('Non'),
                      hint: tr('L’équipe XIM voit votre boutique comme vous, sans rien pouvoir modifier (24 h)'),
                      trailing: Switch(
                        key: const Key('support_switch'),
                        value: b.supportAllowed,
                        onChanged: (v) => _setSupport(v),
                      ),
                      onTap: () => _setSupport(!b.supportAllowed),
                    ),
                  ],
                ),
              if (link?.role == 'owner')
                SettingsSection(
                  title: tr('Supprimer'),
                  children: [
                    SettingsRow(
                      key: const Key('delete_business_row'),
                      icon: Icons.store_mall_directory_outlined,
                      color: AppColors.danger,
                      label: tr('Boutique'),
                      value: tr('Supprimer {0}', [b.name]),
                      hint: tr('30 jours pour changer d’avis'),
                      trailing: Icon(Icons.chevron_right_rounded, color: AppColors.danger),
                      onTap: () => context.push('/business/delete'),
                    ),
                  ],
                ),
            ]),
          );
        },
      ),
    );
  }
}
