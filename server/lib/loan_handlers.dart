import 'dart:convert';

import 'package:postgres/postgres.dart';
import 'package:shelf/shelf.dart';
import 'package:shelf_router/shelf_router.dart';

import 'authz.dart';
import 'config.dart';
import 'dates.dart';
import 'db.dart';
import 'notify.dart';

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

bool _isSuperAdmin(Map<String, dynamic> u) => u['role'] == 'superadmin';
bool _canViewTeam(Map<String, dynamic> u) =>
    u['role'] == 'superadmin' || u['role'] == 'bod' || u['role'] == 'manager';

DateTime _nextDeductionDate(DateTime from, int deductionDay) {
  var year = from.year;
  var month = from.month;
  var candidate = DateTime(year, month, deductionDay);
  final today = DateTime(from.year, from.month, from.day);
  if (candidate.isBefore(today)) {
    month += 1;
    if (month > 12) {
      month = 1;
      year += 1;
    }
    candidate = DateTime(year, month, deductionDay);
  }
  return candidate;
}

DateTime _addMonths(DateTime base, int addMonths, int day) {
  var month = base.month + addMonths;
  var year = base.year;
  while (month > 12) {
    month -= 12;
    year += 1;
  }
  return DateTime(year, month, day);
}

Map<String, dynamic> _loanJson(Map<String, dynamic> r, List<Map<String, dynamic>> installments) {
  return {
    'id': (r['id'] as Object).toString(),
    'username': r['username'],
    'fullName': r['full_name'],
    'amount': (r['amount'] as num).toInt(),
    'reason': r['reason'] ?? '',
    'installmentCount': (r['installment_count'] as num).toInt(),
    'installmentAmount': (r['installment_amount'] as num).toInt(),
    'deductionDay': (r['deduction_day'] as num).toInt(),
    'status': r['status'],
    'approvedBy': r['approved_by'],
    'approvedByName': r['approved_by_name'],
    'approvedAt': isoUtcOpt(r['approved_at'] as DateTime?),
    'note': r['note'] ?? '',
    'createdAt': isoUtc(r['created_at'] as DateTime),
    'updatedAt': isoUtcOpt(r['updated_at'] as DateTime?),
    'installments': [
      for (final i in installments)
        {
          'no': (i['installment_no'] as num).toInt(),
          'dueDate': (i['due_date'] as DateTime).toIso8601String().substring(0, 10),
          'amount': (i['amount'] as num).toInt(),
          'paidAt': isoUtcOpt(i['paid_at'] as DateTime?),
          'paidBy': i['paid_by'],
        }
    ],
  };
}

Router loanRouter(Db db, Config cfg) {
  final r = Router();

  Future<Map<String, dynamic>> me(Request req) async {
    final u = await authedUser(req, db, cfg);
    if (u == null) {
      throw const _Http(401, 'Sesi berakhir. Silakan masuk kembali.');
    }
    return u;
  }

  Future<List<Map<String, dynamic>>> _installments(TxSession tx, String loanId) async {
    final rs = await tx.execute(Sql.named('''
      SELECT installment_no, due_date, amount, paid_at, paid_by
      FROM loan_installments
      WHERE loan_id = @id::uuid
      ORDER BY installment_no ASC
    '''), parameters: {'id': loanId});
    return [for (final row in rs) row.toColumnMap().map((k, v) => MapEntry(k.toString(), v))];
  }

  Future<Map<String, dynamic>?> _loanById(TxSession tx, String id) async {
    final rs = await tx.execute(Sql.named('''
      SELECT l.*, u.full_name, ab.full_name AS approved_by_name
      FROM loans l
      JOIN users u ON u.username = l.username
      LEFT JOIN users ab ON ab.username = l.approved_by
      WHERE l.id = @id::uuid
    '''), parameters: {'id': id});
    if (rs.isEmpty) return null;
    return rs.first.toColumnMap().map((k, v) => MapEntry(k.toString(), v));
  }

  r.get('/loans/settings', (Request req) async {
    try {
      await me(req);
      final rs = await db.pool.execute(Sql.named('SELECT enabled FROM loan_settings WHERE id = 1'));
      final enabled = rs.isNotEmpty ? (rs.first[0] as bool? ?? false) : false;
      return json({'enabled': enabled, 'maxAmount': 1000000, 'deductionDay': 28});
    } on _Http catch (e) {
      return json({'error': e.message}, status: e.status);
    }
  });

  r.put('/loans/settings', (Request req) async {
    try {
      final u = await me(req);
      if (!_isSuperAdmin(u)) return json({'error': 'Akses ditolak.'}, status: 403);
      final body = await readJson(req);
      final enabled = body['enabled'] == true;
      await db.pool.execute(Sql.named('''
        INSERT INTO loan_settings(id, enabled, updated_at) VALUES (1, @e, now())
        ON CONFLICT (id) DO UPDATE SET enabled = EXCLUDED.enabled, updated_at = now()
      '''), parameters: {'e': enabled});
      return json({'enabled': enabled, 'maxAmount': 1000000, 'deductionDay': 28});
    } on _Http catch (e) {
      return json({'error': e.message}, status: e.status);
    }
  });

  r.get('/loans/mine', (Request req) async {
    try {
      final u = await me(req);
      final out = await db.pool.runTx((tx) async {
        final rs = await tx.execute(Sql.named('''
          SELECT l.*, us.full_name, ab.full_name AS approved_by_name
          FROM loans l
          JOIN users us ON us.username = l.username
          LEFT JOIN users ab ON ab.username = l.approved_by
          WHERE l.username = @u
          ORDER BY l.created_at DESC
        '''), parameters: {'u': u['username']});
        final items = <Map<String, dynamic>>[];
        for (final row in rs) {
          final m = row.toColumnMap().map((k, v) => MapEntry(k.toString(), v));
          final inst = await _installments(tx, (m['id'] as Object).toString());
          items.add(_loanJson(m, inst));
        }
        return items;
      });
      return json(out);
    } on _Http catch (e) {
      return json({'error': e.message}, status: e.status);
    }
  });

  r.get('/loans', (Request req) async {
    try {
      final u = await me(req);
      if (!_canViewTeam(u)) return json({'error': 'Akses ditolak.'}, status: 403);
      final out = await db.pool.runTx((tx) async {
        final rs = await tx.execute(Sql.named('''
          SELECT l.*, us.full_name, ab.full_name AS approved_by_name
          FROM loans l
          JOIN users us ON us.username = l.username
          LEFT JOIN users ab ON ab.username = l.approved_by
          ORDER BY l.created_at DESC
        '''));
        final items = <Map<String, dynamic>>[];
        for (final row in rs) {
          final m = row.toColumnMap().map((k, v) => MapEntry(k.toString(), v));
          final inst = await _installments(tx, (m['id'] as Object).toString());
          items.add(_loanJson(m, inst));
        }
        return items;
      });
      return json(out);
    } on _Http catch (e) {
      return json({'error': e.message}, status: e.status);
    }
  });

  r.post('/loans', (Request req) async {
    try {
      final u = await me(req);
      final settings = await db.pool.execute(Sql.named('SELECT enabled FROM loan_settings WHERE id = 1'));
      final enabled = settings.isNotEmpty ? (settings.first[0] as bool? ?? false) : false;
      if (!enabled) {
        return json({'error': 'Fitur peminjaman dinonaktifkan oleh admin.'}, status: 403);
      }
      final body = await readJson(req);
      final amount = (body['amount'] is num) ? (body['amount'] as num).toInt() : int.tryParse('${body['amount'] ?? ''}') ?? 0;
      final reason = (body['reason'] as String? ?? '').trim();
      final installmentCount = (body['installmentCount'] is num)
          ? (body['installmentCount'] as num).toInt()
          : int.tryParse('${body['installmentCount'] ?? ''}') ?? 0;
      if (amount < 50000) return json({'error': 'Nominal pinjaman minimal Rp 50.000.'}, status: 400);
      if (amount > 1000000) return json({'error': 'Nominal pinjaman maksimal Rp 1.000.000.'}, status: 400);
      if (installmentCount <= 0) return json({'error': 'Jumlah kali potong wajib diisi.'}, status: 400);
      if (installmentCount > 12) return json({'error': 'Jumlah kali potong maksimal 12 kali.'}, status: 400);
      if (reason.isEmpty) return json({'error': 'Alasan peminjaman wajib diisi.'}, status: 400);
      if (reason.length > 500) return json({'error': 'Alasan maksimal 500 karakter.'}, status: 400);

      final base = amount ~/ installmentCount;
      var remainder = amount - (base * installmentCount);
      final now = DateTime.now();
      final firstDue = _nextDeductionDate(now, 28);

      final out = await db.pool.runTx((tx) async {
        // Cegah pengajuan ganda.
        final dup = await tx.execute(Sql.named('''
          SELECT l.id, l.status,
                 COALESCE((SELECT MAX(due_date) FROM loan_installments li WHERE li.loan_id = l.id), CURRENT_DATE) AS last_due
          FROM loans l
          WHERE l.username = @u AND l.status IN ('pending', 'approved')
          ORDER BY l.created_at DESC
          LIMIT 5
        '''), parameters: {'u': u['username']});
        for (final row in dup) {
          final m = row.toColumnMap();
          final st = (m['status'] ?? '').toString();
          if (st == 'pending') {
            throw const _Http(400, 'Anda masih memiliki pengajuan peminjaman yang menunggu persetujuan.');
          }
          final lastDue = m['last_due'] as DateTime;
          final today = DateTime(now.year, now.month, now.day);
          final last = DateTime(lastDue.year, lastDue.month, lastDue.day);
          if (!last.isBefore(today)) {
            throw const _Http(400, 'Anda masih memiliki peminjaman aktif yang belum lunas.');
          }
        }

        final inserted = await tx.execute(Sql.named('''
          INSERT INTO loans(username, amount, reason, installment_count, installment_amount, deduction_day, status)
          VALUES (@u, @a, @r, @c, @ia, 28, 'pending')
          RETURNING id
        '''), parameters: {
          'u': u['username'],
          'a': amount,
          'r': reason,
          'c': installmentCount,
          'ia': base + (remainder > 0 ? 1 : 0),
        });
        final id = inserted.first[0].toString();
        for (var i = 0; i < installmentCount; i++) {
          final due = _addMonths(firstDue, i, 28);
          var amt = base;
          if (remainder > 0) {
            amt += 1;
            remainder -= 1;
          }
          await tx.execute(Sql.named('''
            INSERT INTO loan_installments(loan_id, installment_no, due_date, amount)
            VALUES (@id::uuid, @no, @due::date, @amt)
          '''), parameters: {'id': id, 'no': i + 1, 'due': due.toIso8601String().substring(0, 10), 'amt': amt});
        }

        // Notifikasi ke superadmin.
        final admins = await tx.execute(Sql.named(
          "SELECT username FROM users WHERE role='superadmin' AND active=true"));
        final uname = (u['username'] ?? '').toString();
        final fullName = (u['full_name'] ?? uname).toString();
        for (final a in admins) {
          final adminUsername = (a.toColumnMap()['username'] ?? '').toString();
          if (adminUsername.isEmpty) continue;
          await notifyTx(tx, adminUsername,
              kind: 'loan',
              title: 'Pengajuan peminjaman baru',
              body: '$fullName mengajukan peminjaman Rp $amount (${installmentCount}x potong).',
              refType: 'loan',
              refId: id);
        }

        final loan = await _loanById(tx, id);
        final inst = await _installments(tx, id);
        return _loanJson(loan!, inst);
      });
      return json(out);
    } on _Http catch (e) {
      return json({'error': e.message}, status: e.status);
    }
  });

  r.put('/loans/<id>/installments/<no>/paid', (Request req, String id, String no) async {
    try {
      final u = await me(req);
      if (!_isSuperAdmin(u)) return json({'error': 'Akses ditolak.'}, status: 403);
      final body = await readJson(req);
      final paid = body['paid'] == true;
      final installmentNo = int.tryParse(no) ?? 0;
      if (installmentNo <= 0) return json({'error': 'Nomor cicilan tidak valid.'}, status: 400);
      final out = await db.pool.runTx((tx) async {
        final rs = await tx.execute(Sql.named('''
          UPDATE loan_installments
          SET paid_at = CASE WHEN @paid THEN now() ELSE NULL END,
              paid_by = CASE WHEN @paid THEN @by ELSE NULL END
          WHERE loan_id = @id::uuid AND installment_no = @no
          RETURNING loan_id
        '''), parameters: {'id': id, 'no': installmentNo, 'paid': paid, 'by': u['username']});
        if (rs.isEmpty) return null;
        final loan = await _loanById(tx, id);
        final inst = await _installments(tx, id);
        return _loanJson(loan!, inst);
      });
      if (out == null) return json({'error': 'Cicilan tidak ditemukan.'}, status: 404);
      return json(out);
    } on _Http catch (e) {
      return json({'error': e.message}, status: e.status);
    }
  });

  r.put('/loans/<id>/cancel', (Request req, String id) async {
    try {
      final u = await me(req);
      final out = await db.pool.runTx((tx) async {
        final rs = await tx.execute(Sql.named('''
          UPDATE loans
          SET status = 'cancelled', updated_at = now()
          WHERE id = @id::uuid AND username = @u AND status = 'pending'
          RETURNING id
        '''), parameters: {'id': id, 'u': u['username']});
        if (rs.isEmpty) return null;
        final loan = await _loanById(tx, id);
        final inst = await _installments(tx, id);
        return _loanJson(loan!, inst);
      });
      if (out == null) return json({'error': 'Pengajuan tidak ditemukan atau tidak bisa dibatalkan.'}, status: 404);
      return json(out);
    } on _Http catch (e) {
      return json({'error': e.message}, status: e.status);
    }
  });

  r.put('/loans/<id>/status', (Request req, String id) async {
    try {
      final u = await me(req);
      if (!_isSuperAdmin(u)) return json({'error': 'Akses ditolak.'}, status: 403);
      final body = await readJson(req);
      final status = (body['status'] as String? ?? '').trim().toLowerCase();
      final note = (body['note'] as String? ?? '').trim();
      if (status != 'approved' && status != 'rejected') {
        return json({'error': 'Status tidak valid.'}, status: 400);
      }
      final out = await db.pool.runTx((tx) async {
        final rs = await tx.execute(Sql.named('''
          UPDATE loans
          SET status = @s,
              note = @n,
              approved_by = @by,
              approved_at = now(),
              updated_at = now()
          WHERE id = @id::uuid AND status = 'pending'
          RETURNING id, username, amount
        '''), parameters: {'id': id, 's': status, 'n': note, 'by': u['username']});
        if (rs.isEmpty) return null;
        final row = rs.first.toColumnMap();
        final owner = (row['username'] ?? '').toString();
        final amount = (row['amount'] as num?)?.toInt() ?? 0;
        final title = status == 'approved' ? 'Peminjaman disetujui' : 'Peminjaman ditolak';
        final bodyMsg = status == 'approved'
            ? 'Pengajuan peminjaman Rp $amount disetujui.'
            : 'Pengajuan peminjaman Rp $amount ditolak.${note.isNotEmpty ? ' Catatan: $note' : ''}';
        await notifyTx(tx, owner,
            kind: 'loan',
            title: title,
            body: bodyMsg,
            refType: 'loan',
            refId: id);
        final loan = await _loanById(tx, id);
        final inst = await _installments(tx, id);
        return _loanJson(loan!, inst);
      });
      if (out == null) return json({'error': 'Pengajuan tidak ditemukan atau sudah diproses.'}, status: 404);
      return json(out);
    } on _Http catch (e) {
      return json({'error': e.message}, status: e.status);
    }
  });

  return r;
}
