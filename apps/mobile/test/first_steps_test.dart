import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:sama360/core/models.dart';
import 'package:sama360/features/auth/auth_controller.dart';

import 'helpers.dart';

/// Nouveau compte : connecté, nommé, mais sans entreprise.
class _NewUser extends AuthController {
  static var reloads = 0;

  @override
  Future<AuthState> build() async {
    reloads++;
    return const AuthState(
      me: Me(id: 'u9', phone: '+221770000099', fullName: 'Ibou Ndiaye', createdAt: null, businesses: []),
    );
  }
}

void main() {
  setUpAll(loadTestFonts);

  testWidgets('nouveau compte : on choisit qui on est (propriétaire, employé, découverte)', (tester) async {
    phoneSize(tester);
    final (c, repo) = await pumpSama(tester, location: '/business', auth: _NewUser.new);
    expect(find.text('Bienvenue sur XIM'), findsOneWidget);
    expect(find.byKey(const Key('businessName')), findsNothing);

    // Employé : son numéro à donner au propriétaire, puis vérifier
    await tester.tap(find.byKey(const Key('role_staff')));
    await tester.pumpAndSettle();
    expect(find.text('+221 77 000 00 99'), findsOneWidget);
    final before = _NewUser.reloads;
    await tester.tap(find.text('C’est fait, vérifier'));
    await tester.pumpAndSettle();
    expect(_NewUser.reloads, greaterThan(before));
    expect(find.textContaining('Pas encore ajouté'), findsOneWidget);
    await tester.tap(find.byKey(const Key('role_back')));
    await tester.pumpAndSettle();

    // Découverte : un espace d'essai prêt à créer
    await tester.tap(find.byKey(const Key('role_trial')));
    await tester.pumpAndSettle();
    expect(tester.widget<TextField>(find.byKey(const Key('businessName'))).controller!.text, 'Ma boutique d’essai');
    await tester.tap(find.byKey(const Key('role_back')));
    await tester.pumpAndSettle();

    // Propriétaire : le formulaire de création
    await tester.tap(find.byKey(const Key('role_owner')));
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('businessName')), findsOneWidget);
    expect(find.textContaining('Vous êtes le propriétaire'), findsOneWidget);
    expect(repo.createdBusinesses, isEmpty);
    expect(routerOf(c).state.matchedLocation, '/business');
  });

  testWidgets('ordinateur : le stock en tableau, trié d’un clic', (tester) async {
    tester.view.physicalSize = const Size(1440, 900);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await pumpSama(tester, location: '/stock');
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('stock_table')), findsOneWidget);
    double top(String id) => tester.getTopLeft(find.byKey(Key('stock_row_$id'))).dy;
    await tester.tap(find.byKey(const Key('stock_sort_stock')));
    await tester.pumpAndSettle();
    // Plus petit stock en premier
    final ids = [
      'p1',
      'p2',
      'p3',
      'p4',
      'p5',
      'p6',
    ].where((i) => find.byKey(Key('stock_row_$i')).evaluate().isNotEmpty);
    final sorted = ids.toList()..sort((a, b) => top(a).compareTo(top(b)));
    expect(sorted.take(2), ['p6', 'p3']); // Parfum : 2, Huile de coco : 3
  });

  testWidgets('écrans vides : ce que c’est et la première action', (tester) async {
    phoneSize(tester);
    final repo = FakeRepo()..noCustomers = true;
    await pumpSama(tester, location: '/customers', repo: repo);
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('customers_empty')), findsOneWidget);
    expect(find.text('Ajouter un client'), findsOneWidget);
  });
}
