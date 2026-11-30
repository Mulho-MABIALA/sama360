import 'dart:convert';

import 'package:uuid/uuid.dart';

/// Clé d'idempotence d'un formulaire : la même tant qu'on renvoie les mêmes valeurs
/// (réponse perdue, nouvel appui sur « Enregistrer »), une autre si l'on corrige le montant.
/// Le serveur ne fait donc l'opération qu'une fois, sans bloquer une correction.
class OpKey {
  OpKey();
  final String _base = const Uuid().v7();

  String of(Object? values) => '$_base-${jsonEncode(values).hashCode.toRadixString(36)}';
}
