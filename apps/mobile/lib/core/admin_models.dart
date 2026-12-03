// Back office de l'équipe XIM : données renvoyées par /v1/admin/*.
import 'package:material_ui/material_ui.dart';

import 'countries.dart';

DateTime? _date(Object? v) => v == null ? null : DateTime.parse(v as String).toLocal();
int _int(Object? v) => (v as num?)?.round() ?? 0;

/// État de l'abonnement d'une boutique.
enum AdminPlan {
  trial('Essai'),
  active('Pro'),
  expired('Expiré'),
  free('Gratuit');

  const AdminPlan(this.label);
  final String label;
  static AdminPlan of(Object? v) => values.where((p) => p.name == v).firstOrNull ?? free;
}

enum AdminStatus {
  active('Active'),
  suspended('Suspendue'),
  deleted('Supprimée');

  const AdminStatus(this.label);
  final String label;
  static AdminStatus of(Object? v) => values.where((p) => p.name == v).firstOrNull ?? active;
}

class DayValue {
  const DayValue(this.date, this.value);
  final DateTime date;
  final int value;
  factory DayValue.fromJson(Map<String, dynamic> j) => DayValue(DateTime.parse(j['date'] as String), _int(j['value']));
}

class AdminOverview {
  const AdminOverview({
    required this.days,
    required this.businesses,
    required this.newBusinesses,
    required this.newPrevious,
    required this.active7,
    required this.everSold,
    required this.suspended,
    required this.deleted,
    required this.users,
    required this.plans,
    required this.trialsEnding,
    required this.revenue,
    required this.revenuePrevious,
    required this.revenueAllTime,
    required this.mrr,
    required this.revenueOnline,
    required this.revenueManual,
    required this.paymentsCount,
    required this.pendingPayments,
    required this.gmv30,
    required this.sales30,
    required this.signupsByDay,
    required this.revenueByDay,
    required this.countries,
    required this.top,
    required this.latest,
    this.weeks = const [],
    this.newFeedback = 0,
    this.funnel = AdminFunnel.empty,
    this.toReach = const [],
    this.toReachTotal = 0,
  });

  /// De l'inscription au paiement : où les commerçants décrochent.
  final AdminFunnel funnel;

  /// Boutiques à relancer (jamais vendu, ou plus de vente depuis 7 jours), les plus récentes d'abord.
  final List<AdminNudge> toReach;
  final int toReachTotal;

  /// Suggestions pas encore lues
  final int newFeedback;

  final int days;

  /// Semaine par semaine (lundi), de la plus ancienne à la plus récente.
  final List<AdminWeek> weeks;
  final int businesses, newBusinesses, newPrevious, active7, everSold, suspended, deleted, users;
  final Map<AdminPlan, int> plans;
  final List<({String id, String name, String ownerPhone, int daysLeft})> trialsEnding;
  final int revenue, revenuePrevious, revenueAllTime, mrr, revenueOnline, revenueManual, paymentsCount;
  final int pendingPayments, gmv30, sales30;
  final List<DayValue> signupsByDay, revenueByDay;
  final List<({Country country, int count})> countries;
  final List<({String id, String name, Country country, int revenue30, int sales30})> top;
  final List<({String id, String name, Country country, String? ownerName, DateTime createdAt, AdminPlan plan})> latest;

  /// Évolution en % par rapport à la période précédente (null si rien avant).
  static int? change(int now, int before) => before == 0 ? null : (((now - before) / before) * 100).round();

  factory AdminOverview.fromJson(Map<String, dynamic> j) {
    final b = j['businesses'] as Map<String, dynamic>;
    final r = j['revenue'] as Map<String, dynamic>;
    final p = j['plans'] as Map<String, dynamic>;
    return AdminOverview(
      days: _int(j['days']),
      businesses: _int(b['total']),
      newBusinesses: _int(b['new']),
      newPrevious: _int(b['newPrevious']),
      active7: _int(b['active7']),
      everSold: _int(b['everSold']),
      suspended: _int(b['suspended']),
      deleted: _int(b['deleted']),
      users: _int(j['users']),
      plans: {for (final k in AdminPlan.values) k: _int(p[k.name])},
      trialsEnding: [
        for (final t in (j['trialsEnding'] as List? ?? []).cast<Map<String, dynamic>>())
          (
            id: t['id'] as String,
            name: t['name'] as String,
            ownerPhone: t['ownerPhone'] as String,
            daysLeft: _int(t['daysLeft']),
          ),
      ],
      revenue: _int(r['period']),
      revenuePrevious: _int(r['previous']),
      revenueAllTime: _int(r['allTime']),
      mrr: _int(r['mrr']),
      revenueOnline: _int(r['online']),
      revenueManual: _int(r['manual']),
      paymentsCount: _int(r['payments']),
      pendingPayments: _int(j['pendingPayments']),
      newFeedback: _int(j['newFeedback']),
      weeks: [for (final w in (j['weeks'] as List? ?? []).cast<Map<String, dynamic>>()) AdminWeek.fromJson(w)],
      funnel: j['funnel'] == null ? AdminFunnel.empty : AdminFunnel.fromJson(j['funnel'] as Map<String, dynamic>),
      toReach: [
        for (final t in ((j['toReach'] as Map?)?['items'] as List? ?? []).cast<Map<String, dynamic>>())
          AdminNudge.fromJson(t),
      ],
      toReachTotal: _int((j['toReach'] as Map?)?['total']),
      gmv30: _int(j['merchantsGmv30']),
      sales30: _int(j['merchantsSales30']),
      signupsByDay: [for (final d in (j['signupsByDay'] as List)) DayValue.fromJson(d as Map<String, dynamic>)],
      revenueByDay: [for (final d in (j['revenueByDay'] as List)) DayValue.fromJson(d as Map<String, dynamic>)],
      countries: [
        for (final c in (j['countries'] as List).cast<Map<String, dynamic>>())
          (country: Country.fromCode(c['code'] as String?), count: _int(c['count'])),
      ],
      top: [
        for (final t in (j['topBusinesses'] as List? ?? []).cast<Map<String, dynamic>>())
          (
            id: t['id'] as String,
            name: t['name'] as String,
            country: Country.fromCode(t['country'] as String?),
            revenue30: _int(t['revenue30']),
            sales30: _int(t['sales30']),
          ),
      ],
      latest: [
        for (final t in (j['latest'] as List? ?? []).cast<Map<String, dynamic>>())
          (
            id: t['id'] as String,
            name: t['name'] as String,
            country: Country.fromCode(t['country'] as String?),
            ownerName: t['ownerName'] as String?,
            createdAt: _date(t['createdAt'])!,
            plan: AdminPlan.of(t['plan']),
          ),
      ],
    );
  }
}

class AdminFunnel {
  const AdminFunnel({
    required this.signedUp,
    required this.addedProducts,
    required this.firstSale,
    required this.sellingNow,
    required this.paid,
  });
  static const empty = AdminFunnel(signedUp: 0, addedProducts: 0, firstSale: 0, sellingNow: 0, paid: 0);
  final int signedUp, addedProducts, firstSale, sellingNow, paid;

  factory AdminFunnel.fromJson(Map<String, dynamic> j) => AdminFunnel(
    signedUp: _int(j['signedUp']),
    addedProducts: _int(j['addedProducts']),
    firstSale: _int(j['firstSale']),
    sellingNow: _int(j['sellingNow']),
    paid: _int(j['paid']),
  );
}

enum NudgeReason {
  noProduct('Aucun produit ajouté'),
  noSale('Produits ajoutés, aucune vente'),
  idle('Plus de vente');

  const NudgeReason(this.label);
  final String label;

  static NudgeReason of(Object? v) => switch (v) {
    'no_product' => noProduct,
    'no_sale' => noSale,
    _ => idle,
  };
}

/// Boutique à relancer.
class AdminNudge {
  const AdminNudge({
    required this.id,
    required this.name,
    required this.ownerName,
    required this.ownerPhone,
    required this.plan,
    required this.reason,
    required this.days,
  });
  final String id, name, ownerPhone;
  final String? ownerName;
  final AdminPlan plan;
  final NudgeReason reason;

  /// Jours depuis l'inscription (jamais vendu) ou depuis la dernière vente.
  final int days;

  String get detail => switch (reason) {
    NudgeReason.idle => 'Plus de vente depuis $days j',
    _ => '${reason.label} · inscrite il y a $days j',
  };

  factory AdminNudge.fromJson(Map<String, dynamic> j) => AdminNudge(
    id: j['id'] as String,
    name: j['name'] as String,
    ownerName: j['ownerName'] as String?,
    ownerPhone: j['ownerPhone'] as String,
    plan: AdminPlan.of(j['plan']),
    reason: NudgeReason.of(j['reason']),
    days: _int(j['days']),
  );
}

class AdminBusiness {
  const AdminBusiness({
    required this.id,
    required this.name,
    required this.slug,
    required this.country,
    required this.createdAt,
    required this.status,
    required this.ownerName,
    required this.ownerPhone,
    required this.plan,
    required this.planEndsAt,
    required this.daysLeft,
    required this.everPaid,
    required this.members,
    required this.sales30,
    required this.revenue30,
    required this.sales7,
    required this.lastSaleAt,
    required this.products,
    required this.customers,
    this.logoFileId,
    this.agent,
    this.promoCode,
    this.supportUntil,
  });

  final String id, name, slug;
  final Country country;
  final DateTime createdAt;
  final AdminStatus status;
  final String? ownerName;
  final String ownerPhone;
  final AdminPlan plan;
  final DateTime? planEndsAt;
  final int daysLeft;
  final bool everPaid;
  final int members, sales30, revenue30, sales7, products, customers;
  final DateTime? lastSaleAt;
  final String? logoFileId;

  /// Commercial de terrain qui a apporté la boutique, code promo en attente.
  final String? agent, promoCode;

  /// Le commerçant autorise la vue support jusqu'à cette heure.
  final DateTime? supportUntil;

  factory AdminBusiness.fromJson(Map<String, dynamic> j) {
    final o = j['owner'] as Map<String, dynamic>;
    final p = j['plan'] as Map<String, dynamic>;
    final s = j['stats'] as Map<String, dynamic>;
    return AdminBusiness(
      id: j['id'] as String,
      name: j['name'] as String,
      slug: j['slug'] as String? ?? '',
      country: Country.fromCode(j['country'] as String?),
      createdAt: _date(j['createdAt'])!,
      status: AdminStatus.of(j['status']),
      ownerName: o['name'] as String?,
      ownerPhone: o['phone'] as String,
      plan: AdminPlan.of(p['state']),
      planEndsAt: _date(p['endsAt']),
      daysLeft: _int(p['daysLeft']),
      everPaid: j['everPaid'] == true,
      members: j['members'] is List ? (j['members'] as List).length : _int(j['members']),
      sales30: _int(s['sales30']),
      revenue30: _int(s['revenue30']),
      sales7: _int(s['sales7']),
      lastSaleAt: _date(s['lastSaleAt']),
      products: _int(s['products']),
      customers: _int(s['customers']),
      logoFileId: j['logoFileId'] as String?,
      agent: j['agent'] as String?,
      promoCode: j['promoCode'] as String?,
      supportUntil: _date(j['supportUntil']),
    );
  }
}

class AdminPage<T> {
  const AdminPage({required this.items, required this.total, required this.page, required this.pageSize});
  final List<T> items;
  final int total, page, pageSize;
  bool get hasMore => page * pageSize < total;
}

class AdminMember {
  const AdminMember({required this.name, required this.phone, required this.role, required this.roleKey});
  final String? name;
  final String phone, role, roleKey;
}

class AdminAction {
  const AdminAction({required this.action, required this.details, required this.at, required this.by});
  final String action;
  final Map<String, dynamic> details;
  final DateTime at;
  final String by;

  String get label => switch (action) {
    'gift' =>
      '${details['days']} jour(s) de Pro offert(s)${details['reason'] != null ? ' · ${details['reason']}' : ''}',
    'suspend' => 'Suspendue · ${details['reason'] ?? ''}',
    'unsuspend' => 'Réactivée',
    'restore' => 'Restaurée après suppression',
    'support_view' => 'Vue support ouverte (lecture seule, 30 min)',
    _ => action,
  };
}

class AdminBusinessDetail {
  const AdminBusinessDetail({
    required this.business,
    required this.currency,
    required this.suspendedReason,
    required this.suspendedAt,
    required this.deletedAt,
    required this.purgeAt,
    required this.referralCode,
    required this.referredBy,
    required this.referrals,
    required this.members,
    required this.locations,
    required this.payments,
    required this.actions,
  });

  final AdminBusiness business;
  final String currency;
  final String? suspendedReason;
  final DateTime? suspendedAt, deletedAt, purgeAt;
  final String? referralCode;
  final ({String id, String name})? referredBy;
  final List<({String id, String name, DateTime createdAt})> referrals;
  final List<AdminMember> members;
  final List<({String name, bool main})> locations;
  final List<AdminPayment> payments;
  final List<AdminAction> actions;

  factory AdminBusinessDetail.fromJson(Map<String, dynamic> j) {
    final ref = j['referredBy'] as Map<String, dynamic>?;
    return AdminBusinessDetail(
      business: AdminBusiness.fromJson(j),
      currency: j['currency'] as String? ?? 'XOF',
      suspendedReason: j['suspendedReason'] as String?,
      suspendedAt: _date(j['suspendedAt']),
      deletedAt: _date(j['deletedAt']),
      purgeAt: _date(j['purgeAt']),
      referralCode: j['referralCode'] as String?,
      referredBy: ref == null ? null : (id: ref['id'] as String, name: ref['name'] as String),
      referrals: [
        for (final r in (j['referrals'] as List? ?? []).cast<Map<String, dynamic>>())
          (id: r['id'] as String, name: r['name'] as String, createdAt: _date(r['createdAt'])!),
      ],
      members: [
        for (final m in (j['members'] as List? ?? []).cast<Map<String, dynamic>>())
          AdminMember(
            name: m['name'] as String?,
            phone: m['phone'] as String,
            role: m['role'] as String? ?? '',
            roleKey: m['roleKey'] as String? ?? '',
          ),
      ],
      locations: [
        for (final l in (j['locations'] as List? ?? []).cast<Map<String, dynamic>>())
          (name: l['name'] as String, main: l['main'] == true),
      ],
      payments: [for (final p in (j['payments'] as List? ?? [])) AdminPayment.fromJson(p as Map<String, dynamic>)],
      actions: [
        for (final a in (j['actions'] as List? ?? []).cast<Map<String, dynamic>>())
          AdminAction(
            action: a['action'] as String,
            details: (a['details'] as Map?)?.cast<String, dynamic>() ?? const {},
            at: _date(a['at'])!,
            by: a['by'] as String? ?? '',
          ),
      ],
    );
  }
}

enum AdminPayStatus {
  paid('Payé'),
  toCheck('À vérifier'),
  pending('En cours'),
  rejected('Refusé'),
  failed('Échoué');

  const AdminPayStatus(this.label);
  final String label;
  static AdminPayStatus of(Object? v) => switch (v) {
    'paid' => paid,
    'to_check' => toCheck,
    'rejected' => rejected,
    'failed' => failed,
    _ => pending,
  };
  String get api => this == toCheck ? 'to_check' : name;
}

class AdminPayment {
  const AdminPayment({
    required this.id,
    required this.online,
    required this.businessId,
    required this.businessName,
    required this.yearly,
    this.cycle = 'monthly',
    required this.amount,
    required this.method,
    required this.reference,
    required this.status,
    required this.createdAt,
    required this.settledAt,
    required this.note,
  });

  final String id, businessId, businessName, method;
  final bool online, yearly;
  final String cycle;
  final int amount;
  final String? reference, note;
  final AdminPayStatus status;
  final DateTime createdAt;
  final DateTime? settledAt;

  factory AdminPayment.fromJson(Map<String, dynamic> j) => AdminPayment(
    id: j['id'] as String,
    online: j['source'] == 'online',
    businessId: j['businessId'] as String,
    businessName: j['businessName'] as String? ?? '—',
    yearly: j['cycle'] == 'yearly',
    cycle: j['cycle'] as String? ?? 'monthly',
    amount: _int(j['amount']),
    method: j['method'] as String? ?? '',
    reference: j['reference'] as String?,
    status: AdminPayStatus.of(j['status']),
    createdAt: _date(j['createdAt'])!,
    settledAt: _date(j['settledAt']),
    note: j['note'] as String?,
  );
}

/// Filtres de la liste des commerçants.
class AdminBusinessQuery {
  const AdminBusinessQuery({
    this.search = '',
    this.plan,
    this.status,
    this.country,
    this.sort = 'recent',
    this.page = 1,
  });
  final String search;
  final AdminPlan? plan;
  final AdminStatus? status;
  final Country? country;
  final String sort;
  final int page;

  AdminBusinessQuery copyWith({
    String? search,
    AdminPlan? Function()? plan,
    AdminStatus? Function()? status,
    Country? Function()? country,
    String? sort,
    int? page,
  }) => AdminBusinessQuery(
    search: search ?? this.search,
    plan: plan != null ? plan() : this.plan,
    status: status != null ? status() : this.status,
    country: country != null ? country() : this.country,
    sort: sort ?? this.sort,
    page: page ?? 1,
  );

  Map<String, dynamic> toQuery() => {
    if (search.trim().isNotEmpty) 'q': search.trim(),
    'plan': ?plan?.name,
    'status': ?status?.name,
    'country': ?country?.code,
    'sort': sort,
    'page': page,
  };

  @override
  bool operator ==(Object other) =>
      other is AdminBusinessQuery &&
      other.search == search &&
      other.plan == plan &&
      other.status == status &&
      other.country == country &&
      other.sort == sort &&
      other.page == page;

  @override
  int get hashCode => Object.hash(search, plan, status, country, sort, page);
}

/// Une semaine de croissance : les inscrits de la semaine (et combien ont vendu, payé),
/// et les départs de la semaine (abonnés qui n'ont pas renouvelé, essais finis sans paiement).
class AdminWeek {
  const AdminWeek({
    required this.week,
    required this.signups,
    required this.sold,
    required this.paid,
    required this.stopped,
    required this.trialsLost,
  });

  factory AdminWeek.fromJson(Map<String, dynamic> j) => AdminWeek(
    week: DateTime.parse(j['week'] as String),
    signups: _int(j['signups']),
    sold: _int(j['sold']),
    paid: _int(j['paid']),
    stopped: _int(j['stopped']),
    trialsLost: _int(j['trialsLost']),
  );

  final DateTime week;
  final int signups, sold, paid, stopped, trialsLost;
}

/// Type de suggestion envoyée depuis le profil.
enum FeedbackKind {
  idea('idea', 'Une idée', Icons.lightbulb_rounded),
  problem('problem', 'Un problème', Icons.report_problem_rounded),
  other('other', 'Autre chose', Icons.chat_bubble_rounded);

  const FeedbackKind(this.api, this.label, this.icon);
  final String api;
  final String label;
  final IconData icon;

  static FeedbackKind of(String? v) => values.firstWhere((k) => k.api == v, orElse: () => other);
}

/// Suivi d'une suggestion par l'équipe.
enum FeedbackStatus {
  fresh('new', 'Nouvelles'),
  read('read', 'Lues'),
  done('done', 'Traitées');

  const FeedbackStatus(this.api, this.label);
  final String api;
  final String label;

  static FeedbackStatus of(String? v) => values.firstWhere((k) => k.api == v, orElse: () => fresh);
}

/// Mes suggestions (profil), avec la réponse de l'équipe XIM.
class MyFeedback {
  const MyFeedback({
    required this.id,
    required this.kind,
    required this.message,
    required this.status,
    required this.createdAt,
    this.reply,
    this.repliedAt,
  });
  final String id, message;
  final FeedbackKind kind;
  final FeedbackStatus status;
  final DateTime createdAt;
  final String? reply;
  final DateTime? repliedAt;

  factory MyFeedback.fromJson(Map<String, dynamic> j) => MyFeedback(
    id: j['id'] as String,
    kind: FeedbackKind.of(j['kind'] as String?),
    message: j['message'] as String,
    status: FeedbackStatus.of(j['status'] as String?),
    createdAt: DateTime.parse(j['createdAt'] as String).toLocal(),
    reply: j['reply'] as String?,
    repliedAt: j['repliedAt'] == null ? null : DateTime.parse(j['repliedAt'] as String).toLocal(),
  );
}

/// Une suggestion reçue (back office).
class AdminFeedback {
  const AdminFeedback({
    required this.id,
    required this.kind,
    required this.message,
    required this.status,
    required this.createdAt,
    required this.userPhone,
    this.userName,
    this.businessId,
    this.businessName,
    this.category,
    this.appVersion,
    this.reply,
  });

  /// Réponse de l'équipe, visible par le commerçant dans « Mes messages ».
  final String? reply;

  factory AdminFeedback.fromJson(Map<String, dynamic> j) => AdminFeedback(
    id: j['id'] as String,
    kind: FeedbackKind.of(j['kind'] as String?),
    message: j['message'] as String,
    status: FeedbackStatus.of(j['status'] as String?),
    createdAt: DateTime.parse(j['createdAt'] as String).toLocal(),
    userPhone: j['userPhone'] as String? ?? '',
    userName: j['userName'] as String?,
    businessId: j['businessId'] as String?,
    businessName: j['businessName'] as String?,
    category: j['category'] as String?,
    appVersion: j['appVersion'] as String?,
    reply: j['reply'] as String?,
  );

  final String id;
  final FeedbackKind kind;
  final String message;
  final FeedbackStatus status;
  final DateTime createdAt;
  final String userPhone;
  final String? userName, businessId, businessName, category, appVersion;
}

// ─────────────────────────────── supervision : activité, comptes, système

enum ActivityKind {
  shop('Boutiques', Icons.storefront_rounded),
  user('Comptes', Icons.person_add_alt_1_rounded),
  payment('Paiements', Icons.payments_rounded),
  team('Équipe', Icons.admin_panel_settings_rounded),
  feedback('Retours', Icons.lightbulb_rounded),
  closed('Fermetures', Icons.store_mall_directory_outlined);

  const ActivityKind(this.label, this.icon);
  final String label;
  final IconData icon;

  static ActivityKind of(Object? v) => ActivityKind.values.firstWhere((k) => k.name == v, orElse: () => shop);
}

class AdminEvent {
  const AdminEvent({
    required this.kind,
    required this.at,
    required this.title,
    this.detail,
    this.who,
    this.businessId,
    this.business,
  });
  final ActivityKind kind;
  final DateTime at;
  final String title;
  final String? detail, who, businessId, business;

  factory AdminEvent.fromJson(Map<String, dynamic> j) => AdminEvent(
    kind: ActivityKind.of(j['kind']),
    at: DateTime.parse(j['at'] as String),
    title: j['title'] as String,
    detail: j['detail'] as String?,
    who: j['who'] as String?,
    businessId: j['businessId'] as String?,
    business: j['business'] as String?,
  );
}

class AdminUser {
  const AdminUser({
    required this.id,
    required this.phone,
    required this.name,
    required this.suspended,
    required this.createdAt,
    required this.lastSeenAt,
    required this.businesses,
  });
  final String id, phone;
  final String? name;
  final bool suspended;
  final DateTime createdAt;
  final DateTime? lastSeenAt;
  final List<({String id, String name, String role})> businesses;

  factory AdminUser.fromJson(Map<String, dynamic> j) => AdminUser(
    id: j['id'] as String,
    phone: j['phone'] as String,
    name: j['name'] as String?,
    suspended: j['status'] == 'suspended',
    createdAt: DateTime.parse(j['createdAt'] as String),
    lastSeenAt: j['lastSeenAt'] == null ? null : DateTime.parse(j['lastSeenAt'] as String),
    businesses: [
      for (final b in (j['businesses'] as List? ?? []).cast<Map<String, dynamic>>())
        (id: b['id'] as String, name: b['name'] as String, role: b['role'] as String),
    ],
  );
}

class AdminSystem {
  const AdminSystem(this.j);
  final Map<String, dynamic> j;
  Map<String, dynamic> _m(String k) => (j[k] as Map?)?.cast<String, dynamic>() ?? const {};
  int _n(String m, String k) => (_m(m)[k] as num?)?.toInt() ?? 0;

  DateTime get checkedAt => DateTime.parse(j['checkedAt'] as String);
  bool get dbOk => _m('database')['ok'] == true;
  int get dbMs => _n('database', 'ms');
  bool get redisOk => _m('redis')['ok'] == true;
  int? get redisMs => (_m('redis')['ms'] as num?)?.toInt();
  String get version => _m('server')['version'] as String? ?? '?';
  String get environment => _m('server')['environment'] as String? ?? '?';
  int get uptimeMinutes => _n('server', 'uptimeMinutes');
  bool get crashReports => _m('server')['crashReports'] == true;
  int get otp24h => _n('otp', 'last24h');
  int get otp7d => _n('otp', 'last7d');
  int get otpUsed24h => _n('otp', 'used24h');
  int get otpWhatsApp24h => _n('otp', 'whatsapp24h');
  int get active24h => _n('sessions', 'active24h');
  int get active7d => _n('sessions', 'active7d');
  int get suspendedAccounts => _n('sessions', 'suspendedAccounts');
  int get pushDevices => _n('queues', 'pushDevices');
  int get pushBacklog => _n('queues', 'pushBacklog');
  int get eventsBacklog => _n('queues', 'eventsBacklog');
  int get eventsFailed => _n('queues', 'eventsFailed');
}

// ─────────────────────────────── annonces, commandes, équipe, finances

class AdminAnnouncement {
  const AdminAnnouncement({
    required this.id,
    required this.title,
    required this.body,
    required this.country,
    required this.recipients,
    required this.author,
    required this.createdAt,
  });
  final String id, title, body;
  final Country? country;
  final int recipients;
  final String? author;
  final DateTime createdAt;

  factory AdminAnnouncement.fromJson(Map<String, dynamic> j) => AdminAnnouncement(
    id: j['id'] as String,
    title: j['title'] as String,
    body: j['body'] as String,
    country: j['country'] == null ? null : Country.fromCode(j['country'] as String),
    recipients: _int(j['recipients']),
    author: j['author'] as String?,
    createdAt: DateTime.parse(j['createdAt'] as String),
  );
}

enum OrderState {
  fresh('new', 'Nouvelle'),
  confirmed('confirmed', 'Confirmée'),
  ready('ready', 'Prête'),
  delivering('delivering', 'En livraison'),
  completed('completed', 'Terminée'),
  cancelled('cancelled', 'Annulée');

  const OrderState(this.api, this.label);
  final String api, label;
  static OrderState of(Object? v) => values.firstWhere((s) => s.api == v, orElse: () => fresh);
}

class AdminOrder {
  const AdminOrder({
    required this.id,
    required this.number,
    required this.status,
    required this.customer,
    required this.delivery,
    required this.total,
    required this.createdAt,
    required this.businessId,
    required this.business,
    this.country,
  });
  final String id, number, customer, businessId, business;
  final Country? country;
  final OrderState status;
  final bool delivery;
  final int total;
  final DateTime createdAt;

  factory AdminOrder.fromJson(Map<String, dynamic> j) => AdminOrder(
    id: j['id'] as String,
    number: j['number'] as String,
    status: OrderState.of(j['status']),
    customer: j['customer'] as String,
    delivery: j['mode'] == 'delivery',
    total: _int(j['total']),
    createdAt: DateTime.parse(j['createdAt'] as String),
    businessId: j['businessId'] as String,
    business: j['business'] as String,
    country: j['country'] == null ? null : Country.fromCode(j['country'] as String),
  );
}

class AdminOrders {
  const AdminOrders({required this.items, required this.counts, required this.amount});
  final List<AdminOrder> items;
  final Map<OrderState, int> counts;
  final int amount;
  int get total => counts.values.fold(0, (a, b) => a + b);

  factory AdminOrders.fromJson(Map<String, dynamic> j) => AdminOrders(
    items: [for (final o in (j['items'] as List).cast<Map<String, dynamic>>()) AdminOrder.fromJson(o)],
    counts: {for (final e in ((j['counts'] as Map?) ?? const {}).entries) OrderState.of(e.key): _int(e.value)},
    amount: _int(j['amount']),
  );
}

class TeamMember {
  const TeamMember({
    required this.id,
    required this.phone,
    required this.name,
    required this.fixed,
    this.addedBy,
    this.addedAt,
  });
  final String? id;
  final String phone;
  final String? name;

  /// Numéro fixé dans ADMIN_PHONES (Render) : ne se retire pas depuis le back office.
  final bool fixed;
  final String? addedBy;
  final DateTime? addedAt;

  factory TeamMember.fromJson(Map<String, dynamic> j) => TeamMember(
    id: j['id'] as String?,
    phone: j['phone'] as String,
    name: j['name'] as String?,
    fixed: j['fixed'] == true,
    addedBy: j['addedBy'] as String?,
    addedAt: j['addedAt'] == null ? null : DateTime.parse(j['addedAt'] as String),
  );
}

enum ExpenseCategory {
  hosting('Hébergement', Icons.dns_rounded),
  sms('SMS', Icons.sms_rounded),
  marketing('Marketing', Icons.campaign_rounded),
  salaries('Salaires', Icons.badge_rounded),
  tools('Outils', Icons.build_rounded),
  fees('Frais', Icons.receipt_long_rounded),
  other('Autre', Icons.more_horiz_rounded);

  const ExpenseCategory(this.label, this.icon);
  final String label;
  final IconData icon;
  static ExpenseCategory of(Object? v) => values.firstWhere((c) => c.name == v, orElse: () => other);
}

class PlatformExpense {
  const PlatformExpense({
    required this.id,
    required this.label,
    required this.category,
    required this.amount,
    required this.spentOn,
    this.note,
    this.author,
  });
  final String id, label;
  final ExpenseCategory category;
  final int amount;
  final DateTime spentOn;
  final String? note, author;

  factory PlatformExpense.fromJson(Map<String, dynamic> j) => PlatformExpense(
    id: j['id'] as String,
    label: j['label'] as String,
    category: ExpenseCategory.of(j['category']),
    amount: _int(j['amount']),
    spentOn: DateTime.parse(j['spentOn'] as String),
    note: j['note'] as String?,
    author: j['author'] as String?,
  );
}

class FinanceMonth {
  const FinanceMonth(this.month, this.revenue, this.expenses);
  final DateTime month;
  final int revenue, expenses;
  int get profit => revenue - expenses;
}

class AdminFinances {
  const AdminFinances({
    required this.months,
    required this.allTimeRevenue,
    required this.allTimeExpenses,
    required this.mrr,
    required this.arpu,
    required this.payingShops,
    required this.renewalsCount,
    required this.renewalsAmount,
    required this.byMethod,
    required this.byCycle,
    required this.byCountry,
    required this.expensesByCategory,
  });
  final List<FinanceMonth> months;
  final int allTimeRevenue, allTimeExpenses, mrr, arpu, payingShops, renewalsCount, renewalsAmount;
  final List<(String, int)> byMethod, byCycle, byCountry, expensesByCategory;

  FinanceMonth get thisMonth => months.last;
  int get allTimeProfit => allTimeRevenue - allTimeExpenses;

  factory AdminFinances.fromJson(Map<String, dynamic> j) {
    List<(String, int)> pairs(String k) => [
      for (final p in (j[k] as List? ?? []).cast<Map<String, dynamic>>()) (p['key'] as String, _int(p['amount'])),
    ];
    final all = (j['allTime'] as Map).cast<String, dynamic>();
    final ren = (j['renewals30'] as Map).cast<String, dynamic>();
    return AdminFinances(
      months: [
        for (final m in (j['months'] as List).cast<Map<String, dynamic>>())
          FinanceMonth(DateTime.parse('${m['month']}-01'), _int(m['revenue']), _int(m['expenses'])),
      ],
      allTimeRevenue: _int(all['revenue']),
      allTimeExpenses: _int(all['expenses']),
      mrr: _int(j['mrr']),
      arpu: _int(j['arpu']),
      payingShops: _int(j['payingShops']),
      renewalsCount: _int(ren['count']),
      renewalsAmount: _int(ren['amount']),
      byMethod: pairs('byMethod'),
      byCycle: pairs('byCycle'),
      byCountry: pairs('byCountry'),
      expensesByCategory: pairs('expensesByCategory'),
    );
  }
}

/// Codes de connexion envoyés : coût estimé et fraude (back office).
class AdminOtpStats {
  const AdminOtpStats({
    required this.sent,
    required this.used,
    required this.cost,
    required this.usedRate,
    required this.byDay,
    required this.byChannel,
    required this.byCountry,
    required this.suspects,
    required this.blocks,
  });
  final int sent, used, cost, usedRate;
  final List<({DateTime day, int sent, int used, int cost})> byDay;
  final Map<String, ({int sent, int used, int cost})> byChannel, byCountry;
  final List<({String prefix, int sent, int used, int numbers})> suspects;
  final List<({String prefix, String reason, bool auto, String? byName, DateTime? expiresAt})> blocks;

  static ({int sent, int used, int cost}) _t(Object? v) {
    final m = v as Map;
    return (sent: _int(m['sent']), used: _int(m['used']), cost: _int(m['cost']));
  }

  factory AdminOtpStats.fromJson(Map<String, dynamic> j) {
    final t = j['total'] as Map;
    return AdminOtpStats(
      sent: _int(t['sent']),
      used: _int(t['used']),
      cost: _int(t['cost']),
      usedRate: _int(t['usedRate']),
      byDay: [
        for (final d in j['byDay'] as List)
          (
            day: DateTime.parse((d as Map)['day'] as String),
            sent: _int(d['sent']),
            used: _int(d['used']),
            cost: _int(d['cost']),
          ),
      ],
      byChannel: {for (final e in (j['byChannel'] as Map).entries) e.key as String: _t(e.value)},
      byCountry: {for (final e in (j['byCountry'] as Map).entries) e.key as String: _t(e.value)},
      suspects: [
        for (final s in j['suspects'] as List)
          (
            prefix: (s as Map)['prefix'] as String,
            sent: _int(s['sent']),
            used: _int(s['used']),
            numbers: _int(s['numbers']),
          ),
      ],
      blocks: [
        for (final b in j['blocks'] as List)
          (
            prefix: (b as Map)['prefix'] as String,
            reason: b['reason'] as String? ?? '',
            auto: b['auto'] == true,
            byName: b['byName'] as String?,
            expiresAt: _date(b['expiresAt']),
          ),
      ],
    );
  }
}

/// Commercial de terrain : boutiques apportées et commission.
class SalesAgent {
  const SalesAgent({
    required this.id,
    required this.name,
    required this.code,
    required this.perActive,
    required this.perPro,
    required this.active,
    required this.signups,
    required this.selling,
    required this.pro,
    required this.earned,
    required this.paid,
    required this.due,
    required this.shops,
    this.phone,
    this.zone,
  });
  final String id, name, code;
  final String? phone, zone;
  final int perActive, perPro, signups, selling, pro, earned, paid, due;
  final bool active;
  final List<({String id, String name, bool sold, bool pro})> shops;

  factory SalesAgent.fromJson(Map<String, dynamic> j) => SalesAgent(
    id: j['id'] as String,
    name: j['name'] as String,
    code: j['code'] as String,
    phone: j['phone'] as String?,
    zone: j['zone'] as String?,
    perActive: _int(j['perActive']),
    perPro: _int(j['perPro']),
    active: j['active'] == true,
    signups: _int(j['signups']),
    selling: _int(j['selling']),
    pro: _int(j['pro']),
    earned: _int(j['earned']),
    paid: _int(j['paid']),
    due: _int(j['due']),
    shops: [
      for (final s in (j['shops'] as List? ?? const []))
        (id: (s as Map)['id'] as String, name: s['name'] as String, sold: s['sold'] == true, pro: s['pro'] == true),
    ],
  );
}

/// Code promo : jours de Pro offerts ou remise.
class PromoCode {
  const PromoCode({
    required this.code,
    required this.label,
    required this.kind,
    required this.active,
    required this.uses,
    required this.paying,
    this.days,
    this.percent,
    this.maxUses,
    this.endsAt,
  });
  final String code, label, kind;
  final int? days, percent, maxUses;
  final DateTime? endsAt;
  final bool active;
  final int uses, paying;

  String get offer => kind == 'days' ? '$days jours de Pro offerts' : '-$percent % au prochain paiement';

  factory PromoCode.fromJson(Map<String, dynamic> j) => PromoCode(
    code: j['code'] as String,
    label: j['label'] as String? ?? '',
    kind: j['kind'] as String,
    days: (j['days'] as num?)?.toInt(),
    percent: (j['percent'] as num?)?.toInt(),
    maxUses: (j['maxUses'] as num?)?.toInt(),
    endsAt: _date(j['endsAt']),
    active: j['active'] == true,
    uses: _int(j['uses']),
    paying: _int(j['paying']),
  );
}
