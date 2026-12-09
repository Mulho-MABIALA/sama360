import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/admin_models.dart';
import '../../core/format.dart';
import '../../core/glass.dart';
import '../../core/providers.dart';
import '../../core/theme.dart';
import '../../core/widgets.dart';
import '../auth/auth_controller.dart';
import 'profile_screen.dart' show appVersion;
import '../../core/i18n.dart';

/// Mes suggestions et les réponses de l'équipe XIM.
final myFeedbackProvider = FutureProvider.autoDispose<List<MyFeedback>>((ref) => ref.read(repoProvider).myFeedback());

/// Profil → Suggestions : une idée, un problème… L'équipe XIM les lit dans son back office.
class FeedbackScreen extends ConsumerStatefulWidget {
  const FeedbackScreen({super.key});

  @override
  ConsumerState<FeedbackScreen> createState() => _FeedbackScreenState();
}

class _FeedbackScreenState extends ConsumerState<FeedbackScreen> {
  final _message = TextEditingController();
  FeedbackKind _kind = FeedbackKind.idea;
  bool _busy = false;
  bool _sent = false;

  @override
  void dispose() {
    _message.dispose();
    super.dispose();
  }

  Future<void> _send() async {
    final text = _message.text.trim();
    if (text.length < 3) {
      showInfo(context, tr('Écrivez quelques mots'));
      return;
    }
    setState(() => _busy = true);
    try {
      await ref
          .read(repoProvider)
          .sendFeedback(_kind, text, businessId: ref.read(authProvider).value?.business?.id, appVersion: appVersion);
      ref.invalidate(myFeedbackProvider);
      if (mounted) setState(() => _sent = true);
    } catch (e) {
      if (mounted) showError(context, e);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) => AuroraScaffold(
    appBar: AppBar(
      title: Text(tr('Suggestions'), style: TextStyle(fontWeight: FontWeight.w800)),
    ),
    body: _sent ? _thanks() : _form(),
  );

  Widget _thanks() => Center(
    child: Padding(
      padding: const EdgeInsets.all(28),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(Icons.favorite_rounded, size: 56, color: AppColors.green),
          const SizedBox(height: 14),
          Text(
            tr('Merci !'),
            key: Key('feedback_thanks'),
            style: TextStyle(fontSize: 22, fontWeight: FontWeight.w900),
          ),
          const SizedBox(height: 6),
          Text(
            tr('L’équipe XIM lit chaque message. Vos idées font avancer l’application.'),
            textAlign: TextAlign.center,
            style: TextStyle(color: AppColors.muted),
          ),
          const SizedBox(height: 20),
          OutlinedButton(
            onPressed: () => setState(() {
              _sent = false;
              _message.clear();
            }),
            child: Text(tr('Envoyer un autre message')),
          ),
        ],
      ),
    ),
  );

  Widget _form() => ListView(
    padding: const EdgeInsets.fromLTRB(16, 4, 16, 32),
    children: [
      Text(
        tr('Une idée pour améliorer XIM, un problème, une fonction qui vous manque ? Dites-le-nous.'),
        style: TextStyle(color: AppColors.muted),
      ),
      const SizedBox(height: 16),
      Wrap(
        spacing: 8,
        runSpacing: 8,
        children: [
          for (final k in FeedbackKind.values)
            ChoiceChip(
              key: Key('fb_kind_${k.api}'),
              avatar: Icon(k.icon, size: 18),
              label: Text(k.label),
              selected: _kind == k,
              onSelected: (_) => setState(() => _kind = k),
            ),
        ],
      ),
      const SizedBox(height: 16),
      Glass(
        radius: 20,
        padding: const EdgeInsets.all(4),
        child: TextField(
          key: const Key('fb_message'),
          controller: _message,
          minLines: 6,
          maxLines: 12,
          maxLength: 2000,
          textCapitalization: TextCapitalization.sentences,
          decoration: InputDecoration(
            hintText: switch (_kind) {
              FeedbackKind.idea => tr('Ex. : pouvoir envoyer le reçu par SMS'),
              FeedbackKind.problem => tr('Qu’avez-vous fait, et que s’est-il passé ?'),
              FeedbackKind.other => tr('Votre message'),
            },
          ),
        ),
      ),
      const SizedBox(height: 16),
      BusyButton(key: const Key('fb_send'), label: tr('Envoyer'), busy: _busy, accent: true, onPressed: _send),
      ...switch (ref.watch(myFeedbackProvider).value) {
        null || [] => const <Widget>[],
        final mine => [
          const SizedBox(height: 26),
          Text(
            tr('Mes messages'),
            style: TextStyle(fontWeight: FontWeight.w900, fontSize: 16, color: AppColors.ink),
          ),
          const SizedBox(height: 8),
          for (final f in mine) _Mine(f),
        ],
      },
    ],
  );
}

/// Un de mes messages et, dessous, la réponse de l'équipe XIM.
class _Mine extends StatelessWidget {
  const _Mine(this.f);
  final MyFeedback f;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.only(bottom: 10),
    child: Glass(
      key: Key('mine_${f.id}'),
      radius: 18,
      padding: const EdgeInsets.all(14),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Icon(f.kind.icon, size: 16, color: AppColors.muted),
              const SizedBox(width: 6),
              Text(dateTime(f.createdAt), style: TextStyle(color: AppColors.muted, fontSize: 12)),
              const Spacer(),
              Text(
                f.reply != null
                    ? tr('Répondu')
                    : (f.status == FeedbackStatus.fresh ? tr('Envoyé') : tr('Lu par l’équipe')),
                style: TextStyle(
                  color: f.reply != null ? AppColors.green : AppColors.muted,
                  fontSize: 12,
                  fontWeight: FontWeight.w800,
                ),
              ),
            ],
          ),
          const SizedBox(height: 6),
          Text(f.message),
          if (f.reply != null) ...[
            const SizedBox(height: 10),
            Container(
              width: double.infinity,
              padding: const EdgeInsets.all(12),
              decoration: BoxDecoration(color: AppColors.greenSoft, borderRadius: BorderRadius.circular(14)),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    tr('Réponse de l’équipe XIM'),
                    style: TextStyle(color: AppColors.green, fontWeight: FontWeight.w900, fontSize: 12.5),
                  ),
                  const SizedBox(height: 4),
                  Text(f.reply!, key: Key('reply_${f.id}')),
                ],
              ),
            ),
          ],
        ],
      ),
    ),
  );
}
