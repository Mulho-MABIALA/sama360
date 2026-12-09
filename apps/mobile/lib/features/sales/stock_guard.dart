import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/format.dart';
import '../../core/models.dart';
import '../../core/providers.dart';
import '../../core/widgets.dart';
import 'cart.dart';
import '../../core/i18n.dart';

/// Ce qui reste à vendre d'un article : son stock moins ce qui est déjà au panier.
/// `null` quand on ne sait pas (article sans stock suivi, stock pas encore chargé ou non visible) :
/// le serveur vérifie de toute façon au moment de la vente.
double? leftToSell(WidgetRef ref, Product p) {
  if (!p.trackStock || p.isService) return null;
  final stock = ref.read(stockProvider).value;
  final item = stock?.items.where((s) => s.productId == p.id).firstOrNull;
  if (item == null) return null;
  return item.onHand - ref.read(cartProvider).quantityOf(p.id);
}

/// Pas de vente d'un article en rupture : `false` (avec un message) si ajouter [add] dépasse le stock.
bool canSell(BuildContext context, WidgetRef ref, Product p, double add) {
  final left = leftToSell(ref, p);
  if (left == null || add <= left + 1e-9) return true;
  HapticFeedback.heavyImpact();
  final inCart = ref.read(cartProvider).quantityOf(p.id) > 0;
  showInfo(
    context,
    left <= 0
        ? (inCart
              ? tr('Tout le stock de « {0} » est déjà au panier', [p.name])
              : tr('« {0} » n’est plus en stock', [p.name]))
        : tr('Plus que {0} « {1} » en stock', [qty(left), p.name]),
  );
  return false;
}
