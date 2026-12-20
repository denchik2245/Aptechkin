import 'dart:convert';

import 'package:aptechka/features/accounts/data/account_api.dart';
import 'package:aptechka/features/accounts/data/session_store.dart';
import 'package:aptechka/features/inventory/presentation/widgets/leaflet_card.dart';
import 'package:aptechka/features/medicines/domain/medicine.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';

void main() {
  for (final (kind, response, expected) in [
    (
      'pdf',
      '{"instruction":"Исходный текст","points":[{"title":"Связь с едой","text":"Текст первого пункта"},{"title":"Длительность","text":"Текст второго пункта"}]}',
      'Текст первого пункта',
    ),
    (
      'manufacturer',
      '{"page":8,"description":"Summary","steps":["One","Two"]}',
      'Источник · инструкция производителя',
    ),
    (
      'external',
      '{"instruction":"Фрагмент справочника","officialSource":"https://grls.minzdrav.gov.ru/doc.pdf"}',
      'Источник · Apteka.ru',
    ),
    ('registry', '{}', 'Источник · карточка ГРЛС'),
    ('pdf', '{}', 'Источник · инструкция ГРЛС'),
    ('pdf', '{"description":"Summary","steps":[]}', 'Способ применения и дозы'),
  ]) {
    testWidgets('По кнопке без заметок и остатков — $expected', (tester) async {
      var count = 0;
      LeafletResult? received;
      final api = AccountApi(
        baseUri: Uri.parse('https://example.test/api/'),
        cookieSession: false,
        sessions: MemorySessionStore(),
        client: MockClient((request) async {
          count++;
          expect(request.url.path, '/api/account/leaflet');
          expect(
            (jsonDecode(request.body) as Map).keys,
            unorderedEquals([
              'gtin',
              'name',
              'form',
              'dosage',
              'registrationId',
            ]),
          );
          return http.Response(
            jsonEncode({
              'source': kind == 'external'
                  ? 'https://apteka.ru/product/test/'
                  : 'https://example.test/doc.pdf',
              'kind': kind,
              ...jsonDecode(response) as Map,
            }),
            200,
            headers: {'content-type': 'application/json; charset=utf-8'},
          );
        }),
      );
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: SingleChildScrollView(
              child: LeafletCard(
                api: api,
                onResult: (value) => received = value,
                medicine: const Medicine(
                  id: 'private',
                  name: 'Drug',
                  form: 'form',
                  dosage: 'dose',
                  quantity: 1,
                  unit: 'unit',
                  location: 'home',
                  notes: 'secret',
                  gtin: '123',
                ),
              ),
            ),
          ),
        ),
      );
      expect(count, 0);
      await tester.tap(find.text('Получить краткую инструкцию'));
      await tester.pumpAndSettle();
      expect(count, 1);
      expect(find.textContaining('Summary'), findsNothing);
      expect(received?.description, jsonDecode(response)['description']);
      expect(find.textContaining('Источник ·'), findsOneWidget);
      expect(find.textContaining(expected), findsOneWidget);
      if (response.contains('points')) {
        expect(find.text('1'), findsOneWidget);
        expect(find.text('2'), findsOneWidget);
        expect(find.text('3'), findsNothing);
        expect(find.text('Исходный текст'), findsNothing);
        expect(find.textContaining('проконсультируйтесь'), findsOneWidget);
        await tester.tap(find.text('Показать исходный текст'));
        await tester.pumpAndSettle();
        expect(find.text('Исходный текст'), findsOneWidget);
      }
      if (kind == 'external') {
        expect(find.textContaining('Сторонний источник'), findsOneWidget);
        expect(find.textContaining('Фрагмент справочника'), findsOneWidget);
        expect(find.text('Открыть официальный источник'), findsOneWidget);
      } else {
        expect(find.text('Официальный источник'), findsOneWidget);
      }
      if (kind != 'manufacturer') {
        expect(find.textContaining('стр. 8'), findsNothing);
      }
    });
  }
}
