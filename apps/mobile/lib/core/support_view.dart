import 'package:material_ui/material_ui.dart';
import 'i18n.dart';

/// Vue support XIM : l'équipe ouvre la boutique d'un commerçant (qui l'a autorisé), en lecture
/// seule, depuis le back office (…/app/?support=JETON&b=BOUTIQUE). Session à part, rien n'est
/// gardé sur l'appareil, pas de notifications : le jeton expire au bout de 30 minutes.
class SupportView {
  SupportView._();

  static String? token;
  static String? businessId;

  static bool get active => token != null && businessId != null;

  /// Lit le lien d'ouverture (version web).
  static void readFrom(Uri uri) {
    final t = uri.queryParameters['support'];
    final b = uri.queryParameters['b'];
    if (t != null && t.length > 20 && b != null && b.length == 36) {
      token = t;
      businessId = b;
    }
  }
}

/// Bandeau en haut de l'écran pendant une vue support.
class SupportBanner extends StatelessWidget {
  const SupportBanner({super.key, required this.child});
  final Widget child;

  @override
  Widget build(BuildContext context) {
    if (!SupportView.active) return child;
    return Column(
      children: [
        Material(
          key: const Key('support_banner'),
          color: const Color(0xFFFFC94A),
          child: SafeArea(
            bottom: false,
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 7),
              child: Row(
                children: [
                  const Icon(Icons.support_agent_rounded, size: 18, color: Colors.black87),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Text(
                      tr('Vue support XIM · lecture seule : aucune modification possible (30 min)'),
                      style: TextStyle(color: Colors.black87, fontWeight: FontWeight.w800, fontSize: 12.5),
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
        Expanded(child: child),
      ],
    );
  }
}
