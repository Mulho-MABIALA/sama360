import 'dart:async';

import 'package:dio/dio.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/api/api_client.dart';
import '../../core/format.dart';
import '../../core/glass.dart';
import '../../core/models.dart';
import '../../core/providers.dart';
import '../../core/responsive.dart';
import '../../core/theme.dart';
import '../../core/widgets.dart';
import '../home/monument.dart' show MonumentBackdrop;
import '../team/team_screen.dart' show openUrlProvider;
import 'auth_controller.dart';
import '../../core/i18n.dart';
import '../../core/language_picker.dart';

/// Étape 1 : numéro de téléphone.
class PhoneScreen extends ConsumerStatefulWidget {
  const PhoneScreen({super.key, this.tagline = 'Un seul compte. Plusieurs services.'});

  /// Phrase sous le logo (« Back office » dans l'application de l'équipe XIM).
  final String tagline;
  @override
  ConsumerState<PhoneScreen> createState() => _PhoneScreenState();
}

class _PhoneScreenState extends ConsumerState<PhoneScreen> {
  final _phone = TextEditingController();
  bool _busy = false;
  String? _error;

  @override
  void dispose() {
    _phone.dispose();
    super.dispose();
  }

  Future<void> _submit() async {
    final country = ref.read(loginCountryProvider);
    final phone = localPhone(_phone.text, country);
    if (phone == null) {
      final n = country.groups.fold(0, (a, b) => a + b);
      setState(() => _error = tr('Numéro invalide : {0} chiffres, ex. {1}', [n, country.example]));
      return;
    }
    final channels = ref.read(otpChannelsProvider).value ?? const [OtpChannel.sms];
    final channel = _channel(channels);
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      final sent = await ref.read(authProvider.notifier).requestOtp(phone, channel: channel);
      if (mounted) {
        context.push(
          '/otp',
          extra: OtpTarget(sent.phone, channel: sent.channel, channels: channels),
        );
      }
    } on ApiException catch (e) {
      // Un code a déjà été envoyé il y a moins d'une minute : on passe quand même à la saisie.
      if (e.code == 'OTP_TOO_SOON' && mounted) {
        context.push(
          '/otp',
          extra: OtpTarget(phone, channel: channel, channels: channels),
        );
      } else {
        setState(() => _error = e.message);
      }
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  /// Moyens proposés sur cet écran (l'appel vocal reste un recours, sur l'écran du code).
  static List<OtpChannel> _offered(List<OtpChannel> all) {
    final l = all.where((c) => c != OtpChannel.call).toList();
    return l.isEmpty ? all : l;
  }

  /// Moyen choisi : celui retenu sur ce téléphone s'il est proposé, sinon celui du serveur.
  OtpChannel _channel(List<OtpChannel> all) {
    final offered = _offered(all);
    final pref = ref.read(preferredOtpChannelProvider);
    return pref != null && offered.contains(pref) ? pref : offered.first;
  }

  @override
  Widget build(BuildContext context) {
    final top = MediaQuery.paddingOf(context).top;
    final channels = ref.watch(otpChannelsProvider).value ?? const [OtpChannel.sms];
    ref.watch(preferredOtpChannelProvider);
    final offered = _offered(channels);
    final channel = _channel(channels);
    return AuroraScaffold(
      // Grand écran (web) : le formulaire reste centré, à largeur de téléphone
      body: Align(
        alignment: Alignment.topCenter,
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 560),
          child: CenteredScroll(
            children: [
              // En-tête émeraude : logo brillant et nom XIM juste dessous.
              MonumentHeader(
                child: Stack(
                  children: [
                    Padding(
                      padding: EdgeInsets.fromLTRB(24, top + 36, 24, 44),
                      child: Column(
                        children: [
                          const BrandMark(size: 76),
                          const SizedBox(height: 2),
                          const SamaLogo(size: 34, onDark: true),
                          const SizedBox(height: 6),
                          Text(
                            tr(widget.tagline),
                            style: const TextStyle(color: Color(0xFFE6F4EE), fontSize: 15, fontWeight: FontWeight.w600),
                          ),
                        ],
                      ),
                    ),
                    // Langue choisie dès le début : français ou anglais
                    Positioned(top: top + 10, right: 14, child: const LanguageToggle(onDark: true)),
                  ],
                ),
              ),
              Transform.translate(
                offset: const Offset(0, 16), // sous l'en-tête, sans chevauchement
                child: Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 18),
                  child: Glass(
                    radius: 28,
                    padding: const EdgeInsets.fromLTRB(20, 22, 20, 20),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        Text(
                          tr('Votre numéro de téléphone'),
                          style: TextStyle(fontSize: 21, fontWeight: FontWeight.w800),
                        ),
                        const SizedBox(height: 6),
                        Text(
                          tr('Nous vous envoyons un code de connexion {0}.', [channel.by]),
                          key: const Key('otp_channel_text'),
                          style: TextStyle(color: AppColors.muted),
                        ),
                        if (offered.length > 1) ...[
                          const SizedBox(height: 12),
                          Row(
                            children: [
                              Text(tr('Recevoir le code par'), style: TextStyle(color: AppColors.muted, fontSize: 13)),
                              const SizedBox(width: 10),
                              for (final c in offered) ...[
                                Pill(
                                  key: Key('otp_by_${c.name}'),
                                  label: c.label,
                                  selected: c == channel,
                                  onTap: () => ref.read(preferredOtpChannelProvider.notifier).set(c),
                                ),
                                const SizedBox(width: 6),
                              ],
                            ],
                          ),
                        ],
                        const SizedBox(height: 16),
                        CountryPills(
                          value: ref.watch(loginCountryProvider),
                          onChanged: (c) => setState(() {
                            ref.read(loginCountryProvider.notifier).set(c);
                            _error = null;
                          }),
                        ),
                        const SizedBox(height: 14),
                        TextField(
                          key: const Key('phone'),
                          controller: _phone,
                          keyboardType: TextInputType.phone,
                          autofocus: true,
                          inputFormatters: [
                            FilteringTextInputFormatter.allow(RegExp(r'[\d ]')),
                            LengthLimitingTextInputFormatter(14),
                          ],
                          style: const TextStyle(fontSize: 18, fontWeight: FontWeight.w700, letterSpacing: 0.5),
                          decoration: InputDecoration(
                            labelText: tr('Numéro'),
                            hintText: tr('ex. {0}', [ref.watch(loginCountryProvider).example]),
                            hintStyle: TextStyle(
                              fontSize: 17,
                              fontWeight: FontWeight.w400,
                              letterSpacing: 0.5,
                              color: AppColors.muted.withValues(alpha: 0.4),
                            ),
                            prefixText: '+${ref.watch(loginCountryProvider).dial}  ',
                            prefixStyle: TextStyle(fontSize: 18, fontWeight: FontWeight.w700, color: AppColors.ink),
                            errorText: _error,
                            errorMaxLines: 3,
                          ),
                          onSubmitted: (_) => _submit(),
                        ),
                        const SizedBox(height: 18),
                        BusyButton(label: tr('Recevoir le code'), busy: _busy, onPressed: _submit, accent: true),
                        const SizedBox(height: 12),
                        LegalNotice(baseUrl: ref.watch(apiBaseUrlProvider), open: (u) => ref.read(openUrlProvider)(u)),
                        if (showServerSetting) ...[
                          const SizedBox(height: 6),
                          TextButton.icon(
                            key: const Key('server_setting'),
                            onPressed: () => editServerUrl(context, ref),
                            icon: const Icon(Icons.dns_rounded, size: 16),
                            label: Text(
                              'Serveur : ${ref.watch(serverUrlProvider).replaceFirst(RegExp(r'^https?://'), '')}',
                              style: const TextStyle(fontSize: 12.5),
                            ),
                          ),
                        ],
                      ],
                    ),
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// Étape 2 : code à 6 chiffres.
class OtpScreen extends ConsumerStatefulWidget {
  const OtpScreen({super.key, required this.target});
  final OtpTarget target;
  String get phone => target.phone;
  @override
  ConsumerState<OtpScreen> createState() => _OtpScreenState();
}

/// Renvoi par le même moyen : 1 minute ; changer de moyen (WhatsApp → SMS…) : 15 secondes.
/// Renvoi par le même moyen : 3 minutes (comme le serveur ; le code reste valable 5 minutes).
const _resendAfter = 180;

/// Autre moyen (WhatsApp → SMS, appel) : 1 minute.
const _switchAfter = 60;

/// « 2:45 » ou « 45 s »
String _clock(int s) => s >= 60 ? '${s ~/ 60}:${(s % 60).toString().padLeft(2, '0')}' : tr('{0} s', [s]);

class _OtpScreenState extends ConsumerState<OtpScreen> {
  final _code = TextEditingController();
  bool _busy = false;
  String? _error;
  int _elapsed = 0;
  Timer? _timer;
  late OtpChannel _channel = widget.target.channel;
  OtpChannel? _sending;

  int get _wait => (_resendAfter - _elapsed).clamp(0, _resendAfter);

  @override
  void initState() {
    super.initState();
    _startTimer();
  }

  void _startTimer() {
    _timer?.cancel();
    setState(() => _elapsed = 0);
    _timer = Timer.periodic(const Duration(seconds: 1), (t) {
      if (!mounted) return t.cancel();
      setState(() => _elapsed++);
      if (_elapsed >= _resendAfter) t.cancel();
    });
  }

  @override
  void dispose() {
    _timer?.cancel();
    _code.dispose();
    super.dispose();
  }

  Future<void> _verify() async {
    if (_code.text.length != 6) {
      setState(() => _error = tr('Le code contient 6 chiffres'));
      return;
    }
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      // La redirection du routeur prend le relais une fois connecté.
      final restored = await ref.read(authProvider.notifier).verifyOtp(widget.phone, _code.text);
      if (restored && mounted) showInfo(context, tr('Bon retour ! Votre compte et vos boutiques sont restaurés.'));
    } on ApiException catch (e) {
      final left = e.detailInt('remainingAttempts');
      setState(() => _error = left != null ? tr('{0} — {1} essai(s) restant(s)', [e.message, left]) : e.message);
      _code.clear();
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  /// Renvoie le code, par le même moyen ou par un autre (« Pas reçu ? »).
  Future<void> _resend([OtpChannel? channel]) async {
    final c = channel ?? _channel;
    setState(() => _sending = c);
    try {
      final sent = await ref.read(authProvider.notifier).requestOtp(widget.phone, channel: c);
      if (!mounted) return;
      setState(() => _channel = sent.channel);
      if (sent.channel != OtpChannel.call) await ref.read(preferredOtpChannelProvider.notifier).set(sent.channel);
      _startTimer();
      if (mounted) showInfo(context, tr('Nouveau code envoyé {0}', [sent.channel.by]));
    } catch (e) {
      if (mounted) showError(context, e);
    } finally {
      if (mounted) setState(() => _sending = null);
    }
  }

  String get _tip => switch (_channel) {
    OtpChannel.whatsapp => tr('Ouvrez WhatsApp : le code arrive dans un message.'),
    OtpChannel.call => tr('Décrochez : une voix vous dicte le code.'),
    OtpChannel.sms => tr('Le code arrive par SMS dans quelques secondes.'),
  };

  IconData _icon(OtpChannel c) => switch (c) {
    OtpChannel.whatsapp => Icons.chat_rounded,
    OtpChannel.sms => Icons.sms_rounded,
    OtpChannel.call => Icons.phone_in_talk_rounded,
  };

  @override
  Widget build(BuildContext context) {
    final top = MediaQuery.paddingOf(context).top;
    const muted = Color(0xFFCDE9DD);
    final others = widget.target.channels.where((c) => c != _channel).toList();
    return AuroraScaffold(
      // Grand écran (web) : le formulaire reste centré, à largeur de téléphone
      body: Align(
        alignment: Alignment.topCenter,
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 560),
          child: CenteredScroll(
            children: [
              // En-tête émeraude, comme l'écran du numéro : le moyen d'envoi et le numéro.
              MonumentHeader(
                child: Padding(
                  padding: EdgeInsets.fromLTRB(12, top + 4, 12, 40),
                  child: Column(
                    children: [
                      Align(
                        alignment: Alignment.centerLeft,
                        child: IconButton(
                          tooltip: tr('Changer de numéro'),
                          onPressed: () => context.canPop() ? context.pop() : context.go('/login'),
                          icon: const Icon(Icons.arrow_back_rounded, color: Colors.white),
                        ),
                      ),
                      GlossyOrb(
                        icon: _icon(_channel),
                        color: _channel == OtpChannel.whatsapp ? AppColors.whatsapp : AppColors.leaf,
                        size: 68,
                        iconColor: _channel == OtpChannel.whatsapp ? AppColors.onWhatsapp : Colors.white,
                      ),
                      const SizedBox(height: 14),
                      Text(
                        tr('Code de connexion'),
                        style: TextStyle(color: Colors.white, fontSize: 24, fontWeight: FontWeight.w800),
                      ),
                      const SizedBox(height: 4),
                      Text(
                        tr('Envoyé {0} au {1}', [_channel.by, intlPhone(widget.phone)]),
                        key: const Key('otp_sent_to'),
                        textAlign: TextAlign.center,
                        style: const TextStyle(color: muted, fontSize: 15),
                      ),
                    ],
                  ),
                ),
              ),
              Transform.translate(
                offset: const Offset(0, 16), // sous l'en-tête, sans chevauchement
                child: Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 18),
                  child: Glass(
                    radius: 28,
                    padding: const EdgeInsets.fromLTRB(18, 20, 18, 16),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        Row(
                          children: [
                            Icon(Icons.info_outline_rounded, size: 18, color: AppColors.muted),
                            const SizedBox(width: 8),
                            Expanded(
                              child: Text(_tip, style: TextStyle(color: AppColors.muted, fontSize: 13.5)),
                            ),
                          ],
                        ),
                        const SizedBox(height: 16),
                        _CodeBoxes(controller: _code, error: _error, onComplete: _verify),
                        const SizedBox(height: 18),
                        BusyButton(label: tr('Valider'), busy: _busy, onPressed: _verify, accent: true),
                        const SizedBox(height: 4),
                        TextButton.icon(
                          key: const Key('otp_resend'),
                          onPressed: _wait == 0 && _sending == null ? () => _resend() : null,
                          icon: const Icon(Icons.refresh_rounded, size: 18),
                          label: Text(
                            _wait == 0 ? tr('Renvoyer le code') : tr('Renvoyer le code dans {0}', [_clock(_wait)]),
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              ),
              if (others.isNotEmpty)
                Padding(
                  padding: const EdgeInsets.only(top: 22, bottom: 24),
                  child: Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 18),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        Text(
                          tr('Pas reçu ? Essayez autrement'),
                          textAlign: TextAlign.center,
                          style: TextStyle(fontWeight: FontWeight.w800, color: AppColors.ink),
                        ),
                        const SizedBox(height: 4),
                        Text(
                          _elapsed >= _switchAfter
                              ? tr('Recevez le code par un autre moyen.')
                              : tr('Possible dans {0}, le temps que le code arrive.', [
                                  _clock(_switchAfter - _elapsed),
                                ]),
                          textAlign: TextAlign.center,
                          style: TextStyle(color: AppColors.muted, fontSize: 12.5),
                        ),
                        const SizedBox(height: 12),
                        Row(
                          children: [
                            for (final (i, c) in others.indexed) ...[
                              if (i > 0) const SizedBox(width: 10),
                              Expanded(
                                child: OutlinedButton.icon(
                                  key: Key('otp_switch_${c.name}'),
                                  style: OutlinedButton.styleFrom(
                                    minimumSize: const Size(0, 50),
                                    padding: const EdgeInsets.symmetric(horizontal: 8),
                                    backgroundColor: AppColors.surface(0.7),
                                  ),
                                  onPressed: _elapsed >= _switchAfter && _sending == null ? () => _resend(c) : null,
                                  icon: _sending == c
                                      ? const SizedBox(
                                          width: 18,
                                          height: 18,
                                          child: CircularProgressIndicator(strokeWidth: 2),
                                        )
                                      : Icon(_icon(c), size: 19),
                                  label: FittedBox(fit: BoxFit.scaleDown, child: Text(c.action)),
                                ),
                              ),
                            ],
                          ],
                        ),
                      ],
                    ),
                  ),
                ),
            ],
          ),
        ),
      ),
    );
  }
}

/// Six cases pour le code ; un seul champ invisible dessous (collage, remplissage auto du SMS).
class _CodeBoxes extends StatefulWidget {
  const _CodeBoxes({required this.controller, required this.error, required this.onComplete});
  final TextEditingController controller;
  final String? error;
  final VoidCallback onComplete;

  @override
  State<_CodeBoxes> createState() => _CodeBoxesState();
}

class _CodeBoxesState extends State<_CodeBoxes> {
  final _focus = FocusNode();

  @override
  void initState() {
    super.initState();
    widget.controller.addListener(_changed);
    _focus.addListener(_changed);
  }

  void _changed() => setState(() {});

  @override
  void dispose() {
    widget.controller.removeListener(_changed);
    _focus.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final code = widget.controller.text;
    final error = widget.error != null;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Stack(
          children: [
            Row(
              children: [
                for (var i = 0; i < 6; i++) ...[
                  if (i > 0) SizedBox(width: i == 3 ? 14 : 8),
                  Expanded(
                    child: AnimatedContainer(
                      duration: const Duration(milliseconds: 160),
                      height: 58,
                      alignment: Alignment.center,
                      decoration: BoxDecoration(
                        color: AppColors.surface(0.85),
                        borderRadius: BorderRadius.circular(14),
                        border: Border.all(
                          width: 2,
                          color: error
                              ? AppColors.danger
                              : _focus.hasFocus && i == code.length.clamp(0, 5)
                              ? AppColors.green
                              : i < code.length
                              ? AppColors.green.withValues(alpha: 0.35)
                              : AppColors.line,
                        ),
                      ),
                      child: Text(
                        i < code.length ? code[i] : '',
                        style: TextStyle(fontSize: 26, fontWeight: FontWeight.w800, color: AppColors.ink),
                      ),
                    ),
                  ),
                ],
              ],
            ),
            Positioned.fill(
              child: Semantics(
                label: tr('Code à 6 chiffres'),
                child: TextField(
                  key: const Key('code'),
                  controller: widget.controller,
                  focusNode: _focus,
                  autofocus: true,
                  keyboardType: TextInputType.number,
                  autofillHints: const [AutofillHints.oneTimeCode],
                  inputFormatters: [FilteringTextInputFormatter.digitsOnly, LengthLimitingTextInputFormatter(6)],
                  showCursor: false,
                  enableInteractiveSelection: false,
                  style: const TextStyle(color: Colors.transparent, fontSize: 1),
                  decoration: const InputDecoration(
                    border: InputBorder.none,
                    enabledBorder: InputBorder.none,
                    focusedBorder: InputBorder.none,
                    filled: false,
                    counterText: '',
                    contentPadding: EdgeInsets.zero,
                  ),
                  onChanged: (v) {
                    if (v.length == 6) widget.onComplete();
                  },
                ),
              ),
            ),
          ],
        ),
        if (error) ...[
          const SizedBox(height: 8),
          Text(
            widget.error!,
            textAlign: TextAlign.center,
            style: TextStyle(color: AppColors.danger, fontWeight: FontWeight.w600, fontSize: 13),
          ),
        ],
      ],
    );
  }
}

/// En-tête des écrans de connexion : la photo du monument du jour (elle change chaque jour),
/// sous un voile vert profond pour que le logo et le texte restent lisibles.
class MonumentHeader extends StatelessWidget {
  const MonumentHeader({super.key, required this.child});
  final Widget child;

  @override
  Widget build(BuildContext context) => ClipRRect(
    // Grand écran : l'en-tête flotte au milieu, arrondi de partout
    borderRadius: isWideScreen(context)
        ? BorderRadius.circular(32)
        : const BorderRadius.vertical(bottom: Radius.circular(40)),
    child: Stack(
      children: [
        const Positioned.fill(
          child: AuroraBackground(tone: AuroraTone.deep, child: SizedBox.expand()),
        ),
        const Positioned.fill(child: MonumentBackdrop()),
        const Positioned.fill(
          child: DecoratedBox(
            decoration: BoxDecoration(
              gradient: LinearGradient(
                begin: Alignment.topCenter,
                end: Alignment.bottomCenter,
                stops: [0, 0.45, 1],
                colors: [Color(0x26000000), Color(0x00052A1F), Color(0x99052A1F)],
              ),
            ),
          ),
        ),
        SizedBox(width: double.infinity, child: child),
      ],
    ),
  );
}

/// Étape 3 (première connexion) : prénom et nom, dans le même décor que la connexion.
class ProfileSetupScreen extends ConsumerStatefulWidget {
  const ProfileSetupScreen({super.key});
  @override
  ConsumerState<ProfileSetupScreen> createState() => _ProfileSetupScreenState();
}

class _ProfileSetupScreenState extends ConsumerState<ProfileSetupScreen> {
  final _first = TextEditingController();
  final _last = TextEditingController();
  final _lastFocus = FocusNode();
  bool _busy = false;
  String? _firstError, _lastError;

  @override
  void dispose() {
    _first.dispose();
    _last.dispose();
    _lastFocus.dispose();
    super.dispose();
  }

  Future<void> _save() async {
    final first = _first.text.trim().replaceAll(RegExp(r'\s+'), ' ');
    final last = _last.text.trim().replaceAll(RegExp(r'\s+'), ' ');
    setState(() {
      _firstError = first.length < 2 ? tr('Entrez votre prénom') : null;
      _lastError = last.length < 2 ? tr('Entrez votre nom') : null;
    });
    if (_firstError != null || _lastError != null) return;
    setState(() => _busy = true);
    try {
      await ref.read(authProvider.notifier).saveName('$first $last');
    } catch (e) {
      if (mounted) showError(context, e);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final top = MediaQuery.paddingOf(context).top;
    return AuroraScaffold(
      body: Align(
        alignment: Alignment.topCenter,
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 560),
          child: CenteredScroll(
            children: [
              MonumentHeader(
                child: Padding(
                  padding: EdgeInsets.fromLTRB(24, top + 36, 24, 44),
                  child: Column(
                    children: [
                      BrandMark(size: 68),
                      SizedBox(height: 12),
                      Text(
                        tr('Bienvenue sur XIM'),
                        textAlign: TextAlign.center,
                        style: TextStyle(color: Colors.white, fontSize: 25, fontWeight: FontWeight.w800),
                      ),
                      SizedBox(height: 4),
                      Text(
                        tr('Faisons connaissance'),
                        style: TextStyle(color: Color(0xFFE6F4EE), fontSize: 15, fontWeight: FontWeight.w600),
                      ),
                    ],
                  ),
                ),
              ),
              Transform.translate(
                offset: const Offset(0, 16), // sous l'en-tête, sans chevauchement
                child: Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 18),
                  child: Glass(
                    radius: 28,
                    padding: const EdgeInsets.fromLTRB(20, 22, 20, 20),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        Text(tr('Quel est votre nom ?'), style: TextStyle(fontSize: 21, fontWeight: FontWeight.w800)),
                        const SizedBox(height: 6),
                        Text(
                          tr('Il s’affiche dans votre profil et auprès de votre équipe.'),
                          style: TextStyle(color: AppColors.muted),
                        ),
                        const SizedBox(height: 18),
                        TextField(
                          key: const Key('firstName'),
                          controller: _first,
                          autofocus: true,
                          textCapitalization: TextCapitalization.words,
                          textInputAction: TextInputAction.next,
                          autofillHints: const [AutofillHints.givenName],
                          decoration: InputDecoration(
                            labelText: tr('Prénom'),
                            hintText: tr('Ex. Awa'),
                            prefixIcon: const Icon(Icons.person_rounded),
                            errorText: _firstError,
                          ),
                          onChanged: (_) => _firstError == null ? null : setState(() => _firstError = null),
                          onSubmitted: (_) => _lastFocus.requestFocus(),
                        ),
                        const SizedBox(height: 12),
                        TextField(
                          key: const Key('lastName'),
                          controller: _last,
                          focusNode: _lastFocus,
                          textCapitalization: TextCapitalization.words,
                          textInputAction: TextInputAction.done,
                          autofillHints: const [AutofillHints.familyName],
                          decoration: InputDecoration(
                            labelText: tr('Nom'),
                            hintText: tr('Ex. Ndiaye'),
                            prefixIcon: const Icon(Icons.badge_rounded),
                            errorText: _lastError,
                          ),
                          onChanged: (_) => _lastError == null ? null : setState(() => _lastError = null),
                          onSubmitted: (_) => _save(),
                        ),
                        const SizedBox(height: 20),
                        BusyButton(
                          key: const Key('profile_continue'),
                          label: tr('Continuer'),
                          busy: _busy,
                          onPressed: _save,
                          accent: true,
                        ),
                      ],
                    ),
                  ),
                ),
              ),
              // Ce qui attend le commerçant : les 3 étapes, numérotées, dans une carte comme celle du dessus.
              // (La carte du nom est décalée de 16 vers le bas : on laisse cet espace en plus.)
              const Padding(padding: EdgeInsets.fromLTRB(18, 16 + 20, 18, 32), child: _NextSteps()),
            ],
          ),
        ),
      ),
    );
  }
}

/// « En 1 minute » : l'étape en cours (le nom) puis les suivantes, reliées par un trait.
class _NextSteps extends StatelessWidget {
  const _NextSteps();

  static const _steps = [
    ('Votre nom', 'Maintenant, sur cet écran'),
    ('Votre boutique', 'Son nom et votre métier'),
    ('Vos produits', 'Ajoutez-les, puis faites votre première vente'),
  ];

  @override
  Widget build(BuildContext context) => Glass(
    radius: 24,
    padding: const EdgeInsets.fromLTRB(18, 16, 18, 18),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          children: [
            Icon(Icons.timer_outlined, size: 18, color: AppColors.green),
            const SizedBox(width: 8),
            Text(tr('Votre boutique prête en 1 minute'), style: TextStyle(fontWeight: FontWeight.w800, fontSize: 15.5)),
          ],
        ),
        const SizedBox(height: 14),
        for (final (i, (title, line)) in _steps.indexed)
          IntrinsicHeight(
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                // Numéro dans un rond, et le trait qui le relie à l'étape suivante
                SizedBox(
                  width: 30,
                  child: Column(
                    children: [
                      Container(
                        width: 30,
                        height: 30,
                        alignment: Alignment.center,
                        // L'étape en cours (le nom) : rond plein ; les suivantes : rond clair
                        decoration: BoxDecoration(
                          color: i == 0 ? AppColors.green : AppColors.green.withValues(alpha: 0.14),
                          shape: BoxShape.circle,
                        ),
                        child: Text(
                          '${i + 1}',
                          style: TextStyle(
                            color: i == 0 ? AppColors.onGreen : AppColors.green,
                            fontWeight: FontWeight.w900,
                            fontSize: 14,
                          ),
                        ),
                      ),
                      if (i < _steps.length - 1)
                        Expanded(
                          child: Container(
                            width: 2,
                            margin: const EdgeInsets.symmetric(vertical: 4),
                            color: AppColors.green.withValues(alpha: 0.25),
                          ),
                        ),
                    ],
                  ),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: Padding(
                    padding: const EdgeInsets.only(top: 4, bottom: 16),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(tr(title), style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 15)),
                        const SizedBox(height: 2),
                        Text(tr(line), style: TextStyle(color: AppColors.muted, fontSize: 13)),
                      ],
                    ),
                  ),
                ),
              ],
            ),
          ),
        // Le cadeau à l'arrivée
        Container(
          padding: const EdgeInsets.fromLTRB(12, 10, 12, 10),
          decoration: BoxDecoration(
            color: AppColors.orange.withValues(alpha: 0.12),
            borderRadius: BorderRadius.circular(16),
          ),
          child: Row(
            children: [
              Icon(Icons.card_giftcard_rounded, size: 22, color: AppColors.orange),
              const SizedBox(width: 10),
              Expanded(
                child: Text.rich(
                  TextSpan(
                    children: [
                      TextSpan(
                        text: tr('XIM Pro offert '),
                        style: TextStyle(fontWeight: FontWeight.w800),
                      ),
                      TextSpan(text: tr('pendant 15 jours pour tout essayer')),
                    ],
                  ),
                  style: TextStyle(fontSize: 13.5),
                ),
              ),
            ],
          ),
        ),
      ],
    ),
  );
}

/// Réglage du serveur visible tant que l'app n'est pas publiée sur les stores
/// (`--dart-define=STORE=true` pour le masquer).
const showServerSetting = !bool.fromEnvironment('STORE');

/// Adresse du serveur (ex. le PC sur le même Wi-Fi : http://192.168.1.20:3000), vérifiée avant d'être gardée.
Future<void> editServerUrl(BuildContext context, WidgetRef ref) async {
  final ctrl = TextEditingController(text: ref.read(serverUrlProvider));
  String? error;
  var testing = false;
  final saved = await showDialog<String?>(
    context: context,
    builder: (ctx) => StatefulBuilder(
      builder: (ctx, setState) => AlertDialog(
        title: Text(tr('Serveur XIM')),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              tr('Pour les tests : l’adresse du PC qui fait tourner l’API, sur le même Wi-Fi que le téléphone.'),
              style: TextStyle(color: AppColors.muted, fontSize: 13),
            ),
            const SizedBox(height: 10),
            TextField(
              key: const Key('server_url'),
              controller: ctrl,
              keyboardType: TextInputType.url,
              autocorrect: false,
              decoration: InputDecoration(hintText: 'http://192.168.1.20:3000', errorText: error, errorMaxLines: 3),
            ),
          ],
        ),
        actions: dialogActions([
          TextButton(onPressed: () => Navigator.pop(ctx, ''), child: Text(tr('Par défaut'))),
          CancelButton(onPressed: () => Navigator.pop(ctx)),
          ConfirmButton(
            label: testing ? tr('Test…') : tr('Enregistrer'),
            onPressed: () async {
              var url = ctrl.text.trim().replaceAll(RegExp(r'/+$'), '');
              if (!url.startsWith('http')) url = 'http://$url';
              setState(() {
                testing = true;
                error = null;
              });
              final ok = await serverReachable(url);
              if (!ctx.mounted) return;
              if (ok) {
                Navigator.pop(ctx, url);
              } else {
                setState(() {
                  testing = false;
                  error = tr('Pas de réponse de {0}/health. Vérifiez l’adresse, le Wi-Fi et que l’API tourne.', [url]);
                });
              }
            },
          ),
        ]),
      ),
    ),
  );
  // Pas de dispose immédiat : le dialogue se ferme encore en animation avec ce contrôleur.
  if (saved == null) return;
  await ref.read(serverUrlProvider.notifier).set(saved.isEmpty ? null : saved);
  if (context.mounted) showInfo(context, saved.isEmpty ? tr('Serveur par défaut') : tr('Serveur enregistré'));
}

/// Le serveur répond-il à /health ? (remplaçable dans les tests)
Future<bool> Function(String url) serverReachable = (url) async {
  try {
    final r = await Dio(
      BaseOptions(connectTimeout: const Duration(seconds: 5), receiveTimeout: const Duration(seconds: 5)),
    ).get<dynamic>('$url/health');
    return r.statusCode == 200;
  } catch (_) {
    return false;
  }
};
