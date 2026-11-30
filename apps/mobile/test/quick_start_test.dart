import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sama360/core/api/api_client.dart';
import 'package:sama360/core/api/session_store.dart';
import 'package:sama360/core/models.dart';
import 'package:sama360/core/providers.dart';
import 'package:sama360/features/auth/auth_controller.dart';
import 'package:sama360/core/splash_hold.dart';
import 'package:sama360/features/shell/shell.dart';
import 'package:sama360/router.dart';

import 'helpers.dart';

Future<ProviderContainer> _container(FakeRepo repo) async {
  final store = MemorySessionStore();
  await store.save(const Session(accessToken: 'a', refreshToken: 'r'));
  final c = ProviderContainer(
    overrides: [sessionStoreProvider.overrideWithValue(store), repoProvider.overrideWithValue(repo)],
  );
  addTearDown(c.dispose);
  return c;
}

void main() {
  test('ouverture immédiate avec le profil du téléphone, le serveur met à jour ensuite', () async {
    final repo = FakeRepo()
      ..cachedProfile = demoMe
      ..meGate = Completer<void>();
    final c = await _container(repo);
    // Le serveur ne répond pas encore : l'app est quand même ouverte
    final s = await c.read(authProvider.future).timeout(const Duration(seconds: 1));
    expect(s.signedIn, isTrue);
    expect(s.me!.fullName, demoMe.fullName);

    repo.profile = Me(
      id: demoMe.id,
      phone: demoMe.phone,
      fullName: 'Awa Diallo Ndiaye',
      createdAt: null,
      businesses: demoMe.businesses,
    );
    repo.meGate!.complete();
    await Future<void>.delayed(Duration.zero);
    await Future<void>.delayed(Duration.zero);
    expect(c.read(authProvider).value!.me!.fullName, 'Awa Diallo Ndiaye');
  });

  test('session refusée par le serveur après une ouverture rapide : déconnexion', () async {
    final repo = FakeRepo()
      ..cachedProfile = demoMe
      ..meError = const ApiException('TOKEN_INVALID', 'Session expirée', status: 401);
    final c = await _container(repo);
    expect((await c.read(authProvider.future)).signedIn, isTrue);
    await Future<void>.delayed(Duration.zero);
    await Future<void>.delayed(Duration.zero);
    expect(c.read(authProvider).value!.signedIn, isFalse);
  });

  test('premier lancement (rien sur le téléphone) : on attend le serveur comme avant', () async {
    final repo = FakeRepo();
    final c = await _container(repo);
    expect((await c.read(authProvider.future)).signedIn, isTrue);
  });

  test('écran de démarrage tenu : on y reste, l’écran demandé est gardé pour après', () {
    expect(splashRedirect(true, '/splash'), isNull);
    expect(splashRedirect(true, '/', uri: Uri.parse('/')), '/splash');
    expect(splashRedirect(true, '/sales', uri: Uri.parse('/sales/s2')), '/splash?to=%2Fsales%2Fs2');
    expect(splashRedirect(false, '/'), isNull);
  });

  testWidgets('écran de démarrage : logo et nom XIM tant qu’il est tenu, puis la connexion', (tester) async {
    phoneSize(tester);
    final (c, _) = await pumpSama(
      tester,
      auth: _SignedOut.new,
      location: '/login',
      overrides: [splashHoldProvider.overrideWith(_Hold.new)],
    );
    await tester.pump(const Duration(milliseconds: 300));
    expect(find.byType(SplashScreen), findsOneWidget);
    expect(find.text('Un seul compte. Plusieurs services.'), findsOneWidget);
    (c.read(splashHoldProvider.notifier) as _Hold).release();
    await tester.pumpAndSettle();
    expect(find.byType(SplashScreen), findsNothing);
    expect(routerOf(c).state.uri.path, '/login');
  });
}

class _Hold extends SplashHold {
  @override
  bool build() => true;
  void release() => state = false;
}

class _SignedOut extends AuthController {
  @override
  Future<AuthState> build() async => const AuthState();
}
