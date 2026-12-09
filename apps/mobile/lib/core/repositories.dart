import 'dart:async';
import 'dart:convert';

import 'package:dio/dio.dart' show Options, ResponseType;
import 'package:intl/intl.dart' show DateFormat;

import 'admin_models.dart';
import 'api/api_client.dart';
import 'push.dart' show PushWebConfig;
import 'models.dart';
import 'discount.dart';
import 'offline/kv_store.dart';

/// Toutes les routes de l'API utilisées par l'app, regroupées et typées.
///
/// Hors ligne : les lectures principales gardent leur dernière réponse dans [cache]
/// et la renvoient quand le serveur est injoignable (l'app reste utilisable au marché).
class SamaRepository {
  SamaRepository(this.api, {KeyValueStore? cache}) : cache = cache ?? MemoryStore();
  final ApiClient api;
  final KeyValueStore cache;

  static const cachePrefix = 'cache:v1:';

  /// Clé de cache : par entreprise (ou par utilisateur), chemin et paramètres triés.
  String cacheKey(String path, {Map<String, dynamic>? query, bool user = false}) {
    final q = (query?.entries.where((e) => e.value != null).toList() ?? [])..sort((a, b) => a.key.compareTo(b.key));
    final qs = q.map((e) => '${e.key}=${e.value}').join('&');
    // Le point de vente choisi change les chiffres : il fait partie de la clé
    final scope = user ? 'user' : '${api.businessId ?? '-'}${api.locationId == null ? '' : '@${api.locationId}'}';
    return '$cachePrefix$scope:$path${qs.isEmpty ? '' : '?$qs'}';
  }

  /// Lecture avec repli sur la dernière réponse connue si le réseau manque.
  Future<T> _cachedGet<T>(String path, {Map<String, dynamic>? query, bool user = false}) async {
    final key = cacheKey(path, query: query, user: user);
    try {
      final data = await api.get<T>(path, query: query);
      unawaited(cache.setString(key, jsonEncode(data)));
      return data;
    } on ApiException catch (e) {
      if (!e.isNetwork) rethrow;
      final saved = _fromCache<T>(path, query: query, user: user);
      if (saved == null) rethrow;
      return saved;
    }
  }

  T? _fromCache<T>(String path, {Map<String, dynamic>? query, bool user = false}) {
    final saved = cache.getString(cacheKey(path, query: query, user: user));
    return saved == null ? null : jsonDecode(saved) as T;
  }

  /// Efface les données gardées pour le hors ligne (déconnexion).
  Future<void> clearCache() => cache.removePrefix(cachePrefix);

  // ---------- Authentification ----------
  /// Moyens de recevoir le code (le premier par défaut). Serveur ancien ou injoignable : SMS.
  Future<List<OtpChannel>> otpChannels() async {
    try {
      final r = await api.get<Map<String, dynamic>>('/v1/auth/otp/channels');
      final list = [for (final c in (r['channels'] as List? ?? const [])) ?OtpChannel.fromApi(c as String)];
      return list.isEmpty ? const [OtpChannel.sms] : list;
    } catch (_) {
      return const [OtpChannel.sms];
    }
  }

  Future<OtpTarget> requestOtp(String phone, {OtpChannel? channel}) async {
    final r = await api.post<Map<String, dynamic>>(
      '/v1/auth/otp/request',
      data: {'phone': phone, 'channel': ?channel?.name},
      public: true,
    );
    return OtpTarget(
      r['phone'] as String,
      channel: OtpChannel.fromApi(r['channel'] as String?) ?? channel ?? OtpChannel.sms,
    );
  }

  /// [restored] : compte supprimé il y a moins de 30 jours, rétabli par cette connexion.
  Future<({String access, String refresh, bool restored})> verifyOtp(
    String phone,
    String code, {
    String? deviceId,
  }) async {
    final r = await api.post<Map<String, dynamic>>(
      '/v1/auth/otp/verify',
      data: {'phone': phone, 'code': code, 'deviceId': ?deviceId},
      public: true,
    );
    return (access: r['accessToken'] as String, refresh: r['refreshToken'] as String, restored: r['restored'] == true);
  }

  // ---------- Notifications push ----------

  /// Configuration de la version web (null : notifications web pas encore configurées).
  Future<PushWebConfig?> pushWebConfig() async {
    final r = await api.get<Map<String, dynamic>>('/v1/push/config');
    return PushWebConfig.fromJson(r['web'] as Map<String, dynamic>?);
  }

  Future<void> registerPushToken(String token, String platform) =>
      api.post<void>('/v1/me/push-tokens', data: {'token': token, 'platform': platform});

  Future<void> unregisterPushToken(String token) => api.delete<void>('/v1/me/push-tokens', data: {'token': token});

  // ---------- Suppression (30 jours pour changer d'avis) ----------

  /// Propriétaire : supprime la boutique courante ; [confirmName] = son nom retapé.
  Future<void> deleteBusiness(String confirmName) =>
      api.delete<void>('/v1/business', data: {'confirmName': confirmName});

  Future<List<DeletedBusiness>> deletedBusinesses() async => [
    for (final b in await api.get<List<dynamic>>('/v1/businesses/deleted'))
      DeletedBusiness.fromJson(b as Map<String, dynamic>),
  ];

  Future<void> restoreBusiness(String id) => api.post<void>('/v1/businesses/$id/restore');

  /// Supprime le compte ([confirm] = « SUPPRIMER ») et ses boutiques.
  Future<void> deleteAccount(String confirm) => api.delete<void>('/v1/me', data: {'confirm': confirm});

  Future<void> logout(String refreshToken) =>
      api.post<void>('/v1/auth/logout', data: {'refreshToken': refreshToken}, public: true);

  Future<Me> me() async => Me.fromJson(await _cachedGet<Map<String, dynamic>>('/v1/me', user: true));

  /// Profil gardé sur le téléphone à la dernière connexion (null : jamais chargé ici).
  /// Sert à ouvrir l'app tout de suite, sans attendre le serveur.
  Me? cachedMe() {
    try {
      final j = _fromCache<Map<String, dynamic>>('/v1/me', user: true);
      return j == null ? null : Me.fromJson(j);
    } catch (_) {
      return null;
    }
  }

  /// Couleur de la boutique (« #0A7E4F ») ; null pour revenir au vert XIM.
  Future<void> updateRequireOpenCash(bool value) => api.patch<void>('/v1/business', data: {'requireOpenCash': value});

  /// Métier et services de l'accueil (services null = ceux du métier).
  Future<void> updateTrade({String? category, List<String>? services, bool resetServices = false}) => api.patch<void>(
    '/v1/business',
    data: {'category': ?category, 'services': ?services, if (resetServices) 'services': null},
  );

  // ── XIM Pro et parrainage

  Future<ProStatus> subscription() async => ProStatus.fromJson(await api.get<Map<String, dynamic>>('/v1/subscription'));

  /// « J'ai payé » : référence de la transaction Wave / Orange Money / MoMo.
  Future<PaymentRequest> requestProPayment({
    required String cycle,
    required PayMethod method,
    required String reference,
    String? payerPhone,
  }) async => PaymentRequest.fromJson(
    await api.post<Map<String, dynamic>>(
      '/v1/subscription/requests',
      data: {'cycle': cycle, 'method': method.api, 'reference': reference, 'payerPhone': ?payerPhone},
    ),
  );

  /// Paiement en ligne (Chariow) : adresse de la page de paiement.
  Future<OnlinePayment> startProCheckout({required String cycle, required String email}) async {
    final j = await api.post<Map<String, dynamic>>('/v1/subscription/checkout', data: {'cycle': cycle, 'email': email});
    return OnlinePayment(id: j['paymentId'] as String, checkoutUrl: j['checkoutUrl'] as String?);
  }

  Future<OnlinePayment> onlinePayment(String id) async {
    final j = await api.get<Map<String, dynamic>>('/v1/subscription/online/$id');
    return OnlinePayment(id: j['id'] as String, status: j['status'] as String? ?? 'pending');
  }

  Future<ReferralInfo> referrals() async => ReferralInfo.fromJson(await api.get<Map<String, dynamic>>('/v1/referrals'));

  /// Équipe XIM : validation des paiements Pro.
  Future<bool> isPlatformAdmin() async => (await api.get<Map<String, dynamic>>('/v1/admin/me'))['admin'] == true;

  Future<List<PaymentRequest>> adminPaymentRequests({String status = 'pending'}) async => [
    for (final r in await api.get<List<dynamic>>('/v1/admin/subscription-requests', query: {'status': status}))
      PaymentRequest.fromJson(r as Map<String, dynamic>),
  ];

  Future<void> approvePayment(String id) => api.post<void>('/v1/admin/subscription-requests/$id/approve');

  Future<void> rejectPayment(String id, String? note) =>
      api.post<void>('/v1/admin/subscription-requests/$id/reject', data: {'note': ?note});

  // ───────────── back office de l'équipe XIM

  Future<AdminOverview> adminOverview({int days = 30}) async =>
      AdminOverview.fromJson(await api.get<Map<String, dynamic>>('/v1/admin/overview', query: {'days': days}));

  Future<AdminPage<AdminBusiness>> adminBusinesses(AdminBusinessQuery q) async {
    final j = await api.get<Map<String, dynamic>>('/v1/admin/businesses', query: q.toQuery());
    return AdminPage(
      items: [for (final b in j['items'] as List) AdminBusiness.fromJson(b as Map<String, dynamic>)],
      total: (j['total'] as num).toInt(),
      page: (j['page'] as num).toInt(),
      pageSize: (j['pageSize'] as num).toInt(),
    );
  }

  Future<AdminBusinessDetail> adminBusiness(String id) async =>
      AdminBusinessDetail.fromJson(await api.get<Map<String, dynamic>>('/v1/admin/businesses/$id'));

  Future<void> adminGift(String id, int days, String? reason) =>
      api.post<void>('/v1/admin/businesses/$id/gift', data: {'days': days, 'reason': ?reason});

  Future<void> adminSuspend(String id, String reason) =>
      api.post<void>('/v1/admin/businesses/$id/suspend', data: {'reason': reason});

  Future<void> adminUnsuspend(String id) => api.post<void>('/v1/admin/businesses/$id/unsuspend');

  Future<void> adminRestore(String id) => api.post<void>('/v1/admin/businesses/$id/restore');

  /// Fil d'activité de la plateforme ; `before` : date du dernier élément déjà affiché.
  Future<({List<AdminEvent> items, DateTime? next})> adminActivity({ActivityKind? kind, DateTime? before}) async {
    final j = await api.get<Map<String, dynamic>>(
      '/v1/admin/activity',
      query: {'kind': ?kind?.name, 'before': ?before?.toUtc().toIso8601String(), 'limit': 40},
    );
    return (
      items: [for (final e in j['items'] as List) AdminEvent.fromJson(e as Map<String, dynamic>)],
      next: j['next'] == null ? null : DateTime.parse(j['next'] as String),
    );
  }

  Future<AdminPage<AdminUser>> adminUsers({String? q, bool? suspended, int page = 1}) async {
    final j = await api.get<Map<String, dynamic>>(
      '/v1/admin/users',
      query: {
        if (q != null && q.trim().isNotEmpty) 'q': q.trim(),
        'status': ?(suspended == null ? null : (suspended ? 'suspended' : 'active')),
        'page': page,
      },
    );
    return AdminPage(
      items: [for (final u in j['items'] as List) AdminUser.fromJson(u as Map<String, dynamic>)],
      total: (j['total'] as num).toInt(),
      page: (j['page'] as num).toInt(),
      pageSize: (j['pageSize'] as num).toInt(),
    );
  }

  Future<void> adminSuspendUser(String id, String reason) =>
      api.post<void>('/v1/admin/users/$id/suspend', data: {'reason': reason});

  Future<void> adminUnsuspendUser(String id) => api.post<void>('/v1/admin/users/$id/unsuspend');

  Future<List<AdminAnnouncement>> adminAnnouncements() async => [
    for (final a in await api.get<List<dynamic>>('/v1/admin/announcements'))
      AdminAnnouncement.fromJson(a as Map<String, dynamic>),
  ];

  /// Envoie une annonce ; renvoie le nombre de boutiques qui l'ont reçue.
  Future<int> adminAnnounce(
    String title,
    String body, {
    String? country,
    String? plan,
    String? category,
    int? inactiveDays,
  }) async {
    final j = await api.post<Map<String, dynamic>>(
      '/v1/admin/announcements',
      data: {
        'title': title,
        'body': body,
        'country': ?country,
        'plan': ?plan,
        'category': ?category,
        'inactiveDays': ?inactiveDays,
      },
    );
    return (j['recipients'] as num).toInt();
  }

  // ── Croissance et sécurité (back office)
  Future<AdminOtpStats> adminOtp({int days = 30}) async =>
      AdminOtpStats.fromJson(await api.get<Map<String, dynamic>>('/v1/admin/otp', query: {'days': days}));

  Future<void> adminBlockPrefix(String prefix, String reason) =>
      api.post<void>('/v1/admin/otp/blocks', data: {'prefix': prefix, 'reason': reason});

  Future<void> adminUnblockPrefix(String prefix) =>
      api.delete<void>('/v1/admin/otp/blocks/${Uri.encodeComponent(prefix)}');

  Future<List<SalesAgent>> adminAgents() async => [
    for (final a in (await api.get<Map<String, dynamic>>('/v1/admin/agents'))['items'] as List)
      SalesAgent.fromJson(a as Map<String, dynamic>),
  ];

  Future<String> adminSaveAgent({
    String? id,
    required String name,
    String? phone,
    String? zone,
    required int perActive,
    required int perPro,
  }) async {
    final j = await api.post<Map<String, dynamic>>(
      id == null ? '/v1/admin/agents' : '/v1/admin/agents/$id',
      data: {'name': name, 'phone': ?phone, 'zone': ?zone, 'perActive': perActive, 'perPro': perPro},
    );
    return j['code'] as String? ?? '';
  }

  Future<void> adminAgentActive(String id, bool active) =>
      api.post<void>('/v1/admin/agents/$id/active', data: {'active': active});

  Future<void> adminPayAgent(String id, int amount, {String? note}) =>
      api.post<void>('/v1/admin/agents/$id/payouts', data: {'amount': amount, 'note': ?note});

  Future<List<PromoCode>> adminPromos() async => [
    for (final p in (await api.get<Map<String, dynamic>>('/v1/admin/promos'))['items'] as List)
      PromoCode.fromJson(p as Map<String, dynamic>),
  ];

  Future<void> adminAddPromo({
    required String code,
    required String label,
    required String kind,
    int? days,
    int? percent,
    int? maxUses,
    DateTime? endsAt,
  }) => api.post<void>(
    '/v1/admin/promos',
    data: {
      'code': code,
      'label': label,
      'kind': kind,
      'days': ?days,
      'percent': ?percent,
      'maxUses': ?maxUses,
      'endsAt': ?endsAt?.toUtc().toIso8601String(),
    },
  );

  Future<void> adminPromoActive(String code, bool active) =>
      api.post<void>('/v1/admin/promos/$code/active', data: {'active': active});

  Future<void> adminReplyFeedback(String id, String reply) =>
      api.post<void>('/v1/admin/feedback/$id/reply', data: {'reply': reply});

  /// Nombre de boutiques touchées par une annonce ciblée.
  Future<int> adminAudience({String? country, String? plan, String? category, int? inactiveDays}) async =>
      ((await api.post<Map<String, dynamic>>(
                '/v1/admin/announcements/audience',
                data: {'country': ?country, 'plan': ?plan, 'category': ?category, 'inactiveDays': ?inactiveDays},
              ))['count']
              as num)
          .toInt();

  /// Vue support : jeton de lecture seule (30 min) pour ouvrir la boutique comme le commerçant.
  Future<String> adminSupportView(String businessId) async =>
      (await api.post<Map<String, dynamic>>('/v1/admin/businesses/$businessId/support-view'))['accessToken'] as String;

  Future<AdminOrders> adminOrders({OrderState? status, int days = 30}) async => AdminOrders.fromJson(
    await api.get<Map<String, dynamic>>('/v1/admin/orders', query: {'status': ?status?.api, 'days': days}),
  );

  Future<List<TeamMember>> adminTeam() async => [
    for (final m in await api.get<List<dynamic>>('/v1/admin/team')) TeamMember.fromJson(m as Map<String, dynamic>),
  ];

  Future<void> adminAddTeam(String phone) => api.post<void>('/v1/admin/team', data: {'phone': phone});

  Future<void> adminRemoveTeam(String userId) => api.delete<void>('/v1/admin/team/$userId');

  /// Export Excel (CSV « ; ») : `businesses`, `payments` ou `users`.
  Future<List<int>> adminExport(String kind) => api.getBytes('/v1/admin/export/$kind');

  Future<AdminFinances> adminFinances() async =>
      AdminFinances.fromJson(await api.get<Map<String, dynamic>>('/v1/admin/finances'));

  Future<List<PlatformExpense>> adminExpenses({String? month}) async => [
    for (final e in await api.get<List<dynamic>>('/v1/admin/expenses', query: {'month': ?month}))
      PlatformExpense.fromJson(e as Map<String, dynamic>),
  ];

  Future<void> adminAddExpense({
    required String label,
    required ExpenseCategory category,
    required int amount,
    required DateTime spentOn,
    String? note,
  }) => api.post<void>(
    '/v1/admin/expenses',
    data: {
      'label': label,
      'category': category.name,
      'amount': amount,
      'spentOn': spentOn.toIso8601String().substring(0, 10),
      'note': ?note,
    },
  );

  Future<void> adminDeleteExpense(String id) => api.delete<void>('/v1/admin/expenses/$id');

  Future<AdminSystem> adminSystem() async => AdminSystem(await api.get<Map<String, dynamic>>('/v1/admin/system'));

  /// Suggestion envoyée depuis le profil (rattachée à l'entreprise ouverte).
  Future<void> sendFeedback(FeedbackKind kind, String message, {String? businessId, String? appVersion}) =>
      api.post<void>(
        '/v1/feedback',
        data: {'kind': kind.api, 'message': message, 'businessId': ?businessId, 'appVersion': ?appVersion},
      );

  Future<({List<AdminFeedback> items, Map<FeedbackStatus, int> counts})> adminFeedback(FeedbackStatus status) async {
    final j = await api.get<Map<String, dynamic>>('/v1/admin/feedback', query: {'status': status.api});
    final c = j['counts'] as Map<String, dynamic>? ?? const {};
    return (
      items: [for (final f in j['items'] as List) AdminFeedback.fromJson(f as Map<String, dynamic>)],
      counts: {for (final s in FeedbackStatus.values) s: (c[s.api] as num?)?.toInt() ?? 0},
    );
  }

  Future<void> adminSetFeedback(String id, FeedbackStatus status) =>
      api.patch<void>('/v1/admin/feedback/$id', data: {'status': status.api});

  Future<({List<AdminPayment> items, bool hasMore})> adminPayments({
    AdminPayStatus? status,
    bool? online,
    int page = 1,
  }) async {
    final j = await api.get<Map<String, dynamic>>(
      '/v1/admin/payments',
      query: {
        'status': ?status?.api,
        'source': ?(online == null ? null : (online ? 'online' : 'manual')),
        'page': page,
      },
    );
    return (
      items: [for (final p in j['items'] as List) AdminPayment.fromJson(p as Map<String, dynamic>)],
      hasMore: j['hasMore'] == true,
    );
  }

  Future<void> updateCountry(String code) => api.patch<void>('/v1/business', data: {'country': code});

  /// Numéros et liens de paiement mobile (remplace l'ensemble ; vides = retirés).
  Future<void> updatePayAccounts(Map<PayMethod, PayAccount> accounts) => api.patch<void>(
    '/v1/business',
    data: {
      'payAccounts': {for (final e in accounts.entries) e.key.api: e.value.toJson()},
    },
  );

  Future<void> updateBrandColor(String? hex) => api.patch<void>('/v1/business', data: {'brandColor': hex});

  /// Langue du compte : celle des notifications envoyées sur le téléphone.
  Future<void> updateLocale(String lang) => api.patch<void>('/v1/me', data: {'locale': lang});

  Future<void> updateName(String fullName) => api.patch<void>('/v1/me', data: {'fullName': fullName});

  /// Nom et e-mail (e-mail vide = retiré).
  Future<void> updateProfile({required String fullName, String? email}) =>
      api.patch<void>('/v1/me', data: {'fullName': fullName, 'email': (email ?? '').isEmpty ? null : email});

  Future<void> uploadAvatar(List<int> bytes, {String filename = 'photo.jpg'}) =>
      api.upload<void>('/v1/me/avatar', bytes, filename: filename);

  Future<void> deleteAvatar() => api.delete<void>('/v1/me/avatar');

  /// Ferme les sessions sur tous les appareils.
  Future<void> logoutAll() => api.post<void>('/v1/me/logout-all');

  // ---------- Entreprises ----------
  Future<String> createBusiness({
    required String name,
    String? category,
    String? city,
    String? focus,
    String? country,
    String? referralCode,
  }) async {
    final r = await api.post<Map<String, dynamic>>(
      '/v1/businesses',
      data: {
        'name': name,
        'category': ?category,
        'city': ?city,
        'focus': ?focus,
        'country': ?country,
        'referralCode': ?referralCode,
      },
    );
    return (r['business'] as Map)['id'] as String;
  }

  /// Premiers pas : activité, guide masqué, étapes faites (d'après les données de la boutique).
  Future<Onboarding> onboarding() async =>
      Onboarding.fromJson(await api.get<Map<String, dynamic>>('/v1/business/onboarding'));

  /// Activité de la boutique : « products », « services » ou « both ».
  Future<void> setFocus(String focus) => api.patch<void>('/v1/business', data: {'focus': focus});

  Future<void> dismissOnboarding() => api.patch<void>('/v1/business', data: {'onboardingDismissed': true});

  Future<CurrentBusiness> currentBusiness() async =>
      CurrentBusiness.fromJson(await _cachedGet<Map<String, dynamic>>('/v1/business'));

  /// Variantes d'un produit (taille, couleur…) : renvoie les variantes à jour.
  Future<List<Product>> setVariants(String productId, List<VariantAxis> axes, List<VariantDraft> variants) async {
    final r = await api.put<Map<String, dynamic>>(
      '/v1/catalog/products/$productId/variants',
      data: {
        'axes': [for (final a in axes) a.toJson()],
        'variants': [for (final v in variants) v.toJson()],
      },
    );
    return [for (final v in (r['variants'] as List)) Product.fromJson(v as Map<String, dynamic>)];
  }

  /// Logo de l'entreprise (factures, devis, reçus).
  Future<void> uploadBusinessLogo(List<int> bytes, {String filename = 'logo.png'}) =>
      api.upload<void>('/v1/business/logo', bytes, filename: filename);

  /// « Autoriser l'aide de XIM » (24 h, lecture seule) ou retirer l'accès.
  Future<void> setSupportAccess(bool allow) => api.post<void>('/v1/business/support-access', data: {'allow': allow});

  /// Code promo saisi sur l'écran Pro : jours offerts ou remise sur le prochain paiement.
  Future<({String kind, int? days, int? percent, String label})> redeemPromo(String code) async {
    final j = await api.post<Map<String, dynamic>>('/v1/subscription/promo', data: {'code': code});
    return (
      kind: j['kind'] as String,
      days: (j['days'] as num?)?.toInt(),
      percent: (j['percent'] as num?)?.toInt(),
      label: j['label'] as String? ?? '',
    );
  }

  /// Mes suggestions et les réponses de l'équipe XIM.
  Future<List<MyFeedback>> myFeedback() async {
    final j = await api.get<Map<String, dynamic>>('/v1/feedback/mine');
    return [for (final f in j['items'] as List) MyFeedback.fromJson(f as Map<String, dynamic>)];
  }

  Future<void> deleteBusinessLogo() => api.delete<void>('/v1/business/logo');

  final _fileCache = <String, List<int>>{};

  /// Octets d'un fichier public (logo pour les PDF), gardés en mémoire.
  Future<List<int>?> fileBytes(String fileId) async {
    final hit = _fileCache[fileId];
    if (hit != null) return hit;
    try {
      final r = await api.dio.get<List<int>>(
        '/v1/files/$fileId',
        options: Options(responseType: ResponseType.bytes, extra: {'public': true}),
      );
      return _fileCache[fileId] = r.data!;
    } catch (_) {
      return null; // hors ligne : document sans logo
    }
  }

  // ---------- Catalogue ----------
  Future<List<Category>> categories() async => (await _cachedGet<List<dynamic>>(
    '/v1/catalog/categories',
  )).map((e) => Category.fromJson(e as Map<String, dynamic>)).toList();

  Future<List<Product>> products({String? search, String? categoryId}) async {
    const path = '/v1/catalog/products';
    const all = {'limit': 100};
    List<Product> parse(Map<String, dynamic> r) =>
        (r['data'] as List).map((e) => Product.fromJson(e as Map<String, dynamic>)).toList();
    if (search == null && categoryId == null) return parse(await _cachedGet<Map<String, dynamic>>(path, query: all));
    try {
      return parse(
        await api.get<Map<String, dynamic>>(path, query: {...all, 'search': search, 'categoryId': categoryId}),
      );
    } on ApiException catch (e) {
      // Hors ligne : recherche dans le dernier catalogue connu
      final saved = e.isNetwork ? _fromCache<Map<String, dynamic>>(path, query: all) : null;
      if (saved == null) rethrow;
      final q = search?.toLowerCase();
      return parse(saved)
          .where(
            (p) =>
                (categoryId == null || p.categoryId == categoryId) && (q == null || p.name.toLowerCase().contains(q)),
          )
          .toList();
    }
  }

  Future<Product> createProduct({
    required String name,
    required int price,
    int cost = 0,
    String? categoryId,
    int lowStockThreshold = 5,
    String? key,
  }) async => Product.fromJson(
    await api.post<Map<String, dynamic>>(
      '/v1/catalog/products',
      key: key,
      data: {
        'name': name,
        'price': price,
        'cost': cost,
        'categoryId': ?categoryId,
        'lowStockThreshold': lowStockThreshold,
      },
    ),
  );

  /// « Ma journée » : ventes, argent, crédits, caisse, stock d'un jour (aujourd'hui par défaut).
  Future<DayOverview> dayOverview({String? date}) async =>
      DayOverview.fromJson(await api.get<Map<String, dynamic>>('/v1/sales/day-summary', query: {'date': ?date}));

  /// Ce qu'il faut recommander bientôt, d'après le rythme des ventes.
  Future<({List<ReorderItem> items, int? estimatedCost})> reorder() async {
    final j = await api.get<Map<String, dynamic>>('/v1/inventory/reorder');
    return (
      items: [for (final i in (j['items'] as List?) ?? const []) ReorderItem.fromJson(i as Map<String, dynamic>)],
      estimatedCost: (j['estimatedCost'] as num?)?.toInt(),
    );
  }

  /// Inventaire : quantités comptées par produit ; les écarts corrigent le stock.
  Future<StockCount> countStock(Map<String, double> counted, {String? note}) async => StockCount.fromJson(
    await api.post<Map<String, dynamic>>(
      '/v1/inventory/counts',
      data: {
        'items': [
          for (final e in counted.entries) {'productId': e.key, 'counted': e.value},
        ],
        'note': ?note,
      },
    ),
  );

  Future<List<StockCount>> stockCounts() async => [
    for (final c in await api.get<List<dynamic>>('/v1/inventory/counts'))
      StockCount.fromJson(c as Map<String, dynamic>),
  ];

  Future<StockCount> stockCount(String id) async =>
      StockCount.fromJson(await api.get<Map<String, dynamic>>('/v1/inventory/counts/$id'));

  /// Fichier Excel modèle pour importer des articles.
  Future<List<int>> importTemplate() => api.getBytes('/v1/catalog/import/template');

  /// Import d'articles depuis Excel ou CSV ; [dryRun] : aperçu seulement, rien n'est enregistré.
  Future<ImportSummary> importProducts(List<int> bytes, String filename, {bool dryRun = false}) async =>
      ImportSummary.fromJson(
        await api.upload<Map<String, dynamic>>(
          '/v1/catalog/import',
          bytes,
          filename: filename,
          fields: {if (dryRun) 'dryRun': '1'},
          receiveTimeout: const Duration(minutes: 2),
        ),
      );

  /// Envoie (ou remplace) la photo d'un produit.
  Future<Product> uploadProductImage(String productId, List<int> bytes, {String filename = 'photo.jpg'}) async =>
      Product.fromJson(
        await api.upload<Map<String, dynamic>>('/v1/catalog/products/$productId/image', bytes, filename: filename),
      );

  Future<Product> product(String id) async =>
      Product.fromJson(await _cachedGet<Map<String, dynamic>>('/v1/catalog/products/$id'));

  /// Produit par code-barres ou référence (scan) ; null si inconnu.
  Future<Product?> productByCode(String code) async {
    try {
      return Product.fromJson(
        await api.get<Map<String, dynamic>>('/v1/catalog/products/by-code/${Uri.encodeComponent(code)}'),
      );
    } on ApiException catch (e) {
      if (e.status == 404) return null;
      if (!e.isNetwork) rethrow;
      // Hors ligne : recherche dans le dernier catalogue connu
      final saved = _fromCache<Map<String, dynamic>>('/v1/catalog/products', query: {'limit': 100});
      if (saved == null) rethrow;
      return (saved['data'] as List)
          .map((e) => Product.fromJson(e as Map<String, dynamic>))
          .where((p) => p.barcode == code || p.sku == code)
          .firstOrNull;
    }
  }

  /// [key] : clé d'idempotence d'une création (un nouvel appui ne crée pas un 2e produit).
  Future<Product> saveProduct(ProductDraft d, {String? id, String? key}) async => Product.fromJson(
    id == null
        ? await api.post<Map<String, dynamic>>('/v1/catalog/products', data: d.toJson(), key: key)
        : await api.patch<Map<String, dynamic>>('/v1/catalog/products/$id', data: d.toJson()),
  );

  Future<void> deleteProduct(String id) => api.delete<void>('/v1/catalog/products/$id');

  Future<Category> createCategory(String name) async =>
      Category.fromJson(await api.post<Map<String, dynamic>>('/v1/catalog/categories', data: {'name': name.trim()}));

  Future<void> renameCategory(String id, String name) =>
      api.patch<void>('/v1/catalog/categories/$id', data: {'name': name.trim()});

  Future<void> deleteCategory(String id) => api.delete<void>('/v1/catalog/categories/$id');

  Future<void> deleteProductImage(String productId) => api.delete<void>('/v1/catalog/products/$productId/image');

  /// Galerie : ajoute une photo à la suite (5 au plus).
  Future<Product> addProductImage(String productId, List<int> bytes, {String filename = 'photo.jpg'}) async =>
      Product.fromJson(
        await api.upload<Map<String, dynamic>>('/v1/catalog/products/$productId/images', bytes, filename: filename),
      );

  /// Galerie : retire une photo.
  Future<Product> removeProductImage(String productId, String fileId) async =>
      Product.fromJson(await api.delete<Map<String, dynamic>>('/v1/catalog/products/$productId/images/$fileId'));

  /// Galerie : nouvel ordre (la première devient la photo principale).
  Future<Product> orderProductImages(String productId, List<String> fileIds) async => Product.fromJson(
    await api.put<Map<String, dynamic>>('/v1/catalog/products/$productId/images', data: {'fileIds': fileIds}),
  );

  /// Adresse publique d'un fichier (photo de produit).
  String fileUrl(String fileId) => '${api.dio.options.baseUrl}/v1/files/$fileId';

  // ---------- Stock ----------
  Future<StockOverview> stock({bool lowOnly = false}) async => StockOverview.fromJson(
    await _cachedGet<Map<String, dynamic>>('/v1/inventory/stock', query: {'lowOnly': lowOnly ? 'true' : null}),
  );

  Future<void> addStock(String productId, double quantity, {int? unitCost}) => api.post<void>(
    '/v1/inventory/movements',
    data: {'productId': productId, 'type': 'purchase', 'quantity': quantity, 'unitCost': ?unitCost},
  );

  // ---------- Ventes ----------
  /// Corps de POST /v1/sales. L'identifiant vient du téléphone : renvoyer la même vente
  /// (hors ligne, réseau coupé pendant la réponse) ne crée jamais de doublon.
  static Map<String, dynamic> saleBody({
    required String id,
    String? customerId,
    required List<({String productId, double quantity})> items,
    required List<({PayMethod method, int amount})> payments,
    DateTime? soldAt,
    int redeemRewards = 0,
    // Par ligne : suppléments (restaurant), IMEI (téléphonie), remise
    Map<int, Map<String, Object>> details = const {},
    // Remise sur toute la vente (en F)
    int discount = 0,
  }) => {
    'id': id,
    'customerId': ?customerId,
    'items': [
      for (final (n, i) in items.indexed) {'productId': i.productId, 'quantity': i.quantity, ...?details[n]},
    ],
    'payments': [
      for (final p in payments) {'method': p.method.api, 'amount': p.amount},
    ],
    if (soldAt != null) 'soldAt': soldAt.toUtc().toIso8601String(),
    if (redeemRewards > 0) 'redeemRewards': redeemRewards,
    if (discount > 0) 'discount': discount,
  };

  Future<SaleResult> createSale({
    required String id,
    String? customerId,
    required List<({String productId, double quantity})> items,
    required List<({PayMethod method, int amount})> payments,
  }) => postSale(saleBody(id: id, customerId: customerId, items: items, payments: payments));

  /// Envoie une vente déjà préparée, éventuellement pour une autre entreprise que la courante.
  Future<SaleResult> postSale(Map<String, dynamic> body, {String? businessId}) async =>
      SaleResult.fromJson(await api.post<Map<String, dynamic>>('/v1/sales', data: body, businessId: businessId));

  /// Annule une vente : stock remis, paiements et points de fidélité repris (motif obligatoire).
  Future<void> voidSale(String id, String reason) =>
      api.post<Map<String, dynamic>>('/v1/sales/$id/void', data: {'reason': reason});

  /// Retour d'articles : stock remis, dette réduite d'abord, puis argent rendu par [method].
  Future<SaleDetail> returnItems(
    String saleId,
    Map<String, double> quantities, {
    PayMethod? method,
    String? reason,
  }) async => SaleDetail.fromJson(
    await api.post<Map<String, dynamic>>(
      '/v1/sales/$saleId/returns',
      data: {
        'items': [
          for (final e in quantities.entries)
            if (e.value > 0) {'saleItemId': e.key, 'quantity': e.value},
        ],
        'method': ?method?.api,
        'reason': ?reason,
      },
    ),
  );

  /// Le vendeur demande l'annulation d'une de ses ventes (le gérant décide).
  Future<void> requestVoid(String id, String reason) =>
      api.post<Map<String, dynamic>>('/v1/sales/$id/void-request', data: {'reason': reason});

  /// Le gérant refuse la demande d'annulation : la vente reste valable.
  Future<void> rejectVoid(String id, {String? reason}) =>
      api.post<Map<String, dynamic>>('/v1/sales/$id/void-request/reject', data: {'reason': ?reason});

  /// Ventes dont un vendeur demande l'annulation (gérant).
  Future<List<SaleSummary>> salesPendingVoid() async {
    final r = await api.get<Map<String, dynamic>>('/v1/sales', query: {'voidRequest': 'pending', 'limit': 50});
    return (r['data'] as List).map((e) => SaleSummary.fromJson(e as Map<String, dynamic>)).toList();
  }

  Future<SaleDetail> sale(String id) async =>
      SaleDetail.fromJson(await _cachedGet<Map<String, dynamic>>('/v1/sales/$id'));

  /// Ventes d'une journée (aujourd'hui par défaut), les plus récentes d'abord.
  /// [mine] : seulement les ventes du vendeur connecté.
  Future<List<SaleSummary>> salesOfDay([DateTime? day, bool mine = false]) async {
    final d = (day ?? DateTime.now()).toUtc().toIso8601String().substring(0, 10);
    final r = await _cachedGet<Map<String, dynamic>>(
      '/v1/sales',
      query: {'from': d, 'to': d, 'limit': 100, 'mine': mine ? 'true' : null},
    );
    return (r['data'] as List).map((e) => SaleSummary.fromJson(e as Map<String, dynamic>)).toList();
  }

  /// Dettes remboursées sur une période (dates comprises) : affichées avec les ventes.
  Future<List<Repayment>> repaymentsBetween(DateTime from, DateTime to) async {
    String d(DateTime x) => DateFormat('yyyy-MM-dd').format(x);
    final r = await _cachedGet<List<dynamic>>('/v1/sales/repayments', query: {'from': d(from), 'to': d(to)});
    return [for (final e in r) Repayment.fromJson(e as Map<String, dynamic>)];
  }

  /// Historique : ventes d'une période (dates comprises), par pages de 50, avec les totaux de la période.
  Future<SalesPage> salesBetween(DateTime from, DateTime to, {bool mine = false, String? cursor}) async {
    String d(DateTime x) => DateFormat('yyyy-MM-dd').format(x);
    final r = await _cachedGet<Map<String, dynamic>>(
      '/v1/sales',
      query: {
        'from': d(from),
        'to': d(to),
        'limit': 50,
        'withTotals': 'true',
        'mine': mine ? 'true' : null,
        'cursor': ?cursor,
      },
    );
    final t = r['totals'] as Map<String, dynamic>?;
    return SalesPage(
      (r['data'] as List).map((e) => SaleSummary.fromJson(e as Map<String, dynamic>)).toList(),
      next: r['nextCursor'] as String?,
      count: (t?['count'] as num?)?.toInt() ?? 0,
      amount: (t?['amount'] as num?)?.toInt() ?? 0,
      due: (t?['due'] as num?)?.toInt() ?? 0,
    );
  }

  /// Reçus dont le numéro correspond (« 42 », « VEN-2026-0042 »), tous les jours.
  Future<List<SaleSummary>> salesByNumber(String number) async {
    final r = await api.get<Map<String, dynamic>>('/v1/sales', query: {'number': number, 'limit': 50});
    return (r['data'] as List).map((e) => SaleSummary.fromJson(e as Map<String, dynamic>)).toList();
  }

  Future<DaySummary> todaySummary() async =>
      DaySummary.fromJson(await _cachedGet<Map<String, dynamic>>('/v1/sales/summary'));

  /// Ma journée de vendeur.
  Future<MyDay> myDay() async => MyDay.fromJson(await _cachedGet<Map<String, dynamic>>('/v1/sales/my-day'));

  /// [key] : clé d'idempotence (une seule dépense même si l'envoi est répété).
  /// [method] : d'où sort l'argent (espèces de la caisse par défaut, ou Wave, Orange Money…).
  Future<void> addExpense({
    required String category,
    required int amount,
    PayMethod method = PayMethod.cash,
    String? key,
  }) => api.post<void>(
    '/v1/sales/expenses',
    data: {'category': category, 'amount': amount, 'method': method.api},
    key: key,
  );

  // ---------- Clients et carnet de crédit ----------
  Future<List<Contact>> customers({String? search}) async {
    const path = '/v1/contacts';
    const all = {'limit': 100, 'type': 'customer'};
    List<Contact> parse(Map<String, dynamic> r) =>
        (r['data'] as List).map((e) => Contact.fromJson(e as Map<String, dynamic>)).toList();
    if (search == null || search.isEmpty) return parse(await _cachedGet<Map<String, dynamic>>(path, query: all));
    try {
      return parse(await api.get<Map<String, dynamic>>(path, query: {...all, 'search': search}));
    } on ApiException catch (e) {
      final saved = e.isNetwork ? _fromCache<Map<String, dynamic>>(path, query: all) : null;
      if (saved == null) rethrow;
      final q = search.toLowerCase();
      final digits = search.replaceAll(RegExp(r'\D'), '');
      return parse(saved)
          .where(
            (c) =>
                c.name.toLowerCase().contains(q) ||
                (digits.length >= 3 && (c.phone ?? '').replaceAll(RegExp(r'\D'), '').contains(digits)),
          )
          .toList();
    }
  }

  /// Annuaire clients avec soldes, achats et totaux (en-tête).
  Future<CustomerList> customerList({
    String? search,
    CustomerFilter filter = CustomerFilter.all,
    CustomerSort sort = CustomerSort.name,
  }) async {
    final query = {
      'filter': filter.api,
      'sort': sort.api,
      'limit': 100,
      'search': ?(search?.isEmpty ?? true ? null : search),
    };
    return CustomerList.fromJson(await _cachedGet<Map<String, dynamic>>('/v1/customers', query: query));
  }

  Future<CustomerOverview> customerOverview(String id) async =>
      CustomerOverview.fromJson(await _cachedGet<Map<String, dynamic>>('/v1/customers/$id'));

  /// Crée ou modifie une fiche client. Le plafond n'est envoyé que si l'utilisateur peut le fixer.
  Future<Contact> saveCustomer(
    CustomerDraft draft, {
    String? id,
    bool withLimit = true,
    String type = 'customer',
    String? key,
  }) async {
    final data = {...draft.toJson(withLimit: withLimit), if (id == null) 'type': type};
    return Contact.fromJson(
      id == null
          ? await api.post<Map<String, dynamic>>('/v1/contacts', data: data, key: key)
          : await api.patch<Map<String, dynamic>>('/v1/contacts/$id', data: data),
    );
  }

  Future<void> deleteCustomer(String id) => api.delete<void>('/v1/contacts/$id');

  /// Reprise d'une ancienne dette (montant positif) ou remise de dette (négatif). Renvoie le nouveau solde.
  Future<int> adjustBalance(String customerId, {required int amount, required String reason, String? key}) async {
    final r = await api.post<Map<String, dynamic>>(
      '/v1/customers/$customerId/adjustments',
      data: {'amount': amount, 'reason': reason},
      key: key,
    );
    return (r['balance'] as num).toInt();
  }

  /// Note qu'un rappel de paiement vient d'être envoyé.
  Future<void> markReminded(String customerId, String channel) =>
      api.post<void>('/v1/customers/$customerId/reminders', data: {'channel': channel});

  Future<Contact> createCustomer({required String name, String? phone, String? key}) async => Contact.fromJson(
    await api.post<Map<String, dynamic>>('/v1/contacts', data: {'name': name, 'phone': ?phone}, key: key),
  );

  Future<List<Debtor>> debtors() async => (await _cachedGet<List<dynamic>>(
    '/v1/sales/debtors',
  )).map((e) => Debtor.fromJson(e as Map<String, dynamic>)).toList();

  Future<Ledger> ledger(String customerId) async =>
      Ledger.fromJson(await _cachedGet<Map<String, dynamic>>('/v1/sales/customers/$customerId/ledger'));

  /// Remboursement d'une dette. [key] : clé d'idempotence (un seul remboursement même si l'envoi est répété).
  Future<int> repay(String customerId, int amount, PayMethod method, {String? key}) async {
    final r = await api.post<Map<String, dynamic>>(
      '/v1/sales/customers/$customerId/repayments',
      data: {'amount': amount, 'method': method.api},
      key: key,
    );
    return (r['balance'] as num).toInt();
  }

  // ---------- Achats et fournisseurs ----------
  Future<PurchaseList> purchases({PurchaseFilter filter = PurchaseFilter.all, String? supplierId}) async =>
      PurchaseList.fromJson(
        await _cachedGet<Map<String, dynamic>>(
          '/v1/purchases',
          query: {'filter': filter.api, 'limit': 100, 'supplierId': ?supplierId},
        ),
      );

  Future<PurchaseDetail> purchase(String id) async =>
      PurchaseDetail.fromJson(await _cachedGet<Map<String, dynamic>>('/v1/purchases/$id'));

  /// Corps de POST /v1/purchases (et PATCH, sans id, réception ni paiement).
  static Map<String, dynamic> purchaseBody({
    String? id,
    required String supplierId,
    required List<PurchaseLineDraft> lines,
    DateTime? expectedDate,
    String? note,
    bool draft = false,
    bool receive = false,
    ({int amount, PayMethod method})? payment,
  }) => {
    'id': ?id,
    'supplierId': supplierId,
    'lines': [for (final l in lines) l.toJson()],
    'expectedDate': expectedDate == null ? null : DateFormat('yyyy-MM-dd').format(expectedDate),
    'note': (note ?? '').trim().isEmpty ? null : note!.trim(),
    'draft': draft,
    if (receive) 'receive': true,
    if (payment != null) 'payment': {'amount': payment.amount, 'method': payment.method.api},
  };

  /// Facture fournisseur en photo → proposition d'achat (la lecture prend de 5 à 40 secondes).
  Future<InvoiceScan> scanInvoice(List<int> bytes, {String filename = 'facture.jpg'}) async => InvoiceScan.fromJson(
    await api.upload<Map<String, dynamic>>(
      '/v1/purchases/scan',
      bytes,
      filename: filename,
      receiveTimeout: const Duration(seconds: 100),
    ),
  );

  Future<PurchaseDetail> createPurchase(Map<String, dynamic> body) async =>
      PurchaseDetail.fromJson(await api.post<Map<String, dynamic>>('/v1/purchases', data: body));

  Future<PurchaseDetail> updatePurchase(String id, Map<String, dynamic> body) async {
    final data = Map<String, dynamic>.of(body)..removeWhere((k, _) => k == 'id' || k == 'receive' || k == 'payment');
    return PurchaseDetail.fromJson(await api.patch<Map<String, dynamic>>('/v1/purchases/$id', data: data));
  }

  Future<PurchaseDetail> confirmPurchase(String id) async =>
      PurchaseDetail.fromJson(await api.post<Map<String, dynamic>>('/v1/purchases/$id/confirm'));

  Future<PurchaseDetail> cancelPurchase(String id) async =>
      PurchaseDetail.fromJson(await api.post<Map<String, dynamic>>('/v1/purchases/$id/cancel'));

  /// Réception (tout ce qui reste si [lines] est vide), avec paiement au livreur éventuel.
  Future<PurchaseDetail> receivePurchase(
    String id, {
    List<({String lineId, double quantity, int unitCost})> lines = const [],
    String? note,
    ({int amount, PayMethod method})? payment,
    String? key,
  }) async {
    final r = await api.post<Map<String, dynamic>>(
      '/v1/purchases/$id/receive',
      key: key,
      data: {
        if (lines.isNotEmpty)
          'lines': [
            for (final l in lines) {'lineId': l.lineId, 'quantity': l.quantity, 'unitCost': l.unitCost},
          ],
        'note': (note ?? '').trim().isEmpty ? null : note!.trim(),
        if (payment != null) 'payment': {'amount': payment.amount, 'method': payment.method.api},
      },
    );
    return PurchaseDetail.fromJson(r['order'] as Map<String, dynamic>);
  }

  Future<PurchaseDetail> payPurchase(
    String id, {
    required int amount,
    required PayMethod method,
    String? paymentId,
    String? key,
  }) async => PurchaseDetail.fromJson(
    await api.post<Map<String, dynamic>>(
      '/v1/purchases/$id/payments',
      data: {'id': ?paymentId, 'amount': amount, 'method': method.api},
      key: key,
    ),
  );

  Future<List<SupplierRow>> suppliers({String? search}) async => (await _cachedGet<List<dynamic>>(
    '/v1/suppliers',
    query: {'search': ?(search?.isEmpty ?? true ? null : search)},
  )).map((e) => SupplierRow.fromJson(e as Map<String, dynamic>)).toList();

  Future<SupplierOverview> supplierOverview(String id) async =>
      SupplierOverview.fromJson(await _cachedGet<Map<String, dynamic>>('/v1/suppliers/$id'));

  /// Paiement global : réparti sur les bons impayés, du plus ancien au plus récent. Renvoie la dette restante.
  Future<int> paySupplier(String id, {required int amount, required PayMethod method, String? key}) async {
    final r = await api.post<Map<String, dynamic>>(
      '/v1/suppliers/$id/payments',
      data: {'amount': amount, 'method': method.api},
      key: key,
    );
    return (r['due'] as num).toInt();
  }

  // ---------- Boutique en ligne ----------
  Future<ShopOverview> shop() async => ShopOverview.fromJson(await _cachedGet<Map<String, dynamic>>('/v1/shop'));

  /// Couverture de la vitrine : renvoie les réglages à jour.
  Future<ShopSettings> uploadShopCover(List<int> bytes, {String filename = 'cover.jpg'}) async =>
      ShopSettings.fromJson(await api.upload<Map<String, dynamic>>('/v1/shop/cover', bytes, filename: filename));

  Future<ShopSettings> deleteShopCover() async =>
      ShopSettings.fromJson(await api.delete<Map<String, dynamic>>('/v1/shop/cover'));

  /// Adresse de la boutique (…/s/awa-beaute) : renvoie l'adresse nettoyée.
  Future<String> setShopAddress(String slug) async =>
      (await api.put<Map<String, dynamic>>('/v1/shop/address', data: {'slug': slug}))['slug'] as String;

  Future<ShopSettings> saveShopSettings(ShopSettings s) async =>
      ShopSettings.fromJson(await api.put<Map<String, dynamic>>('/v1/shop/settings', data: s.toJson()));

  /// Publie ou retire des produits de la boutique (tous si [productIds] est null). Renvoie le nombre modifié.
  Future<int> publishProducts({List<String>? productIds, required bool published}) async {
    final r = await api.post<Map<String, dynamic>>(
      '/v1/shop/publish',
      data: {'productIds': ?productIds, 'published': published},
    );
    return (r['updated'] as num).toInt();
  }

  Future<List<ShopOrder>> shopOrders({ShopOrderFilter filter = ShopOrderFilter.open}) async =>
      ((await _cachedGet<Map<String, dynamic>>('/v1/shop/orders', query: {'filter': filter.api, 'limit': 100}))['data']
              as List)
          .map((e) => ShopOrder.fromJson(e as Map<String, dynamic>))
          .toList();

  Future<ShopOrder> shopOrder(String id) async =>
      ShopOrder.fromJson(await _cachedGet<Map<String, dynamic>>('/v1/shop/orders/$id'));

  /// Fait avancer une commande. « Livrée » enregistre la vente avec le paiement reçu.
  Future<ShopOrder> setShopOrderStatus(
    String id,
    ShopOrderStatus status, {
    String? reason,
    ({int amount, PayMethod method})? payment,
  }) async => ShopOrder.fromJson(
    await api.post<Map<String, dynamic>>(
      '/v1/shop/orders/$id/status',
      data: {
        'status': status.api,
        'reason': ?reason,
        if (payment != null) 'payment': {'amount': payment.amount, 'method': payment.method.api},
      },
    ),
  );

  // ---------- Caisse ----------
  /// Ma caisse ouverte (null si fermée).
  // ---------- Fidélité ----------

  Future<LoyaltyDashboard> loyaltyDashboard() async =>
      LoyaltyDashboard.fromJson(await _cachedGet<Map<String, dynamic>>('/v1/loyalty'));

  Future<LoyaltySettings> loyaltySettings() async =>
      LoyaltySettings.fromJson(await _cachedGet<Map<String, dynamic>>('/v1/loyalty/settings'));

  Future<LoyaltySettings> saveLoyaltySettings(LoyaltySettings s) async =>
      LoyaltySettings.fromJson(await api.put<Map<String, dynamic>>('/v1/loyalty/settings', data: s.toJson()));

  Future<LoyaltyCard> loyaltyCard(String customerId) async =>
      LoyaltyCard.fromJson(await _cachedGet<Map<String, dynamic>>('/v1/loyalty/customers/$customerId'));

  /// Cadeau (points positifs) ou correction : renvoie le nouveau solde.
  Future<int> adjustLoyalty(String customerId, int points, String reason) async {
    final r = await api.post<Map<String, dynamic>>(
      '/v1/loyalty/customers/$customerId/adjust',
      data: {'points': points, 'reason': reason},
    );
    return (r['balance'] as num).toInt();
  }

  // ---------- Relances ----------

  Future<ReminderQueue> reminders() async =>
      ReminderQueue.fromJson(await _cachedGet<Map<String, dynamic>>('/v1/reminders'));

  /// Note qu'un crédit (kind = credit, id du client) ou une facture vient d'être relancé.
  Future<void> recordReminder({required String kind, required String id, required String channel}) =>
      api.post<Map<String, dynamic>>('/v1/reminders', data: {'kind': kind, 'id': id, 'channel': channel});

  // ---------- Notifications ----------

  Future<NotificationsPage> notifications() async =>
      NotificationsPage.fromJson(await _cachedGet<Map<String, dynamic>>('/v1/notifications'));

  /// Pastille de la cloche (0 hors connexion).
  Future<int> unreadNotifications() async {
    final r = await api.get<Map<String, dynamic>>('/v1/notifications/unread-count');
    return (r['unread'] as num?)?.toInt() ?? 0;
  }

  Future<int> markNotificationRead(String id) async {
    final r = await api.post<Map<String, dynamic>>('/v1/notifications/$id/read');
    return (r['unread'] as num?)?.toInt() ?? 0;
  }

  Future<void> markAllNotificationsRead() async {
    await api.post<Map<String, dynamic>>('/v1/notifications/read-all');
  }

  Future<CashSession?> cashCurrent() async {
    final r = await _cachedGet<Map<String, dynamic>>('/v1/cash/current');
    final s = r['session'];
    return s == null ? null : CashSession.fromJson(s as Map<String, dynamic>);
  }

  Future<CashSession> openCash({required int openingFloat, String? note}) async => CashSession.fromJson(
    await api.post<Map<String, dynamic>>(
      '/v1/cash/open',
      data: {'openingFloat': openingFloat, 'note': (note ?? '').trim().isEmpty ? null : note!.trim()},
    ),
  );

  Future<CashSession> cashMovement({
    required bool isIn,
    required int amount,
    required String reason,
    String? key,
  }) async => CashSession.fromJson(
    await api.post<Map<String, dynamic>>(
      '/v1/cash/current/movements',
      data: {'direction': isIn ? 'in' : 'out', 'amount': amount, 'reason': reason.trim()},
      key: key,
    ),
  );

  /// Clôture ma caisse, ou celle d'un vendeur si [sessionId] est donné (gérant).
  Future<CashSession> closeCash({String? sessionId, required Map<PayMethod, int> counted, String? note}) async =>
      CashSession.fromJson(
        await api.post<Map<String, dynamic>>(
          sessionId == null ? '/v1/cash/current/close' : '/v1/cash/sessions/$sessionId/close',
          data: {
            'counted': {for (final e in counted.entries) e.key.api: e.value},
            'note': (note ?? '').trim().isEmpty ? null : note!.trim(),
          },
        ),
      );

  Future<List<CashSessionSummary>> cashSessions() async =>
      ((await _cachedGet<Map<String, dynamic>>('/v1/cash/sessions', query: {'limit': 60}))['data'] as List)
          .map((e) => CashSessionSummary.fromJson(e as Map<String, dynamic>))
          .toList();

  Future<CashSession> cashSession(String id) async =>
      CashSession.fromJson(await _cachedGet<Map<String, dynamic>>('/v1/cash/sessions/$id'));

  // ---------- Équipe ----------
  Future<List<Member>> members() async =>
      (await _cachedGet<List<dynamic>>('/v1/members')).map((e) => Member.fromJson(e as Map<String, dynamic>)).toList();

  Future<void> inviteMember({required String phone, String? fullName, required TeamRole role, String? locationId}) =>
      api.post<void>(
        '/v1/members',
        data: {'phone': phone, 'fullName': ?fullName, 'roleKey': role.api, 'locationId': ?locationId},
      );

  /// [locationId] : '' pour « tous les points de vente », null pour ne pas changer.
  Future<void> updateMember(String id, {TeamRole? role, String? status, String? locationId}) => api.patch<void>(
    '/v1/members/$id',
    data: {
      'roleKey': ?role?.api,
      'status': ?status,
      if (locationId != null) 'locationId': locationId.isEmpty ? null : locationId,
    },
  );

  // ---------- Points de vente ----------
  Future<LocationsState> locations() async =>
      LocationsState.fromJson(await _cachedGet<Map<String, dynamic>>('/v1/locations'));

  Future<ShopLocation> saveLocation({String? id, required String name, String? address, String? phone}) async {
    final data = {'name': name, 'address': address, 'phone': phone};
    return ShopLocation.fromJson(
      id == null
          ? await api.post<Map<String, dynamic>>('/v1/locations', data: data)
          : await api.patch<Map<String, dynamic>>('/v1/locations/$id', data: data),
    );
  }

  Future<void> makeMainLocation(String id) => api.patch<void>('/v1/locations/$id', data: {'makeDefault': true});

  Future<void> archiveLocation(String id) => api.post<void>('/v1/locations/$id/archive');

  Future<StockTransfer> transferStock({
    required String id,
    required String fromId,
    required String toId,
    required List<({String productId, double quantity})> lines,
    String? note,
  }) async => StockTransfer.fromJson(
    await api.post<Map<String, dynamic>>(
      '/v1/inventory/transfers',
      data: {
        'id': id,
        'fromId': fromId,
        'toId': toId,
        'lines': [
          for (final l in lines) {'productId': l.productId, 'quantity': l.quantity},
        ],
        'note': ?note,
      },
    ),
  );

  Future<List<StockTransfer>> transfers() async => [
    for (final t in await _cachedGet<List<dynamic>>('/v1/inventory/transfers'))
      StockTransfer.fromJson(t as Map<String, dynamic>),
  ];

  Future<void> removeMember(String id) => api.delete<void>('/v1/members/$id');

  // ---------- Rapports ----------
  Future<ReportOverview> report(DateTime from, DateTime to) async => ReportOverview.fromJson(
    await _cachedGet<Map<String, dynamic>>('/v1/reports/overview', query: {'from': _day(from), 'to': _day(to)}),
  );

  // ---------- Livraison ----------
  Future<List<Courier>> couriers() async => [
    for (final c in await _cachedGet<List<dynamic>>('/v1/couriers')) Courier.fromJson(c as Map<String, dynamic>),
  ];

  Future<Courier> addCourier({required String name, String? phone, String vehicle = 'moto'}) async => Courier.fromJson(
    await api.post<Map<String, dynamic>>(
      '/v1/couriers',
      data: {'name': name, 'phone': (phone ?? '').trim().isEmpty ? null : phone, 'vehicle': vehicle},
    ),
  );

  Future<Courier> updateCourier(String id, Map<String, Object?> changes) async =>
      Courier.fromJson(await api.patch<Map<String, dynamic>>('/v1/couriers/$id', data: changes));

  Future<DeliveryBoard> deliveryBoard({bool done = false}) async => DeliveryBoard.fromJson(
    await _cachedGet<Map<String, dynamic>>('/v1/deliveries', query: {'view': done ? 'done' : 'active'}),
  );

  Future<Delivery> createDelivery(Map<String, Object?> data) async =>
      Delivery.fromJson(await api.post<Map<String, dynamic>>('/v1/deliveries', data: data));

  Future<Delivery> updateDelivery(String id, Map<String, Object?> changes) async =>
      Delivery.fromJson(await api.patch<Map<String, dynamic>>('/v1/deliveries/$id', data: changes));

  /// Le livreur a remis l'argent encaissé.
  Future<int> settleCourier(String courierId) async =>
      _int((await api.post<Map<String, dynamic>>('/v1/couriers/$courierId/settle'))['amount']);

  // ---------- Réservation ----------
  Future<AppointmentList> appointments(DateTime day) async => AppointmentList.fromJson(
    await _cachedGet<Map<String, dynamic>>('/v1/appointments', query: {'from': _day(day), 'to': _day(day)}),
  );

  Future<BookingSettings> bookingSettings() async =>
      BookingSettings.fromJson(await _cachedGet<Map<String, dynamic>>('/v1/appointments/settings'));

  Future<BookingSettings> saveBookingSettings(BookingSettings s) async =>
      BookingSettings.fromJson(await api.put<Map<String, dynamic>>('/v1/appointments/settings', data: s.toJson()));

  Future<Appointment> createAppointment(AppointmentDraft d) async =>
      Appointment.fromJson(await api.post<Map<String, dynamic>>('/v1/appointments', data: d.toJson()));

  Future<Appointment> updateAppointment(String id, Map<String, Object?> changes) async =>
      Appointment.fromJson(await api.patch<Map<String, dynamic>>('/v1/appointments/$id', data: changes));

  // ---------- Assistant IA ----------
  Future<AssistantStatus> assistantStatus() async =>
      AssistantStatus.fromJson(await api.get<Map<String, dynamic>>('/v1/assistant'));

  /// Les 20 derniers messages suffisent au contexte (le serveur n'en accepte pas plus).
  Future<AssistantReply> askAssistant(List<ChatMessage> history) async {
    final turns = history.where((m) => !m.failed).toList();
    final last = turns.length > 20 ? turns.sublist(turns.length - 20) : turns;
    // Le premier message envoyé doit venir de l'utilisateur
    final start = last.indexWhere((m) => m.fromUser);
    return AssistantReply.fromJson(
      await api.post<Map<String, dynamic>>(
        '/v1/assistant/chat',
        data: {
          'messages': [for (final m in last.sublist(start < 0 ? 0 : start)) m.toJson()],
        },
      ),
    );
  }

  // ---------- Documents ----------
  Future<DocumentList> storedDocuments({DocCategory? category, String? search}) async => DocumentList.fromJson(
    await _cachedGet<Map<String, dynamic>>(
      '/v1/documents',
      query: {'category': category?.key, if (search != null && search.isNotEmpty) 'search': search},
    ),
  );

  Future<BusinessDocument> storedDocument(String id) async =>
      BusinessDocument.fromJson(await _cachedGet<Map<String, dynamic>>('/v1/documents/$id'));

  Future<BusinessDocument> uploadStoredDocument({
    required List<int> bytes,
    required String filename,
    required String title,
    required DocCategory category,
    String? note,
    DateTime? expiresOn,
  }) async => BusinessDocument.fromJson(
    await api.upload<Map<String, dynamic>>(
      '/v1/documents',
      bytes,
      filename: filename,
      fields: {
        'title': title,
        'category': category.key,
        'note': note ?? '',
        'expiresOn': expiresOn == null ? '' : _day(expiresOn),
      },
    ),
  );

  Future<BusinessDocument> updateStoredDocument(
    String id, {
    required String title,
    required DocCategory category,
    String? note,
    DateTime? expiresOn,
  }) async => BusinessDocument.fromJson(
    await api.patch<Map<String, dynamic>>(
      '/v1/documents/$id',
      data: {
        'title': title,
        'category': category.key,
        'note': (note ?? '').trim().isEmpty ? null : note!.trim(),
        'expiresOn': expiresOn == null ? null : _day(expiresOn),
      },
    ),
  );

  Future<void> deleteStoredDocument(String id) => api.delete<void>('/v1/documents/$id');

  /// Le fichier (réservé aux membres autorisés : jamais par l'adresse publique).
  Future<List<int>> storedDocumentBytes(String id) async {
    final r = await api.dio.get<List<int>>(
      '/v1/documents/$id/file',
      options: Options(responseType: ResponseType.bytes),
    );
    return r.data ?? const [];
  }

  // ---------- Analyses ----------
  Future<Insights> insights(int days) async =>
      Insights.fromJson(await _cachedGet<Map<String, dynamic>>('/v1/reports/insights', query: {'days': '$days'}));

  /// Rapport de la semaine qui contient [week] (par défaut : la semaine complète précédente).
  Future<WeeklyReport> weeklyReport([DateTime? week]) async => WeeklyReport.fromJson(
    await _cachedGet<Map<String, dynamic>>('/v1/reports/weekly', query: {if (week != null) 'week': _day(week)}),
  );

  // ---------- Factures et devis ----------
  static String _day(DateTime d) =>
      '${d.year.toString().padLeft(4, '0')}-${d.month.toString().padLeft(2, '0')}-${d.day.toString().padLeft(2, '0')}';

  /// Corps d'un devis / d'une facture.
  static Map<String, dynamic> documentBody({
    required String customerId,
    required List<DocLineDraft> lines,
    int discount = 0,
    DateTime? issueDate,
    DateTime? dueDate,
    bool clearDueDate = false,
    String? note,
  }) => {
    'customerId': customerId,
    'lines': [for (final l in lines) l.toJson()],
    'discount': discount,
    if (issueDate != null) 'issueDate': _day(issueDate),
    if (dueDate != null) 'dueDate': _day(dueDate) else if (clearDueDate) 'dueDate': null,
    'note': (note ?? '').trim().isEmpty ? null : note!.trim(),
  };

  Future<InvoicingSummary> invoicingSummary() async =>
      InvoicingSummary.fromJson(await _cachedGet<Map<String, dynamic>>('/v1/invoicing/summary'));

  Future<List<DocSummary>> documents({
    required DocKind kind,
    String? status,
    bool overdue = false,
    String? search,
  }) async {
    final r = await _cachedGet<Map<String, dynamic>>(
      '/v1/invoicing/documents',
      query: {
        'kind': kind.api,
        'status': status,
        'overdue': overdue ? 'true' : null,
        'search': (search ?? '').isEmpty ? null : search,
        'limit': 100,
      },
    );
    return (r['data'] as List).map((e) => DocSummary.fromJson(e as Map<String, dynamic>)).toList();
  }

  Future<DocDetail> document(String id) async =>
      DocDetail.fromJson(await _cachedGet<Map<String, dynamic>>('/v1/invoicing/documents/$id'));

  Future<DocDetail> createDocument({
    required String id,
    required DocKind kind,
    required Map<String, dynamic> body,
  }) async => DocDetail.fromJson(
    await api.post<Map<String, dynamic>>('/v1/invoicing/documents', data: {...body, 'id': id, 'kind': kind.api}),
  );

  Future<DocDetail> updateQuote(String id, Map<String, dynamic> body) async =>
      DocDetail.fromJson(await api.patch<Map<String, dynamic>>('/v1/invoicing/documents/$id', data: body));

  /// accept, decline, reopen
  Future<DocDetail> quoteAction(String id, String action) async =>
      DocDetail.fromJson(await api.post<Map<String, dynamic>>('/v1/invoicing/documents/$id/$action'));

  Future<DocDetail> convertQuote(String id, {DateTime? dueDate}) async => DocDetail.fromJson(
    await api.post<Map<String, dynamic>>(
      '/v1/invoicing/documents/$id/convert',
      data: {if (dueDate != null) 'dueDate': _day(dueDate)},
    ),
  );

  Future<DocDetail> payInvoice(
    String id, {
    required String paymentId,
    required int amount,
    required PayMethod method,
    String? reference,
  }) async => DocDetail.fromJson(
    await api.post<Map<String, dynamic>>(
      '/v1/invoicing/documents/$id/payments',
      data: {
        'id': paymentId,
        'amount': amount,
        'method': method.api,
        if ((reference ?? '').trim().isNotEmpty) 'reference': reference!.trim(),
      },
    ),
  );

  Future<DocDetail> cancelInvoice(String id, String reason) async => DocDetail.fromJson(
    await api.post<Map<String, dynamic>>('/v1/invoicing/documents/$id/cancel', data: {'reason': reason}),
  );
}

/// Ligne en cours de saisie dans l'éditeur.
class DocLineDraft {
  const DocLineDraft({
    this.productId,
    required this.name,
    this.description,
    required this.quantity,
    required this.unitPrice,
    this.discount = Discount.none,
  });
  final String? productId;
  final String name;
  final String? description;
  final double quantity;
  final int unitPrice;

  /// Remise sur la ligne : % ou montant.
  final Discount discount;

  int get gross => (quantity * unitPrice).round();
  int get discountAmount => discount.of(gross);
  int get total => gross - discountAmount;

  DocLineDraft copyWith({double? quantity, int? unitPrice, String? name, String? description, Discount? discount}) =>
      DocLineDraft(
        productId: productId,
        name: name ?? this.name,
        description: description ?? this.description,
        quantity: quantity ?? this.quantity,
        unitPrice: unitPrice ?? this.unitPrice,
        discount: discount ?? this.discount,
      );

  factory DocLineDraft.fromLine(DocLine l) => DocLineDraft(
    productId: l.productId,
    name: l.name,
    description: l.description,
    quantity: l.quantity,
    unitPrice: l.unitPrice,
    discount: l.discount > 0 ? Discount.amount(l.discount) : Discount.none,
  );

  Map<String, dynamic> toJson() => {
    if (productId != null) 'productId': productId,
    'name': name,
    if ((description ?? '').trim().isNotEmpty) 'description': description!.trim(),
    'quantity': quantity,
    'unitPrice': unitPrice,
    if (discountAmount > 0) 'discount': discountAmount,
  };
}

int _int(Object? v) => v is num ? v.toInt() : int.tryParse('$v') ?? 0;
