import 'dart:convert';

import 'package:postgres/postgres.dart';
import 'package:shelf/shelf.dart';
import 'package:shelf_router/shelf_router.dart';

import 'authz.dart';
import 'config.dart';
import 'dates.dart';
import 'db.dart';

Response json(Object body, {int status = 200}) => Response(
      status,
      body: jsonEncode(body),
      headers: {'content-type': 'application/json'},
    );

Future<Map<String, dynamic>> readJson(Request req) async {
  try {
    return jsonDecode(await req.readAsString()) as Map<String, dynamic>;
  } catch (_) {
    return {};
  }
}

class _Http implements Exception {
  const _Http(this.status, this.message);
  final int status;
  final String message;
}

Map<String, dynamic> _jobDeskJson(Map<String, dynamic> r) {
  return {
    'id': (r['id'] as Object).toString(),
    'username': r['username'],
    'fullName': r['full_name'],
    'title': r['title'],
    'description': r['description'] ?? '',
    'assignedBy': r['assigned_by'],
    'assignedByName': r['assigned_by_name'],
    'report': r['report'] ?? '',
    'submittedAt': isoUtcOpt(r['submitted_at'] as DateTime?),
    'createdAt': isoUtc(r['created_at'] as DateTime),
    'updatedAt': isoUtcOpt(r['updated_at'] as DateTime?),
  };
}

Router jobDeskRouter(Db db, Config cfg) {
  final r = Router();

  Future<Map<String, dynamic>> me(Request req) async {
    final u = await authedUser(req, db, cfg);
    if (u == null) {
      throw const _Http(401, 'Sesi berakhir. Silakan masuk kembali.');
    }
    return u;
  }

  bool isSuperAdmin(Map<String, dynamic> u) => u['role'] == 'superadmin';

  // Daftar job desk milik user yang login.
  r.get('/job-desks/mine', (Request req) async {
    try {
      final u = await me(req);
      final rows = await db.pool.execute(Sql.named('''
        SELECT j.*, u.full_name, ab.full_name AS assigned_by_name
        FROM job_desks j
        JOIN users u ON u.username = j.username
        JOIN users ab ON ab.username = j.assigned_by
        WHERE j.username = @u
        ORDER BY j.created_at DESC
      '''), parameters: {'u': u['username']});
      return json([
        for (final row in rows)
          _jobDeskJson(row.toColumnMap().map((k, v) => MapEntry(k.toString(), v))),
      ]);
    } on _Http catch (e) {
      return json({'error': e.message}, status: e.status);
    }
  });

  // Daftar semua job desk (superadmin). Opsional filter ?username=
  r.get('/job-desks', (Request req) async {
    try {
      final u = await me(req);
      if (!isSuperAdmin(u)) {
        return json({'error': 'Akses ditolak.'}, status: 403);
      }
      final username = (req.url.queryParameters['username'] ?? '').trim();
      final rows = await db.pool.execute(Sql.named('''
        SELECT j.*, u.full_name, ab.full_name AS assigned_by_name
        FROM job_desks j
        JOIN users u ON u.username = j.username
        JOIN users ab ON ab.username = j.assigned_by
        WHERE (@f = '' OR j.username = @f)
        ORDER BY j.created_at DESC
      '''), parameters: {'f': username});
      return json([
        for (final row in rows)
          _jobDeskJson(row.toColumnMap().map((k, v) => MapEntry(k.toString(), v))),
      ]);
    } on _Http catch (e) {
      return json({'error': e.message}, status: e.status);
    }
  });

  // Superadmin membuat/menetapkan job desk untuk user.
  r.post('/job-desks', (Request req) async {
    try {
      final u = await me(req);
      if (!isSuperAdmin(u)) {
        return json({'error': 'Akses ditolak.'}, status: 403);
      }
      final body = await readJson(req);
      final username = (body['username'] as String? ?? '').trim();
      final title = (body['title'] as String? ?? '').trim();
      final description = (body['description'] as String? ?? '').trim();
      if (username.isEmpty || title.isEmpty) {
        return json({'error': 'Username dan judul job desk wajib diisi.'},
            status: 400);
      }
      if (title.length > 200) {
        return json({'error': 'Judul job desk maksimal 200 karakter.'},
            status: 400);
      }
      if (description.length > 2000) {
        return json({'error': 'Deskripsi maksimal 2000 karakter.'},
            status: 400);
      }
      final rows = await db.pool.execute(Sql.named('''
        INSERT INTO job_desks(username, title, description, assigned_by)
        SELECT @u, @t, @d, @by
        WHERE EXISTS (SELECT 1 FROM users WHERE username = @u)
        RETURNING id
      '''), parameters: {
        'u': username,
        't': title,
        'd': description,
        'by': u['username'],
      });
      if (rows.isEmpty) {
        return json({'error': 'User tidak ditemukan.'}, status: 404);
      }
      final id = rows.first[0].toString();
      final detail = await db.pool.execute(Sql.named('''
        SELECT j.*, u.full_name, ab.full_name AS assigned_by_name
        FROM job_desks j
        JOIN users u ON u.username = j.username
        JOIN users ab ON ab.username = j.assigned_by
        WHERE j.id = @id::uuid
      '''), parameters: {'id': id});
      return json(_jobDeskJson(
          detail.first.toColumnMap().map((k, v) => MapEntry(k.toString(), v))));
    } on _Http catch (e) {
      return json({'error': e.message}, status: e.status);
    }
  });

  // User pemilik mengisi/mengirim laporan job desk.
  r.put('/job-desks/<id>/report', (Request req, String id) async {
    try {
      final u = await me(req);
      final body = await readJson(req);
      final report = (body['report'] as String? ?? '').trim();
      if (report.isEmpty) {
        return json({'error': 'Isi job desk tidak boleh kosong.'}, status: 400);
      }
      if (report.length > 4000) {
        return json({'error': 'Isi job desk maksimal 4000 karakter.'},
            status: 400);
      }
      final rows = await db.pool.execute(Sql.named('''
        UPDATE job_desks
        SET report = @r, submitted_at = now(), updated_at = now()
        WHERE id = @id::uuid AND username = @u
        RETURNING id
      '''), parameters: {'id': id, 'r': report, 'u': u['username']});
      if (rows.isEmpty) {
        return json({'error': 'Job desk tidak ditemukan.'}, status: 404);
      }
      final detail = await db.pool.execute(Sql.named('''
        SELECT j.*, u.full_name, ab.full_name AS assigned_by_name
        FROM job_desks j
        JOIN users u ON u.username = j.username
        JOIN users ab ON ab.username = j.assigned_by
        WHERE j.id = @id::uuid
      '''), parameters: {'id': id});
      return json(_jobDeskJson(
          detail.first.toColumnMap().map((k, v) => MapEntry(k.toString(), v))));
    } on _Http catch (e) {
      return json({'error': e.message}, status: e.status);
    }
  });

  // Superadmin menghapus job desk.
  r.delete('/job-desks/<id>', (Request req, String id) async {
    try {
      final u = await me(req);
      if (!isSuperAdmin(u)) {
        return json({'error': 'Akses ditolak.'}, status: 403);
      }
      final rows = await db.pool.execute(Sql.named(
          'DELETE FROM job_desks WHERE id = @id::uuid RETURNING id'),
          parameters: {'id': id});
      if (rows.isEmpty) {
        return json({'error': 'Job desk tidak ditemukan.'}, status: 404);
      }
      return json({'ok': true});
    } on _Http catch (e) {
      return json({'error': e.message}, status: e.status);
    }
  });

  return r;
}
