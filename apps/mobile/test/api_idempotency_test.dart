import 'dart:convert';
import 'dart:typed_data';

import 'package:dio/dio.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sama360/core/api/api_client.dart';
import 'package:sama360/core/api/session_store.dart';
import 'package:sama360/core/op_key.dart';

/// Serveur factice qui note les en-têtes reçus.
class _Recorder implements HttpClientAdapter {
  final headers = <Map<String, dynamic>>[];

  @override
  Future<ResponseBody> fetch(RequestOptions o, Stream<Uint8List>? body, Future<void>? cancel) async {
    headers.add(Map.of(o.headers));
    return ResponseBody.fromString(
      jsonEncode({'ok': true}),
      200,
      headers: {
        Headers.contentTypeHeader: ['application/json'],
      },
    );
  }

  @override
  void close({bool force = false}) {}
}

void main() {
  test('en-tête Idempotency-Key envoyé seulement quand une clé est donnée', () async {
    final rec = _Recorder();
    final client = ApiClient(
      baseUrl: 'http://api.test',
      store: MemorySessionStore(),
      dio: Dio(BaseOptions(baseUrl: 'http://api.test'))..httpClientAdapter = rec,
    );
    await client.post<Map<String, dynamic>>('/v1/sales/expenses', data: {'amount': 1}, key: 'k-1');
    await client.post<Map<String, dynamic>>('/v1/sales/expenses', data: {'amount': 1});
    expect(rec.headers[0]['Idempotency-Key'], 'k-1');
    expect(rec.headers[1].containsKey('Idempotency-Key'), isFalse);
  });

  test('clé de formulaire : stable pour les mêmes valeurs, change si on les corrige', () {
    final op = OpKey();
    expect(op.of([2000, 'cash']), op.of([2000, 'cash']));
    expect(op.of([2000, 'cash']), isNot(op.of([2500, 'cash'])));
    expect(OpKey().of([2000]), isNot(op.of([2000])));
    expect(op.of([2000]).length, lessThan(100));
  });
}
