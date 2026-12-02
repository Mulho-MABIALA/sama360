import 'package:flutter/services.dart' show LogicalKeyboardKey;
import 'package:material_ui/material_ui.dart';

/// Tailles d'écran : téléphone, tablette, ordinateur, télé.
///
/// - moins de [Breakpoints.rail] : téléphone (et petite tablette en portrait), barre de navigation en bas ;
/// - à partir de [Breakpoints.rail] : tablette et plus, menu sur le côté gauche ;
/// - à partir de [Breakpoints.extended] : le menu affiche aussi les noms ;
/// - très grand écran (télé, grand moniteur) : toute l'interface est agrandie ([UiScale]).
abstract final class Breakpoints {
  static const double rail = 700;
  static const double extended = 1200;

  /// Largeur au-delà de laquelle l'interface est agrandie (télé, grand moniteur).
  static const double bigScreen = 1700;
}

/// Largeur de lecture du contenu sur grand écran : au-delà, il est centré.
const double kContentMaxWidth = 1040;

bool isWideScreen(BuildContext context) => MediaQuery.sizeOf(context).width >= Breakpoints.rail;

/// Marge de côté pour que le contenu tienne dans [maxWidth] au centre (16 sur téléphone).
double sideGutter(double width, {double maxWidth = kContentMaxWidth}) =>
    width > maxWidth + 32 ? (width - maxWidth) / 2 : 16;

/// Centre son contenu et limite sa largeur sur grand écran ; ne fait rien sur téléphone.
/// Le fond (dégradé, photo) reste en pleine largeur : seul le contenu est cadré.
class ContentFrame extends StatelessWidget {
  const ContentFrame({super.key, required this.child, this.maxWidth = kContentMaxWidth});
  final Widget child;
  final double maxWidth;

  @override
  Widget build(BuildContext context) {
    if (maxWidth == double.infinity) return child;
    return LayoutBuilder(
      builder: (context, c) {
        if (!c.hasBoundedWidth || c.maxWidth <= maxWidth) return child;
        return Align(
          alignment: Alignment.topCenter,
          child: SizedBox(width: maxWidth, child: child),
        );
      },
    );
  }
}

/// Barre du haut alignée sur le contenu centré (le titre ne part pas tout à gauche de l'écran).
class FramedAppBar extends StatelessWidget implements PreferredSizeWidget {
  const FramedAppBar({super.key, required this.appBar, this.maxWidth = kContentMaxWidth});
  final PreferredSizeWidget appBar;
  final double maxWidth;

  @override
  Size get preferredSize => appBar.preferredSize;

  @override
  Widget build(BuildContext context) => ContentFrame(maxWidth: maxWidth, child: appBar);
}

/// Grand écran (télé, moniteur 2K/4K) : toute l'interface est agrandie, pour être lisible de loin
/// et ne pas flotter au milieu d'un écran immense. Les touches et les clics suivent l'agrandissement.
class UiScale extends StatelessWidget {
  const UiScale({super.key, required this.child});
  final Widget child;

  /// Facteur d'agrandissement pour une largeur d'écran donnée (1 = taille normale).
  static double factorFor(Size size) {
    if (size.width < Breakpoints.bigScreen || size.height < 700) return 1;
    return (size.width / 1600).clamp(1.0, 2.4);
  }

  @override
  Widget build(BuildContext context) {
    final mq = MediaQuery.of(context);
    final k = factorFor(mq.size);
    if (k == 1) return child;
    return SizedBox.expand(
      child: FittedBox(
        fit: BoxFit.fill,
        alignment: Alignment.topLeft,
        child: SizedBox(
          width: mq.size.width / k,
          height: mq.size.height / k,
          child: MediaQuery(
            data: mq.copyWith(
              size: mq.size / k,
              devicePixelRatio: mq.devicePixelRatio * k,
              padding: mq.padding / k,
              viewPadding: mq.viewPadding / k,
              viewInsets: mq.viewInsets / k,
            ),
            // Télécommande de télé : les flèches passent d'un bouton à l'autre, OK valide.
            child: Shortcuts(
              shortcuts: const {
                SingleActivator(LogicalKeyboardKey.arrowUp): DirectionalFocusIntent(TraversalDirection.up),
                SingleActivator(LogicalKeyboardKey.arrowDown): DirectionalFocusIntent(TraversalDirection.down),
                SingleActivator(LogicalKeyboardKey.arrowLeft): DirectionalFocusIntent(TraversalDirection.left),
                SingleActivator(LogicalKeyboardKey.arrowRight): DirectionalFocusIntent(TraversalDirection.right),
                SingleActivator(LogicalKeyboardKey.select): ActivateIntent(),
              },
              child: child,
            ),
          ),
        ),
      ),
    );
  }
}

/// Bouton flottant (« Nouveau produit »…) en bas à droite du contenu centré, pas au bord de l'écran.
class FramedFabLocation extends FloatingActionButtonLocation {
  const FramedFabLocation(this.maxWidth);
  final double maxWidth;

  @override
  Offset getOffset(ScaffoldPrelayoutGeometry g) {
    final base = FloatingActionButtonLocation.endFloat.getOffset(g);
    final w = g.scaffoldSize.width;
    if (w <= maxWidth + 32) return base;
    final right = (w + maxWidth) / 2;
    return Offset(right - g.floatingActionButtonSize.width - 16, base.dy);
  }
}

/// Liste qui, sur grand écran, se place au milieu de la hauteur au lieu de rester collée en haut
/// (écrans de connexion). Sur téléphone, c'est une liste normale.
class CenteredScroll extends StatelessWidget {
  const CenteredScroll({super.key, required this.children});
  final List<Widget> children;

  @override
  Widget build(BuildContext context) {
    if (!isWideScreen(context)) return ListView(padding: EdgeInsets.zero, children: children);
    return LayoutBuilder(
      builder: (context, box) => SingleChildScrollView(
        child: ConstrainedBox(
          constraints: BoxConstraints(minHeight: box.maxHeight),
          child: Column(
            mainAxisAlignment: MainAxisAlignment.center,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [const SizedBox(height: 32), ...children, const SizedBox(height: 48)],
          ),
        ),
      ),
    );
  }
}
