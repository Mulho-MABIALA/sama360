import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sama360/core/api/api_client.dart';
import 'package:sama360/core/api/session_store.dart';
import 'package:sama360/core/models.dart';
import 'package:sama360/core/providers.dart';
import 'package:sama360/features/auth/auth_controller.dart';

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
}
