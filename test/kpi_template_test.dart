import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';

import 'package:hrms_app/core/session_storage.dart';
import 'package:hrms_app/data/auth_repository.dart';
import 'package:hrms_app/data/kpi_repository.dart';

KpiTemplate _template({List<KpiTemplateItem> items = const []}) =>
    KpiTemplate(
      id: 't1',
      division: 'businessDevelopment',
      divisionLabel: 'Business Development',
      name: 'KPI BD',
      active: true,
      appliedCount: 0,
      items: items,
    );

void main() {
  group('filterTemplateItemsByEntity', () {
    final items = [
      const KpiTemplateItem(
        id: '1',
        title: 'Closing Prasasti',
        kind: 'project',
        entityId: 'c1',
        entityName: 'Prasasti Selaras',
      ),
      const KpiTemplateItem(
        id: '2',
        title: 'Closing Mutiari',
        kind: 'project',
        entityId: 'c2',
        entityName: 'Mutiari Garden',
      ),
      const KpiTemplateItem(
        id: '3',
        title: 'Follow up',
        kind: 'daily_task',
      ),
    ];

    test('item umum selalu ikut', () {
      final out = filterTemplateItemsByEntity(_template(items: items), {'c1'});
      expect(out.map((e) => e.id).toList(), ['1', '3']);
    });

    test('pilih dua perusahaan sekaligus', () {
      final out = filterTemplateItemsByEntity(
        _template(items: items),
        {'c1', 'c2'},
      );
      expect(out.map((e) => e.id).toList(), ['1', '2', '3']);
    });

    test('tanpa perusahaan terpilih hanya item umum', () {
      final out = filterTemplateItemsByEntity(_template(items: items), {});
      expect(out.map((e) => e.id).toList(), ['3']);
    });
  });

  group('ApiKpiRepository template dengan perusahaan', () {
    const actor = AuthUser(
      username: 'goden',
      fullName: 'Goden',
      role: UserRole.superadmin,
    );

    test('fetchTemplates membaca entityId & entityName', () async {
      final client = MockClient((request) async {
        expect(request.method, 'GET');
        expect(request.url.path, '/kpi/templates');
        return http.Response(
          jsonEncode({
            'templates': [
              {
                'id': 't1',
                'division': 'businessDevelopment',
                'divisionLabel': 'Business Development',
                'name': 'KPI BD',
                'active': true,
                'appliedCount': 0,
                'items': [
                  {
                    'id': 'i1',
                    'title': 'Closing',
                    'kind': 'project',
                    'entityId': 'c1',
                    'entityName': 'Prasasti Selaras',
                  },
                  {
                    'id': 'i2',
                    'title': 'Follow up',
                    'kind': 'daily_task',
                    'dailyTarget': 5,
                    'entityId': null,
                    'entityName': null,
                  },
                ],
              },
            ],
          }),
          200,
        );
      });
      final repo = ApiKpiRepository(
        client: client,
        baseUrl: 'https://api.test',
        sessionStorage: MemorySessionStorage('token'),
      );
      final list = await repo.fetchTemplates(actor);
      expect(list.single.items[0].entityId, 'c1');
      expect(list.single.items[0].entityName, 'Prasasti Selaras');
      expect(list.single.items[0].isGeneral, isFalse);
      expect(list.single.items[1].isGeneral, isTrue);
    });

    test('saveTemplate mengirim entityId per item', () async {
      late http.Request captured;
      final client = MockClient((request) async {
        captured = request;
        return http.Response(
          jsonEncode({
            'id': 't1',
            'division': 'businessDevelopment',
            'divisionLabel': 'Business Development',
            'name': 'KPI BD',
            'active': true,
            'appliedCount': 0,
            'items': [],
          }),
          200,
        );
      });
      final repo = ApiKpiRepository(
        client: client,
        baseUrl: 'https://api.test',
        sessionStorage: MemorySessionStorage('token'),
      );
      await repo.saveTemplate(
        actor: actor,
        division: 'businessDevelopment',
        name: 'KPI BD',
        active: true,
        items: const [
          KpiTemplateItemDraft(
            title: 'Closing',
            kind: 'project',
            entityId: 'c1',
          ),
          KpiTemplateItemDraft(
            title: 'Follow up',
            kind: 'daily_task',
            dailyTarget: 5,
          ),
        ],
      );
      expect(captured.method, 'POST');
      expect(captured.url.path, '/kpi/templates');
      final body = jsonDecode(captured.body) as Map<String, dynamic>;
      final items = body['items'] as List;
      expect((items[0] as Map)['entityId'], 'c1');
      expect((items[1] as Map)['entityId'], isNull);
    });

    test('applyTemplate mengirim karyawan & perusahaan terpilih', () async {
      late http.Request captured;
      final client = MockClient((request) async {
        captured = request;
        return http.Response(jsonEncode({'applied': 4, 'skipped': 1}), 200);
      });
      final repo = ApiKpiRepository(
        client: client,
        baseUrl: 'https://api.test',
        sessionStorage: MemorySessionStorage('token'),
      );
      final res = await repo.applyTemplate(
        actor: actor,
        id: 't1',
        usernames: ['budi', 'sari'],
        entityIds: ['c1'],
      );
      expect(res.applied, 4);
      expect(res.skipped, 1);
      expect(captured.method, 'POST');
      expect(captured.url.path, '/kpi/templates/t1/apply');
      expect(jsonDecode(captured.body), {
        'usernames': ['budi', 'sari'],
        'entityIds': ['c1'],
      });
    });
  });
}
