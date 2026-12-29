import 'dart:convert';

import 'package:postgres/postgres.dart';
import 'package:shelf/shelf.dart';
import 'package:shelf_router/shelf_router.dart';

import 'authz.dart';
import 'config.dart';
import 'dates.dart';
import 'db.dart';

Response json(Object body, {int status = 200}) => Response(status, body: jsonEncode(body), headers: {'content-type': 'application/json'});

Future<Map<String, dynamic>> readJson(Request req) async {
  try { return jsonDecode(await req.readAsString()) as Map<String, dynamic>; } catch (_) { return {}; }
}

class _Http implements Exception {
  const _Http(this.status, this.message);
  final int status; final String message;
}

bool _isSuperAdmin(Map<String, dynamic> u) => u['role'] == 'superadmin';
bool _canViewTeam(Map<String, dynamic> u) => u['role'] == 'superadmin' || u['role'] == 'bod' || u['role'] == 'manager';

DateTime _monthStart(String ym) {
  final parts = ym.split('-');
  if (parts.length != 2) {
    final now = DateTime.now();
    return DateTime(now.year, now.month, 1);
  }
  final y = int.tryParse(parts[0]) ?? DateTime.now().year;
  final m = int.tryParse(parts[1]) ?? DateTime.now().month;
  return DateTime(y, m, 1);
}

String _ym(DateTime d) => '${d.year.toString().padLeft(4, '0')}-${d.month.toString().padLeft(2, '0')}';
double? _num(dynamic v) {
  if (v == null) return null;
  if (v is num) return v.toDouble();
  return double.tryParse(v.toString());
}

Map<String, dynamic> _entryJson(Map<String, dynamic> r) => {
  'id': (r['id'] as Object).toString(),
  'assignmentId': (r['assignment_id'] as Object).toString(),
  'periodMonth': _ym(r['period_month'] as DateTime),
  'projectName': r['project_name'] ?? '',
  'amount': (r['amount'] as num?)?.toInt() ?? 0,
  'clientName': r['client_name'] ?? '',
  'note': r['note'] ?? '',
  'percentValue': _num(r['percent_value']),
  'entryDate': r['entry_date'] == null ? null : (r['entry_date'] as DateTime).toIso8601String().substring(0, 10),
  'targetValue': _num(r['target_value']),
  'actualValue': _num(r['actual_value']),
  'isDone': r['is_done'] == true,
  'createdBy': r['created_by'],
  'createdAt': isoUtc(r['created_at'] as DateTime),
};

Router kpiRouter(Db db, Config cfg) {
  final r = Router();

  Future<Map<String, dynamic>> me(Request req) async {
    final u = await authedUser(req, db, cfg);
    if (u == null) throw const _Http(401, 'Sesi berakhir. Silakan masuk kembali.');
    return u;
  }

  Future<List<Map<String, dynamic>>> _assignmentsWithEntries(TxSession tx, String username, DateTime monthStart) async {
    final as = await tx.execute(Sql.named('''
      SELECT a.id, a.username, a.title, a.kind, a.created_by, a.created_at, a.daily_target,
             a.entity_id, a.template_id, en.name AS entity_name, u.full_name
      FROM kpi_assignments a
      JOIN users u ON u.username = a.username
      LEFT JOIN kpi_companies en ON en.id = a.entity_id
      WHERE a.username = @u
      ORDER BY a.created_at ASC
    '''), parameters: {'u': username});
    final out = <Map<String, dynamic>>[];
    for (final row in as) {
      final a = row.toColumnMap().map((k, v) => MapEntry(k.toString(), v));
      final aid = (a['id'] as Object).toString();
      final es = await tx.execute(Sql.named('''
        SELECT * FROM kpi_entries
        WHERE assignment_id = @id::uuid AND period_month = @m::date
        ORDER BY COALESCE(entry_date, period_month) ASC, created_at ASC
      '''), parameters: {'id': aid, 'm': monthStart.toIso8601String().substring(0, 10)});
      final entries = [for (final e in es) _entryJson(e.toColumnMap().map((k, v) => MapEntry(k.toString(), v)))];
      out.add({
        'id': aid,
        'username': a['username'],
        'fullName': a['full_name'],
        'title': a['title'],
        'kind': a['kind'],
        'dailyTarget': _num(a['daily_target']),
        'entityId': a['entity_id'] == null ? null : a['entity_id'].toString(),
        'entityName': a['entity_name'],
        'templateId': a['template_id'] == null ? null : a['template_id'].toString(),
        'createdBy': a['created_by'],
        'createdAt': isoUtc(a['created_at'] as DateTime),
        'entries': entries,
      });
    }
    return out;
  }

  Map<String, dynamic> templateItemJson(Map<String, dynamic> m) => {
    'id': (m['id'] as Object).toString(),
    'title': m['title'],
    'kind': m['kind'],
    'dailyTarget': _num(m['daily_target']),
    'entityId': m['entity_id'] == null ? null : m['entity_id'].toString(),
    'entityName': m['entity_name'],
    'sortOrder': (m['sort_order'] as num?)?.toInt() ?? 0,
  };

  Future<Map<String, dynamic>> loadTemplate(String id) async {
    final rs = await db.pool.execute(Sql.named('''
      SELECT t.id, t.division, t.name, t.active, t.created_by, t.created_at,
             d.label AS division_label
      FROM kpi_templates t
      LEFT JOIN divisions d ON d.code = t.division
      WHERE t.id = @id::uuid
    '''), parameters: {'id': id});
    if (rs.isEmpty) throw const _Http(404, 'Template tidak ditemukan.');
    final t = rs.first.toColumnMap().map((k, v) => MapEntry(k.toString(), v));
    final items = await db.pool.execute(Sql.named('''
      SELECT i.id, i.title, i.kind, i.daily_target, i.sort_order,
             i.entity_id, c.name AS entity_name
      FROM kpi_template_items i
      LEFT JOIN kpi_companies c ON c.id = i.entity_id
      WHERE i.template_id = @id::uuid
      ORDER BY i.sort_order ASC, i.created_at ASC
    '''), parameters: {'id': id});
    final applied = await db.pool.execute(Sql.named(
      'SELECT COUNT(*)::int AS c FROM kpi_assignments WHERE template_id = @id::uuid'),
      parameters: {'id': id});
    return {
      'id': (t['id'] as Object).toString(),
      'division': t['division'],
      'divisionLabel': t['division_label'] ?? t['division'],
      'name': t['name'],
      'active': t['active'] == true,
      'createdBy': t['created_by'],
      'createdAt': isoUtc(t['created_at'] as DateTime),
      'appliedCount': (applied.first.toColumnMap()['c'] as num?)?.toInt() ?? 0,
      'items': [
        for (final row in items)
          templateItemJson(row.toColumnMap().map((k, v) => MapEntry(k.toString(), v))),
      ],
    };
  }

  Future<Map<String, dynamic>> saveTemplate(
    Map<String, dynamic> actor,
    Map<String, dynamic> body,
    String? id,
  ) async {
    final division = (body['division'] as String? ?? '').trim();
    final name = (body['name'] as String? ?? '').trim();
    final active = body['active'] is bool ? body['active'] as bool : true;
    final rawItems = body['items'];
    if (division.isEmpty) throw const _Http(400, 'Divisi wajib dipilih.');
    if (name.length < 2 || name.length > 80) {
      throw const _Http(400, 'Nama template 2-80 karakter.');
    }
    if (rawItems is! List || rawItems.isEmpty) {
      throw const _Http(400, 'Minimal satu indikator.');
    }
    if (rawItems.length > 15) {
      throw const _Http(400, 'Maksimal 15 indikator per template.');
    }
    final div = await db.pool.execute(Sql.named(
      'SELECT code FROM divisions WHERE code=@c'),
      parameters: {'c': division});
    if (div.isEmpty) throw const _Http(404, 'Divisi tidak ditemukan.');

    const allowed = {'project', 'client', 'percent_admin', 'note', 'daily_task', 'monthly_target'};
    final uuidRe = RegExp(r'^[0-9a-fA-F]{8}-[0-9a-fA-F]{4}-[0-9a-fA-F]{4}-[0-9a-fA-F]{4}-[0-9a-fA-F]{12}$');
    final items = <Map<String, dynamic>>[];
    for (final raw in rawItems) {
      if (raw is! Map) throw const _Http(400, 'Data indikator tidak valid.');
      final title = (raw['title'] as String? ?? '').trim();
      final kind = (raw['kind'] as String? ?? '').trim();
      final dailyTarget = raw['dailyTarget'] == null
          ? null
          : double.tryParse('${raw['dailyTarget']}');
      final entityId = (raw['entityId'] ?? '').toString().trim();
      if (title.isEmpty || !allowed.contains(kind)) {
        throw const _Http(400, 'Nama & tipe indikator wajib diisi.');
      }
      if (dailyTarget != null && dailyTarget < 0) {
        throw const _Http(400, 'Target harian tidak valid.');
      }
      if (entityId.isNotEmpty) {
        if (!uuidRe.hasMatch(entityId)) {
          throw const _Http(400, 'Perusahaan tidak valid.');
        }
        final ent = await db.pool.execute(
          Sql.named('SELECT id FROM kpi_companies WHERE id=@e::uuid'),
          parameters: {'e': entityId},
        );
        if (ent.isEmpty) {
          throw const _Http(404, 'Perusahaan tidak ditemukan.');
        }
      }
      items.add({
        'title': title,
        'kind': kind,
        'dailyTarget': kind == 'daily_task' ? dailyTarget : null,
        'entityId': entityId.isEmpty ? null : entityId,
      });
    }

    final templateId = await db.pool.runTx((tx) async {
      String tid;
      if (id == null) {
        final rs = await tx.execute(Sql.named('''
          INSERT INTO kpi_templates(division, name, active, created_by)
          VALUES (@d, @n, @a, @by)
          RETURNING id
        '''), parameters: {
          'd': division,
          'n': name,
          'a': active,
          'by': actor['username'],
        });
        tid = rs.first[0].toString();
      } else {
        final rs = await tx.execute(Sql.named('''
          UPDATE kpi_templates SET division=@d, name=@n, active=@a
          WHERE id=@id::uuid RETURNING id
        '''), parameters: {'id': id, 'd': division, 'n': name, 'a': active});
        if (rs.isEmpty) throw const _Http(404, 'Template tidak ditemukan.');
        tid = id;
        await tx.execute(Sql.named(
          'DELETE FROM kpi_template_items WHERE template_id=@id::uuid'),
          parameters: {'id': tid});
      }
      for (var i = 0; i < items.length; i++) {
        final it = items[i];
        await tx.execute(Sql.named('''
          INSERT INTO kpi_template_items(template_id, title, kind, daily_target,
            sort_order, entity_id)
          VALUES (@t::uuid, @title, @kind, @dt, @so, @eid::uuid)
        '''), parameters: {
          't': tid,
          'title': it['title'],
          'kind': it['kind'],
          'dt': it['dailyTarget'],
          'so': i,
          'eid': it['entityId'],
        });
      }
      return tid;
    });
    return loadTemplate(templateId);
  }

  r.get('/kpi/templates', (Request req) async {
    try {
      final u = await me(req);
      if (!_canViewTeam(u)) return json({'error': 'Akses ditolak.'}, status: 403);
      final ids = await db.pool.execute(Sql.named(
        'SELECT id FROM kpi_templates ORDER BY created_at ASC'));
      final templates = <Map<String, dynamic>>[];
      for (final row in ids) {
        templates.add(await loadTemplate(row[0].toString()));
      }
      return json({'templates': templates});
    } on _Http catch (e) {
      return json({'error': e.message}, status: e.status);
    }
  });

  r.post('/kpi/templates', (Request req) async {
    try {
      final u = await me(req);
      if (!_isSuperAdmin(u)) return json({'error': 'Akses ditolak.'}, status: 403);
      final body = await readJson(req);
      return json(await saveTemplate(u, body, null));
    } on _Http catch (e) {
      return json({'error': e.message}, status: e.status);
    }
  });

  r.put('/kpi/templates/<id>', (Request req, String id) async {
    try {
      final u = await me(req);
      if (!_isSuperAdmin(u)) return json({'error': 'Akses ditolak.'}, status: 403);
      final body = await readJson(req);
      return json(await saveTemplate(u, body, id));
    } on _Http catch (e) {
      return json({'error': e.message}, status: e.status);
    }
  });

  r.delete('/kpi/templates/<id>', (Request req, String id) async {
    try {
      final u = await me(req);
      if (!_isSuperAdmin(u)) return json({'error': 'Akses ditolak.'}, status: 403);
      final rs = await db.pool.execute(Sql.named(
        'DELETE FROM kpi_templates WHERE id=@id::uuid RETURNING id'),
        parameters: {'id': id});
      if (rs.isEmpty) return json({'error': 'Template tidak ditemukan.'}, status: 404);
      return json({'ok': true});
    } on _Http catch (e) {
      return json({'error': e.message}, status: e.status);
    }
  });

  r.post('/kpi/templates/<id>/apply', (Request req, String id) async {
    try {
      final u = await me(req);
      if (!_isSuperAdmin(u)) return json({'error': 'Akses ditolak.'}, status: 403);
      final body = await readJson(req);
      final tplRs = await db.pool.execute(Sql.named(
        'SELECT id, division FROM kpi_templates WHERE id=@id::uuid'),
        parameters: {'id': id});
      if (tplRs.isEmpty) return json({'error': 'Template tidak ditemukan.'}, status: 404);
      final division = (tplRs.first.toColumnMap()['division'] ?? '').toString();

      // Filter perusahaan: kosong = semua item; bila diisi, hanya item untuk
      // perusahaan terpilih + item umum (entity_id NULL).
      final selectedEntityIds = <String>{};
      final rawEntityIds = body['entityIds'];
      if (rawEntityIds is List) {
        for (final e in rawEntityIds) {
          final v = e.toString().trim();
          if (v.isNotEmpty) selectedEntityIds.add(v);
        }
      }
      final itemRows = await db.pool.execute(Sql.named('''
        SELECT title, kind, daily_target, entity_id FROM kpi_template_items
        WHERE template_id = @id::uuid
        ORDER BY sort_order ASC, created_at ASC
      '''), parameters: {'id': id});
      if (itemRows.isEmpty) return json({'error': 'Template belum punya indikator.'}, status: 400);
      final items = <Map<String, dynamic>>[];
      for (final row in itemRows) {
        final m = row.toColumnMap().map((k, v) => MapEntry(k.toString(), v));
        final eid = m['entity_id'] == null ? null : m['entity_id'].toString();
        if (selectedEntityIds.isNotEmpty &&
            eid != null &&
            !selectedEntityIds.contains(eid)) {
          continue;
        }
        items.add({
          'title': (m['title'] ?? '').toString(),
          'kind': (m['kind'] ?? '').toString(),
          'daily_target': m['daily_target'],
          'entity_id': eid,
        });
      }
      if (items.isEmpty) {
        return json({'error': 'Tidak ada indikator untuk perusahaan yang dipilih.'}, status: 400);
      }

      // Pilih karyawan: `usernames` (baru) atau `username` (lama); kosong =
      // semua karyawan aktif di divisi template.
      final requested = <String>[];
      final rawUsernames = body['usernames'];
      if (rawUsernames is List) {
        for (final raw in rawUsernames) {
          final v = raw.toString().trim().toLowerCase();
          if (v.isNotEmpty && !requested.contains(v)) requested.add(v);
        }
      }
      final legacyUsername = (body['username'] as String? ?? '').trim().toLowerCase();
      if (legacyUsername.isNotEmpty && !requested.contains(legacyUsername)) {
        requested.add(legacyUsername);
      }

      List<String> targetUsernames;
      if (requested.isNotEmpty) {
        final activeRows = await db.pool.execute(Sql.named(
          'SELECT username FROM users WHERE active=true'));
        final byLower = <String, String>{};
        for (final row in activeRows) {
          final name = (row.toColumnMap()['username'] as Object).toString();
          byLower[name.toLowerCase()] = name;
        }
        final missing = [for (final name in requested) if (!byLower.containsKey(name)) name];
        if (missing.isNotEmpty) {
          return json({'error': 'Karyawan tidak ditemukan atau nonaktif: ${missing.join(', ')}.'}, status: 404);
        }
        targetUsernames = [for (final name in requested) byLower[name]!];
      } else {
        final divRows = await db.pool.execute(Sql.named(
          'SELECT username FROM users WHERE division=@d AND active=true ORDER BY full_name ASC'),
          parameters: {'d': division});
        targetUsernames = [
          for (final row in divRows)
            (row.toColumnMap()['username'] as Object).toString(),
        ];
        if (targetUsernames.isEmpty) {
          return json({'error': 'Tidak ada karyawan aktif di divisi ini.'}, status: 404);
        }
      }

      var applied = 0;
      var skipped = 0;
      for (final username in targetUsernames) {
        for (final it in items) {
          final title = (it['title'] ?? '').toString();
          final kind = (it['kind'] ?? '').toString();
          final entityId = it['entity_id'] as String?;
          final dup = await db.pool.execute(Sql.named('''
            SELECT id FROM kpi_assignments
            WHERE username=@u AND kind=@k AND lower(btrim(title))=lower(@t)
              AND (entity_id IS NOT DISTINCT FROM @eid::uuid)
            LIMIT 1
          '''), parameters: {
            'u': username,
            'k': kind,
            't': title.trim().toLowerCase(),
            'eid': entityId,
          });
          if (dup.isNotEmpty) {
            skipped++;
            continue;
          }
          await db.pool.execute(Sql.named('''
            INSERT INTO kpi_assignments(username, title, kind, created_by,
              daily_target, template_id, entity_id)
            VALUES (@u, @t, @k, @by, @dt, @tid::uuid, @eid::uuid)
          '''), parameters: {
            'u': username,
            't': title,
            'k': kind,
            'by': u['username'],
            'dt': kind == 'daily_task' ? _num(it['daily_target']) : null,
            'tid': id,
            'eid': entityId,
          });
          applied++;
        }
      }
      return json({'applied': applied, 'skipped': skipped});
    } on _Http catch (e) {
      return json({'error': e.message}, status: e.status);
    }
  });

  r.post('/kpi/templates/<id>/unapply', (Request req, String id) async {
    try {
      final u = await me(req);
      if (!_isSuperAdmin(u)) return json({'error': 'Akses ditolak.'}, status: 403);
      final rs = await db.pool.execute(Sql.named(
        'DELETE FROM kpi_assignments WHERE template_id=@id::uuid RETURNING id'),
        parameters: {'id': id});
      return json({'removed': rs.length});
    } on _Http catch (e) {
      return json({'error': e.message}, status: e.status);
    }
  });

  Map<String, dynamic> companyJson(Map<String, dynamic> r) => {
    'id': (r['id'] as Object).toString(),
    'name': r['name'],
    'active': r['active'] == true,
  };

  r.get('/kpi/companies', (Request req) async {
    try {
      await me(req);
      final rs = await db.pool.execute(Sql.named(
        'SELECT id, name, active FROM kpi_companies ORDER BY name ASC'));
      return json({
        'companies': [
          for (final row in rs)
            companyJson(row.toColumnMap().map((k, v) => MapEntry(k.toString(), v))),
        ],
      });
    } on _Http catch (e) {
      return json({'error': e.message}, status: e.status);
    }
  });

  r.post('/kpi/companies', (Request req) async {
    try {
      final u = await me(req);
      if (!_isSuperAdmin(u)) return json({'error': 'Akses ditolak.'}, status: 403);
      final body = await readJson(req);
      final name = (body['name'] as String? ?? '').trim();
      if (name.length < 2 || name.length > 80) {
        return json({'error': 'Nama perusahaan 2-80 karakter.'}, status: 400);
      }
      final dup = await db.pool.execute(Sql.named(
        'SELECT id FROM kpi_companies WHERE lower(btrim(name)) = lower(@n)'),
        parameters: {'n': name});
      if (dup.isNotEmpty) {
        return json({'error': 'Nama perusahaan sudah ada.'}, status: 409);
      }
      final rs = await db.pool.execute(Sql.named('''
        INSERT INTO kpi_companies(name) VALUES (@n)
        RETURNING id, name, active
      '''), parameters: {'n': name});
      final a = rs.first.toColumnMap().map((k, v) => MapEntry(k.toString(), v));
      return json(companyJson(a));
    } on _Http catch (e) {
      return json({'error': e.message}, status: e.status);
    }
  });

  r.put('/kpi/companies/<id>', (Request req, String id) async {
    try {
      final u = await me(req);
      if (!_isSuperAdmin(u)) return json({'error': 'Akses ditolak.'}, status: 403);
      final body = await readJson(req);
      final name = (body['name'] as String? ?? '').trim();
      final active = body['active'] is bool ? body['active'] as bool : true;
      if (name.length < 2 || name.length > 80) {
        return json({'error': 'Nama perusahaan 2-80 karakter.'}, status: 400);
      }
      final dup = await db.pool.execute(Sql.named(
        'SELECT id FROM kpi_companies WHERE lower(btrim(name)) = lower(@n) AND id <> @id::uuid'),
        parameters: {'n': name, 'id': id});
      if (dup.isNotEmpty) {
        return json({'error': 'Nama perusahaan sudah ada.'}, status: 409);
      }
      final rs = await db.pool.execute(Sql.named('''
        UPDATE kpi_companies SET name = @n, active = @a
        WHERE id = @id::uuid
        RETURNING id, name, active
      '''), parameters: {'id': id, 'n': name, 'a': active});
      if (rs.isEmpty) return json({'error': 'Perusahaan tidak ditemukan.'}, status: 404);
      final a = rs.first.toColumnMap().map((k, v) => MapEntry(k.toString(), v));
      return json(companyJson(a));
    } on _Http catch (e) {
      return json({'error': e.message}, status: e.status);
    }
  });

  r.delete('/kpi/companies/<id>', (Request req, String id) async {
    try {
      final u = await me(req);
      if (!_isSuperAdmin(u)) return json({'error': 'Akses ditolak.'}, status: 403);
      final rs = await db.pool.execute(Sql.named(
        'DELETE FROM kpi_companies WHERE id=@id::uuid RETURNING id'),
        parameters: {'id': id});
      if (rs.isEmpty) return json({'error': 'Perusahaan tidak ditemukan.'}, status: 404);
      return json({'ok': true});
    } on _Http catch (e) {
      return json({'error': e.message}, status: e.status);
    }
  });

  Map<String, dynamic> holidayJson(Map<String, dynamic> r) => {
    'date': (r['date'] as DateTime).toIso8601String().substring(0, 10),
    'name': (r['name'] ?? '').toString(),
  };

  r.get('/kpi/holidays', (Request req) async {
    try {
      await me(req);
      final year =
          int.tryParse((req.url.queryParameters['year'] ?? '').trim());
      final rs = year == null
          ? await db.pool.execute(Sql.named(
              'SELECT date, name FROM holidays ORDER BY date ASC'))
          : await db.pool.execute(Sql.named('''
              SELECT date, name FROM holidays
              WHERE EXTRACT(YEAR FROM date) = @y::int
              ORDER BY date ASC
            '''), parameters: {'y': year});
      return json({
        'holidays': [
          for (final row in rs)
            holidayJson(
                row.toColumnMap().map((k, v) => MapEntry(k.toString(), v))),
        ],
      });
    } on _Http catch (e) {
      return json({'error': e.message}, status: e.status);
    }
  });

  r.post('/kpi/holidays', (Request req) async {
    try {
      final u = await me(req);
      if (!_isSuperAdmin(u)) {
        return json({'error': 'Akses ditolak.'}, status: 403);
      }
      final body = await readJson(req);
      final dateStr = (body['date'] as String? ?? '').trim();
      final name = (body['name'] as String? ?? '').trim();
      final d = DateTime.tryParse(dateStr);
      if (d == null) return json({'error': 'Tanggal tidak valid.'}, status: 400);
      if (name.isEmpty) {
        return json({'error': 'Nama hari libur wajib diisi.'}, status: 400);
      }
      if (name.length > 120) {
        return json({'error': 'Nama hari libur maksimal 120 karakter.'},
            status: 400);
      }
      final iso =
          '${d.year.toString().padLeft(4, '0')}-${d.month.toString().padLeft(2, '0')}-${d.day.toString().padLeft(2, '0')}';
      final rs = await db.pool.execute(Sql.named('''
        INSERT INTO holidays(date, name) VALUES(@d::date, @n)
        ON CONFLICT (date) DO UPDATE SET name = EXCLUDED.name
        RETURNING date, name
      '''), parameters: {'d': iso, 'n': name});
      return json(holidayJson(
          rs.first.toColumnMap().map((k, v) => MapEntry(k.toString(), v))));
    } on _Http catch (e) {
      return json({'error': e.message}, status: e.status);
    }
  });

  r.delete('/kpi/holidays/<date>', (Request req, String date) async {
    try {
      final u = await me(req);
      if (!_isSuperAdmin(u)) {
        return json({'error': 'Akses ditolak.'}, status: 403);
      }
      final d = DateTime.tryParse(date);
      if (d == null) return json({'error': 'Tanggal tidak valid.'}, status: 400);
      final iso =
          '${d.year.toString().padLeft(4, '0')}-${d.month.toString().padLeft(2, '0')}-${d.day.toString().padLeft(2, '0')}';
      final rs = await db.pool.execute(Sql.named(
          'DELETE FROM holidays WHERE date = @d::date RETURNING date'),
          parameters: {'d': iso});
      if (rs.isEmpty) {
        return json({'error': 'Hari libur tidak ditemukan.'}, status: 404);
      }
      return json({'ok': true});
    } on _Http catch (e) {
      return json({'error': e.message}, status: e.status);
    }
  });

  r.get('/kpi/daily-status', (Request req) async {
    try {
      final u = await me(req);
      if (!_canViewTeam(u)) return json({'error': 'Akses ditolak.'}, status: 403);
      final dateStr = (req.url.queryParameters['date'] ?? '').trim();
      final d = dateStr.isEmpty ? DateTime.now() : (DateTime.tryParse(dateStr) ?? DateTime.now());
      final dateIso = '${d.year.toString().padLeft(4, '0')}-${d.month.toString().padLeft(2, '0')}-${d.day.toString().padLeft(2, '0')}';
      final rows = await db.pool.execute(Sql.named('''
        SELECT u.username, u.full_name,
               COUNT(DISTINCT a.id) AS total,
               COUNT(DISTINCT CASE WHEN e.id IS NOT NULL THEN a.id END) AS filled
        FROM users u
        JOIN kpi_assignments a ON a.username = u.username AND a.kind = 'daily_task'
        LEFT JOIN kpi_entries e ON e.assignment_id = a.id AND e.entry_date = @d::date
        WHERE u.active = true
        GROUP BY u.username, u.full_name
        ORDER BY u.full_name ASC
      '''), parameters: {'d': dateIso});
      return json({
        'date': dateIso,
        'items': [
          for (final row in rows)
            {
              'username': row.toColumnMap()['username'],
              'fullName': row.toColumnMap()['full_name'],
              'total': (row.toColumnMap()['total'] as num?)?.toInt() ?? 0,
              'filled': (row.toColumnMap()['filled'] as num?)?.toInt() ?? 0,
            }
        ],
      });
    } on _Http catch (e) {
      return json({'error': e.message}, status: e.status);
    }
  });

  r.get('/kpi/mine', (Request req) async {
    try {
      final u = await me(req);
      final month = _monthStart((req.url.queryParameters['month'] ?? '').trim());
      final data = await db.pool.runTx((tx) => _assignmentsWithEntries(tx, (u['username'] ?? '').toString(), month));
      return json({'month': _ym(month), 'assignments': data});
    } on _Http catch (e) {
      return json({'error': e.message}, status: e.status);
    }
  });

  r.get('/kpi', (Request req) async {
    try {
      final u = await me(req);
      if (!_canViewTeam(u)) return json({'error': 'Akses ditolak.'}, status: 403);
      final username = (req.url.queryParameters['username'] ?? '').trim();
      if (username.isEmpty) return json({'error': 'Username wajib diisi.'}, status: 400);
      final month = _monthStart((req.url.queryParameters['month'] ?? '').trim());
      final data = await db.pool.runTx((tx) => _assignmentsWithEntries(tx, username, month));
      return json({'month': _ym(month), 'assignments': data});
    } on _Http catch (e) {
      return json({'error': e.message}, status: e.status);
    }
  });

  // Rekap KPI semua karyawan aktif untuk management.
  r.get('/kpi/overview', (Request req) async {
    try {
      final u = await me(req);
      if (!_canViewTeam(u)) return json({'error': 'Akses ditolak.'}, status: 403);
      final month = _monthStart((req.url.queryParameters['month'] ?? '').trim());
      final emps = await db.pool.execute(Sql.named('''
        SELECT u.username, u.full_name, u.division, u.position, d.label AS division_label
        FROM users u
        LEFT JOIN divisions d ON d.code = u.division
        WHERE u.active = true
        ORDER BY u.full_name ASC
      '''));
      final out = await db.pool.runTx((tx) async {
        final list = <Map<String, dynamic>>[];
        for (final row in emps) {
          final m = row.toColumnMap().map((k, v) => MapEntry(k.toString(), v));
          final username = (m['username'] ?? '').toString();
          final assignments = await _assignmentsWithEntries(tx, username, month);
          list.add({
            'username': username,
            'fullName': m['full_name'],
            'division': m['division'],
            'divisionLabel': m['division_label'] ?? m['division'],
            'position': m['position'] ?? '',
            'assignments': assignments,
          });
        }
        return list;
      });
      return json({'month': _ym(month), 'employees': out});
    } on _Http catch (e) {
      return json({'error': e.message}, status: e.status);
    }
  });

  r.post('/kpi/assignments', (Request req) async {
    try {
      final u = await me(req);
      if (!_isSuperAdmin(u)) return json({'error': 'Akses ditolak.'}, status: 403);
      final body = await readJson(req);
      final username = (body['username'] as String? ?? '').trim();
      final title = (body['title'] as String? ?? '').trim();
      final kind = (body['kind'] as String? ?? '').trim();
      final dailyTarget = body['dailyTarget'] == null ? null : double.tryParse('${body['dailyTarget']}');
      final entityId = (body['entityId'] as String? ?? '').trim();
      const allowed = {'project', 'client', 'percent_admin', 'note', 'daily_task', 'monthly_target'};
      if (username.isEmpty || title.isEmpty || !allowed.contains(kind)) {
        return json({'error': 'Data KPI tidak lengkap.'}, status: 400);
      }
      if (dailyTarget != null && dailyTarget < 0) {
        return json({'error': 'Target harian tidak valid.'}, status: 400);
      }
      if (entityId.isNotEmpty) {
        final ent = await db.pool.execute(Sql.named('SELECT id FROM kpi_companies WHERE id=@e::uuid'),
            parameters: {'e': entityId});
        if (ent.isEmpty) return json({'error': 'Perusahaan tidak ditemukan.'}, status: 404);
      }
      final rs = await db.pool.execute(Sql.named('''
        INSERT INTO kpi_assignments(username, title, kind, created_by, daily_target, entity_id)
        SELECT @u, @t, @k, @by, @dt, @eid::uuid
        WHERE EXISTS (SELECT 1 FROM users WHERE username=@u)
        RETURNING id, username, title, kind, daily_target, entity_id, created_by, created_at
      '''), parameters: {
        'u': username,
        't': title,
        'k': kind,
        'by': u['username'],
        'dt': kind == 'daily_task' ? dailyTarget : null,
        'eid': entityId.isEmpty ? null : entityId,
      });
      if (rs.isEmpty) return json({'error': 'User tidak ditemukan.'}, status: 404);
      final a = rs.first.toColumnMap().map((k, v) => MapEntry(k.toString(), v));
      return json({
        'id': (a['id'] as Object).toString(),
        'username': a['username'],
        'fullName': u['full_name'],
        'title': a['title'],
        'kind': a['kind'],
        'dailyTarget': _num(a['daily_target']),
        'entityId': a['entity_id'] == null ? null : a['entity_id'].toString(),
        'entityName': null,
        'createdBy': a['created_by'],
        'createdAt': isoUtc(a['created_at'] as DateTime),
        'entries': [],
      });
    } on _Http catch (e) {
      return json({'error': e.message}, status: e.status);
    }
  });

  r.put('/kpi/assignments/<id>', (Request req, String id) async {
    try {
      final u = await me(req);
      if (!_isSuperAdmin(u)) return json({'error': 'Akses ditolak.'}, status: 403);
      final body = await readJson(req);
      final title = (body['title'] as String? ?? '').trim();
      final dailyTarget = body['dailyTarget'] == null ? null : double.tryParse('${body['dailyTarget']}');
      final hasEntity = body.containsKey('entityId');
      final entityId = (body['entityId'] as String? ?? '').trim();
      if (title.isEmpty) return json({'error': 'Nama indikator wajib diisi.'}, status: 400);
      if (dailyTarget != null && dailyTarget < 0) {
        return json({'error': 'Target harian tidak valid.'}, status: 400);
      }
      if (hasEntity && entityId.isNotEmpty) {
        final ent = await db.pool.execute(Sql.named('SELECT id FROM kpi_companies WHERE id=@e::uuid'),
            parameters: {'e': entityId});
        if (ent.isEmpty) return json({'error': 'Perusahaan tidak ditemukan.'}, status: 404);
      }
      final rs = await db.pool.execute(Sql.named('''
        UPDATE kpi_assignments
        SET title = @t,
            daily_target = CASE WHEN kind = 'daily_task' THEN @dt ELSE daily_target END,
            entity_id = CASE WHEN @hasE THEN @eid::uuid ELSE entity_id END
        WHERE id = @id::uuid
        RETURNING id, username, title, kind, daily_target, entity_id, created_by, created_at
      '''), parameters: {
        'id': id,
        't': title,
        'dt': dailyTarget,
        'hasE': hasEntity,
        'eid': entityId.isEmpty ? null : entityId,
      });
      if (rs.isEmpty) return json({'error': 'KPI tidak ditemukan.'}, status: 404);
      final a = rs.first.toColumnMap().map((k, v) => MapEntry(k.toString(), v));
      return json({
        'id': (a['id'] as Object).toString(),
        'username': a['username'],
        'title': a['title'],
        'kind': a['kind'],
        'dailyTarget': _num(a['daily_target']),
        'entityId': a['entity_id'] == null ? null : a['entity_id'].toString(),
        'entityName': null,
        'createdBy': a['created_by'],
        'createdAt': isoUtc(a['created_at'] as DateTime),
        'entries': [],
      });
    } on _Http catch (e) {
      return json({'error': e.message}, status: e.status);
    }
  });

  // Simpan daftar "Aktivitas Lainnya" (indikator note) untuk satu tanggal.
  // Mengganti seluruh daftar aktivitas tanggal itu dalam satu transaksi.
  // Karyawan hanya boleh mengisi hari ini; admin bisa tanggal mana pun.
  r.put('/kpi/assignments/<id>/daily-notes', (Request req, String id) async {
    try {
      final u = await me(req);
      final body = await readJson(req);
      final dateStr = (body['date'] as String? ?? '').trim();
      final date = DateTime.tryParse(dateStr);
      if (date == null) {
        return json({'error': 'Tanggal tidak valid.'}, status: 400);
      }
      final rawItems = body['items'];
      if (rawItems is! List) {
        return json({'error': 'Daftar aktivitas tidak valid.'}, status: 400);
      }
      final items = <String>[];
      for (final raw in rawItems) {
        final t = raw.toString().trim();
        if (t.isEmpty) continue;
        if (t.length > 200) {
          return json({'error': 'Aktivitas maksimal 200 karakter.'}, status: 400);
        }
        items.add(t);
      }
      if (items.length > 20) {
        return json({'error': 'Maksimal 20 aktivitas per hari.'}, status: 400);
      }
      final dayIso =
          '${date.year.toString().padLeft(4, '0')}-${date.month.toString().padLeft(2, '0')}-${date.day.toString().padLeft(2, '0')}';
      final periodMonth = DateTime(date.year, date.month, 1);

      final out = await db.pool.runTx((tx) async {
        final asg = await tx.execute(Sql.named(
            'SELECT * FROM kpi_assignments WHERE id=@id::uuid'),
            parameters: {'id': id});
        if (asg.isEmpty) throw const _Http(404, 'KPI tidak ditemukan.');
        final a = asg.first.toColumnMap().map((k, v) => MapEntry(k.toString(), v));
        final owner = (a['username'] ?? '').toString();
        final kind = (a['kind'] ?? '').toString();
        if (kind != 'note') {
          throw const _Http(400, 'Indikator ini bukan Aktivitas Lainnya.');
        }
        final isOwner = (u['username'] ?? '') == owner;
        final isAdmin = _isSuperAdmin(u);
        if (!isOwner && !isAdmin) throw const _Http(403, 'Hanya pemilik KPI atau Super Admin yang dapat mengisi/mengubah KPI ini.');
        if (!isAdmin) {
          final todayWib = dateOnly(nowWib());
          if (!dateOnly(date).isAtSameMomentAs(todayWib)) {
            throw const _Http(
                400,
                'Aktivitas lainnya hanya bisa diisi hari ini dan tidak bisa ditambah setelah lewat.');
          }
        }

        // Ganti seluruh aktivitas tanggal itu (termasuk entri lama tanpa
        // entry_date yang dibuat pada tanggal tersebut).
        await tx.execute(Sql.named('''
          DELETE FROM kpi_entries
          WHERE assignment_id = @id::uuid
            AND (entry_date = @d::date
              OR (entry_date IS NULL
                AND (created_at AT TIME ZONE 'Asia/Jakarta')::date = @d::date))
        '''), parameters: {'id': id, 'd': dayIso});

        for (final t in items) {
          await tx.execute(Sql.named('''
            INSERT INTO kpi_entries(assignment_id, period_month, note, created_by, entry_date)
            VALUES(@aid::uuid, @m::date, @note, @by, @ed::date)
          '''), parameters: {
            'aid': id,
            'm': periodMonth.toIso8601String().substring(0, 10),
            'note': t,
            'by': u['username'],
            'ed': dayIso,
          });
        }

        final es = await tx.execute(Sql.named('''
          SELECT * FROM kpi_entries
          WHERE assignment_id = @id::uuid AND period_month = @m::date
          ORDER BY COALESCE(entry_date, period_month) ASC, created_at ASC
        '''), parameters: {
          'id': id,
          'm': periodMonth.toIso8601String().substring(0, 10),
        });
        return [
          for (final row in es)
            _entryJson(row.toColumnMap().map((k, v) => MapEntry(k.toString(), v))),
        ];
      });
      return json({'ok': true, 'entries': out});
    } on _Http catch (e) {
      return json({'error': e.message}, status: e.status);
    }
  });

  r.delete('/kpi/assignments/<id>', (Request req, String id) async {
    try {
      final u = await me(req);
      if (!_isSuperAdmin(u)) return json({'error': 'Akses ditolak.'}, status: 403);
      final rs = await db.pool.execute(Sql.named('DELETE FROM kpi_assignments WHERE id=@id::uuid RETURNING id'), parameters: {'id': id});
      if (rs.isEmpty) return json({'error': 'KPI tidak ditemukan.'}, status: 404);
      return json({'ok': true});
    } on _Http catch (e) {
      return json({'error': e.message}, status: e.status);
    }
  });

  r.post('/kpi/entries', (Request req) async {
    try {
      final u = await me(req);
      final body = await readJson(req);
      final assignmentId = (body['assignmentId'] as String? ?? '').trim();
      final month = _monthStart((body['month'] as String? ?? '').trim());
      final projectName = (body['projectName'] as String? ?? '').trim();
      final amount = (body['amount'] is num) ? (body['amount'] as num).toInt() : int.tryParse('${body['amount'] ?? '0'}') ?? 0;
      final clientName = (body['clientName'] as String? ?? '').trim();
      final note = (body['note'] as String? ?? '').trim();
      final percentValue = body['percentValue'] == null ? null : double.tryParse('${body['percentValue']}');
      final entryDateStr = (body['entryDate'] as String? ?? '').trim();
      final entryDate = entryDateStr.isEmpty ? null : DateTime.tryParse(entryDateStr);
      final targetValue = body['targetValue'] == null ? null : double.tryParse('${body['targetValue']}');
      final actualValue = body['actualValue'] == null ? null : double.tryParse('${body['actualValue']}');
      final isDone = body['isDone'] == true;
      final isTargetSet = body['isTargetSet'] == true; // for monthly_target target row

      final out = await db.pool.runTx((tx) async {
        final asg = await tx.execute(Sql.named('SELECT * FROM kpi_assignments WHERE id=@id::uuid'), parameters: {'id': assignmentId});
        if (asg.isEmpty) throw const _Http(404, 'KPI tidak ditemukan.');
        final a = asg.first.toColumnMap().map((k, v) => MapEntry(k.toString(), v));
        final owner = (a['username'] ?? '').toString();
        final kind = (a['kind'] ?? '').toString();
        final isOwner = (u['username'] ?? '') == owner;
        final isAdmin = _isSuperAdmin(u);

        if (kind == 'percent_admin') {
          if (!isAdmin) throw const _Http(403, 'Hanya Super Admin yang dapat mengisi indikator ini.');
          if (percentValue == null || percentValue < 0 || percentValue > 100) throw const _Http(400, 'Persentase harus 0-100.');
          await tx.execute(Sql.named('DELETE FROM kpi_entries WHERE assignment_id=@id::uuid AND period_month=@m::date'), parameters: {'id': assignmentId, 'm': month.toIso8601String().substring(0, 10)});
        } else if (kind == 'monthly_target') {
          if (isTargetSet) {
            if (!isAdmin) throw const _Http(403, 'Hanya Super Admin yang dapat mengatur target bulanan.');
            if (targetValue == null || targetValue <= 0) throw const _Http(400, 'Target bulanan wajib diisi.');
            await tx.execute(Sql.named("DELETE FROM kpi_entries WHERE assignment_id=@id::uuid AND period_month=@m::date AND note='__target__'"), parameters: {'id': assignmentId, 'm': month.toIso8601String().substring(0, 10)});
          } else {
            if (!isOwner && !isAdmin) throw const _Http(403, 'Hanya pemilik KPI atau Super Admin yang dapat mengisi/mengubah KPI ini.');
            if (actualValue == null || actualValue < 0) throw const _Http(400, 'Realisasi/progress wajib diisi.');
          }
        } else if (kind == 'daily_task') {
          if (!isOwner && !isAdmin) throw const _Http(403, 'Hanya pemilik KPI atau Super Admin yang dapat mengisi/mengubah KPI ini.');
          if (entryDate == null) throw const _Http(400, 'Tanggal wajib diisi.');
        } else {
          if (!isOwner && !isAdmin) throw const _Http(403, 'Hanya pemilik KPI atau Super Admin yang dapat mengisi/mengubah KPI ini.');
          if (isTargetSet && (kind == 'project' || kind == 'client')) {
            // Target bulanan untuk indikator Closing Penjualan / Client baru.
            if (!isAdmin) throw const _Http(403, 'Hanya Super Admin yang dapat mengatur target bulanan.');
            if (targetValue == null || targetValue <= 0) throw const _Http(400, 'Target bulanan wajib diisi.');
            await tx.execute(Sql.named("DELETE FROM kpi_entries WHERE assignment_id=@id::uuid AND period_month=@m::date AND note='__target__'"), parameters: {'id': assignmentId, 'm': month.toIso8601String().substring(0, 10)});
          } else if (kind == 'project') {
            if (projectName.isEmpty) throw const _Http(400, 'Nama project wajib diisi.');
            if (amount <= 0) throw const _Http(400, 'Nominal PO wajib diisi.');
          } else if (kind == 'client') {
            if (clientName.isEmpty) throw const _Http(400, 'Nama client/area wajib diisi.');
          } else if (kind == 'note') {
            if (note.isEmpty) throw const _Http(400, 'Catatan wajib diisi.');
          }
        }

        // Kunci pengisian untuk karyawan (non-admin): tugas harian hanya
        // bisa diisi pada hari itu, dan KPI hanya untuk bulan berjalan.
        // Hari yang terlewat tidak bisa ditambahkan lagi.
        if (!isAdmin && !isTargetSet) {
          final todayWib = dateOnly(nowWib());
          final thisMonth = DateTime(todayWib.year, todayWib.month, 1);
          if (kind == 'daily_task') {
            if (entryDate == null || !dateOnly(entryDate).isAtSameMomentAs(todayWib)) {
              throw const _Http(400, 'OKR hanya bisa diisi pada hari itu dan tidak bisa ditambah setelah lewat.');
            }
          } else if (month != thisMonth) {
            throw const _Http(400, 'KPI hanya bisa diisi untuk bulan berjalan.');
          }
        }

        // Untuk tugas harian, periode bulan mengikuti tanggal entri agar
        // akumulasi bulanan selalu benar.
        final periodMonth = (kind == 'daily_task' && entryDate != null)
            ? DateTime(entryDate.year, entryDate.month, 1)
            : month;

        if (kind == 'daily_task') {
          // Satu entri per hari per indikator: simpan ulang = memperbarui.
          final existing = await tx.execute(Sql.named('''
            SELECT id FROM kpi_entries
            WHERE assignment_id = @aid::uuid AND entry_date = @ed::date
            ORDER BY created_at ASC LIMIT 1
          '''), parameters: {'aid': assignmentId, 'ed': entryDate!.toIso8601String().substring(0, 10)});
          if (existing.isNotEmpty) {
            final eid = (existing.first.toColumnMap()['id'] as Object).toString();
            final rs = await tx.execute(Sql.named('''
              UPDATE kpi_entries
              SET period_month = @m::date, note = @note, target_value = @tv,
                  actual_value = @av, is_done = @done
              WHERE id = @eid::uuid
              RETURNING *
            '''), parameters: {
              'eid': eid,
              'm': periodMonth.toIso8601String().substring(0, 10),
              'note': note,
              'tv': targetValue,
              'av': actualValue,
              'done': isDone,
            });
            return _entryJson(rs.first.toColumnMap().map((k, v) => MapEntry(k.toString(), v)));
          }
        }

        final rs = await tx.execute(Sql.named('''
          INSERT INTO kpi_entries(assignment_id, period_month, project_name, amount, client_name, note, percent_value, created_by, entry_date, target_value, actual_value, is_done)
          VALUES (@aid::uuid, @m::date, @pn, @amt, @cn, @note, @pv, @by, @ed::date, @tv, @av, @done)
          RETURNING *
        '''), parameters: {
          'aid': assignmentId,
          'm': periodMonth.toIso8601String().substring(0, 10),
          'pn': projectName,
          'amt': amount,
          'cn': clientName,
          'note': isTargetSet ? '__target__' : note,
          'pv': percentValue,
          'by': u['username'],
          'ed': entryDate?.toIso8601String().substring(0, 10),
          'tv': targetValue,
          'av': actualValue,
          'done': isDone,
        });
        return _entryJson(rs.first.toColumnMap().map((k, v) => MapEntry(k.toString(), v)));
      });
      return json(out);
    } on _Http catch (e) {
      return json({'error': e.message}, status: e.status);
    }
  });

  r.delete('/kpi/entries/<id>', (Request req, String id) async {
    try {
      final u = await me(req);
      final rows = await db.pool.runTx((tx) async {
        final rs = await tx.execute(Sql.named('''
          SELECT e.id FROM kpi_entries e WHERE e.id=@id::uuid
        '''), parameters: {'id': id});
        if (rs.isEmpty) return null;
        // Entri KPI tidak bisa diubah/dihapus oleh karyawan.
        if (!_isSuperAdmin(u)) {
          throw const _Http(403, 'Hanya admin yang dapat menghapus entri KPI.');
        }
        await tx.execute(Sql.named('DELETE FROM kpi_entries WHERE id=@id::uuid'), parameters: {'id': id});
        return true;
      });
      if (rows == null) return json({'error': 'Entri tidak ditemukan.'}, status: 404);
      return json({'ok': true});
    } on _Http catch (e) {
      return json({'error': e.message}, status: e.status);
    }
  });

  return r;
}
