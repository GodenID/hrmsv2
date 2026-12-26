import 'dart:convert';

import 'package:postgres/postgres.dart';
import 'package:shelf/shelf.dart';
import 'package:shelf_router/shelf_router.dart';

import 'authz.dart';
import 'config.dart';
import 'dates.dart';
import 'db.dart';
import 'notify.dart';
import 's3.dart';
import 'tokens.dart';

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

String normalizedDivision(Object? value) => value
    .toString()
    .trim()
    .toLowerCase()
    .replaceAll(RegExp(r'[\s_-]+'), '');

/// Target laporan: default akun yang login. Username lain hanya Super Admin.
Future<Map<String, dynamic>> reportTarget(
  Db db,
  Map<String, dynamic> actor,
  String? requested,
) async {
  final name = (requested ?? '').trim().toLowerCase();
  if (name.isEmpty || name == (actor['username'] as String).toLowerCase()) {
    return actor;
  }
  if (!canViewReports(actor['role'] as String)) {
    throw const _Http(403, 'Hanya BOD dan Super Admin yang dapat melihat data karyawan lain.');
  }
  final rows = await db.pool.runTx((tx) => tx.execute(Sql.named(
        'SELECT * FROM users WHERE LOWER(username)=@u',
      ), parameters: {'u': name}));
  if (rows.isEmpty) throw const _Http(404, 'Karyawan tidak ditemukan.');
  return rows.first.toColumnMap().map((k, v) => MapEntry(k.toString(), v));
}

/// Pastikan kolom slot lembur ada walau migrasi otomatis tidak dijalankan.
/// Idempoten: aman dipanggil setiap server mulai.
Future<void> ensureOvertimeSlot(Db db) async {
  await db.pool.runTx((tx) async {
    await tx.execute(Sql.named('''
      ALTER TABLE overtime_requests
        ADD COLUMN IF NOT EXISTS slot TEXT NOT NULL DEFAULT 'single'
        CHECK (slot IN ('single', 'morning', 'evening'))
    '''));
  });
}

// ---------- kalender kerja: lihat dates.dart ----------

const annualQuota = 12;

/// Kuota tahunan efektif: dasar 12 hari dikurangi penyesuaian Super Admin
/// untuk karyawan & tahun tersebut. Penyesuaian hanya boleh mengurangi.
Future<int> annualQuotaFor(TxSession tx, String userId, int year) async {
  final rs = await tx.execute(Sql.named('''
    SELECT COALESCE(SUM(days),0) AS adj FROM leave_quota_adjustments
    WHERE user_id=@i::uuid AND year=@y
  '''), parameters: {'i': userId, 'y': year});
  final adj = (rs.first.toColumnMap()['adj'] as num).toInt();
  return (annualQuota + adj).clamp(0, annualQuota);
}

/// Pemakaian cuti tahunan pada satu tahun (berdasarkan tanggal mulai).
Future<({int used, int pending})> annualUsage(
  TxSession tx,
  String userId,
  int year,
) async {
  final rs = await tx.execute(Sql.named('''
    SELECT status, COALESCE(SUM(working_days),0) AS d FROM leave_requests
    WHERE user_id=@i::uuid AND type='annual' AND status IN ('approved','pending')
      AND start_date >= @s AND start_date < @e
    GROUP BY status
  '''), parameters: {
    'i': userId,
    's': '$year-01-01',
    'e': '${year + 1}-01-01',
  });
  var used = 0, pending = 0;
  for (final row in rs) {
    final m = row.toColumnMap();
    if (m['status'] == 'approved') {
      used = (m['d'] as num).toInt();
    } else {
      pending = (m['d'] as num).toInt();
    }
  }
  return (used: used, pending: pending);
}

/// Kuota + pemakaian satu karyawan pada satu tahun.
Future<({int quota, int used, int pending})> annualBalance(
  TxSession tx,
  String userId,
  int year,
) async {
  final use = await annualUsage(tx, userId, year);
  final quota = await annualQuotaFor(tx, userId, year);
  return (quota: quota, used: use.used, pending: use.pending);
}

/// Riwayat penyesuaian kuota (pengurangan oleh Super Admin) satu tahun.
Future<List<Map<String, dynamic>>> quotaAdjustmentsFor(
  TxSession tx,
  String userId,
  int year,
) async {
  final rows = await tx.execute(Sql.named('''
    SELECT id, days, note, created_by, created_at
    FROM leave_quota_adjustments
    WHERE user_id=@i::uuid AND year=@y
    ORDER BY created_at DESC
  '''), parameters: {'i': userId, 'y': year});
  return [
    for (final row in rows)
      {
        'id': (row.toColumnMap()['id'] as Object).toString(),
        'days': (row.toColumnMap()['days'] as num).toInt(),
        'note': (row.toColumnMap()['note'] ?? '').toString(),
        'createdBy': (row.toColumnMap()['created_by'] ?? '').toString(),
        'createdAt': isoUtc(row.toColumnMap()['created_at'] as DateTime),
      },
  ];
}

Map<String, dynamic> leaveJson(Map<String, dynamic> r) => {
      'id': (r['id'] as Object).toString(),
      'type': r['type'],
      'start': (r['start_date'] as DateTime).toIso8601String().substring(0, 10),
      'end': (r['end_date'] as DateTime).toIso8601String().substring(0, 10),
      'workingDays': r['working_days'],
      'reason': r['reason'],
      'status': r['status'],
      'submittedAt': isoUtc(r['submitted_at'] as DateTime),
      'attachment': r['attachment_name'] == null
          ? null
          : {
              'name': r['attachment_name'],
              'sizeBytes': r['attachment_size'],
              'key': r['attachment_key'],
            },
      'reviewedBy': r['reviewed_by'],
      'reviewedAt': isoUtcOpt(r['reviewed_at'] as DateTime?),
      'reviewerNote': r['reviewer_note'],
    };

Map<String, dynamic> overtimeJson(Map<String, dynamic> r) => {
      'id': (r['id'] as Object).toString(),
      'date': (r['date'] as DateTime).toIso8601String().substring(0, 10),
      'start': isoUtc(r['start_time'] as DateTime),
      'end': isoUtc(r['end_time'] as DateTime),
      'reason': r['reason'],
      'status': r['status'],
      'submittedAt': isoUtc(r['submitted_at'] as DateTime),
      'slot': (r['slot'] ?? 'single').toString(),
      'reviewedBy': r['reviewed_by'],
      'reviewedAt': isoUtcOpt(r['reviewed_at'] as DateTime?),
      'reviewerNote': r['reviewer_note'],
    };

const typeLabels = {
  'annual': 'Cuti tahunan',
  'permission': 'Izin',
  'sick': 'Sakit',
  'maternity': 'Cuti melahirkan',
};

Router leaveRouter(Db db, Config cfg) {
  final r = Router();

  Future<Map<String, dynamic>> me(Request req) async {
    final u = await authedUser(req, db, cfg);
    if (u == null) throw const _Http(401, 'Sesi berakhir. Silakan masuk kembali.');
    return u;
  }

  // ---------- saldo & riwayat ----------
  r.get('/leave/balance', (Request req) async {
    try {
      final u = await me(req);
      final year = nowWib().year;
      final payload = await db.pool.runTx((tx) async {
        final id = (u['id'] as Object).toString();
        final b = await annualBalance(tx, id, year);
        final adjustments = await quotaAdjustmentsFor(tx, id, year);
        final remaining = (b.quota - b.used).clamp(0, b.quota);
        final available = (remaining - b.pending).clamp(0, b.quota);
        return {
          'year': year,
          'baseQuota': annualQuota,
          'adjustment': b.quota - annualQuota,
          'quota': b.quota,
          'used': b.used,
          'pending': b.pending,
          'remaining': remaining,
          'available': available,
          'adjustments': adjustments,
        };
      });
      return json(payload);
    } on _Http catch (h) {
      return json({'message': h.message}, status: h.status);
    }
  });

  r.get('/leave/requests', (Request req) async {
    try {
      final actor = await me(req);
      final u = await reportTarget(
          db, actor, req.url.queryParameters['username']);
      final rows = await db.pool.runTx((tx) => tx.execute(Sql.named(
            'SELECT * FROM leave_requests WHERE user_id=@i::uuid ORDER BY submitted_at DESC',
          ), parameters: {'i': (u['id'] as Object).toString()}));
      return json({
        'requests': [
          for (final row in rows)
            leaveJson(row.toColumnMap().map((k, v) => MapEntry(k.toString(), v)))
        ]
      });
    } on _Http catch (h) {
      return json({'message': h.message}, status: h.status);
    }
  });

  // ---------- ajukan ----------
  r.post('/leave/requests', (Request req) async {
    try {
      final u = await me(req);
      final b = await readJson(req);
      final type = ((b['type'] ?? '') as String);
      if (!typeLabels.containsKey(type)) {
        throw const _Http(422, 'Jenis pengajuan tidak dikenal.');
      }
      final reason = ((b['reason'] ?? '') as String).trim();
      if (reason.length < 5) throw const _Http(422, 'Alasan minimal 5 karakter.');
      final today = dateOnly(nowWib());

      var s = DateTime.tryParse(((b['start'] ?? '') as String));
      var e = DateTime.tryParse(((b['end'] ?? '') as String));
      if (type == 'maternity') {
        // tanggal otomatis 3 bulan sejak hari pengajuan
        s = today;
        e = addMonths(today, 3);
      }
      if (s == null || e == null) throw const _Http(422, 'Tanggal tidak valid.');
      final ss = dateOnly(s);
      final ee = dateOnly(e);
      if (ee.isBefore(ss)) {
        throw const _Http(422, 'Tanggal selesai tidak boleh sebelum tanggal mulai.');
      }
      final maxBack = type == 'sick' ? 7 : 0;
      if (ss.isBefore(today.subtract(Duration(days: maxBack)))) {
        throw _Http(
            422,
            maxBack == 0
                ? '${typeLabels[type]} tidak bisa diajukan untuk tanggal yang sudah lewat.'
                : '${typeLabels[type]} paling lambat diajukan $maxBack hari setelah tanggal mulai.');
      }
      if (ee.isAfter(today.add(const Duration(days: 180)))) {
        throw const _Http(422, 'Pengajuan paling jauh 180 hari ke depan.');
      }
      // Cuti pribadi menghitung hari kalender, termasuk Sabtu/Minggu,
      // sehingga cuti akhir pekan tetap memotong kuota.
      final days = calendarDaysBetween(ss, ee);
      var attName = ((b['attachmentName'] ?? '') as String).trim();
      final attSize = (b['attachmentSize'] as num?)?.toInt();
      if (attName.length > 120) attName = attName.substring(0, 120);
      if (type == 'sick' && days >= 2 && attName.isEmpty) {
        throw const _Http(422, 'Sakit 2 hari atau lebih wajib melampirkan surat dokter.');
      }
      String? attOut;
      if (attName.isNotEmpty) {
        if ((attSize ?? 0) > 2 * 1024 * 1024) {
          throw const _Http(422, 'Ukuran lampiran maksimal 2 MB.');
        }
        final ext = attName.split('.').last.toLowerCase();
        if (!{'pdf', 'jpg', 'jpeg', 'png'}.contains(ext)) {
          throw const _Http(422, 'Lampiran harus PDF / JPG / PNG.');
        }
        attOut = attName;
      }
      // key S3 (bila klien upload via /uploads/presign): wajib milik sendiri
      var attKey = ((b['attachmentKey'] ?? '') as String).trim();
      if (attKey.isEmpty) attKey = '';
      if (attKey.isNotEmpty) {
        final uname = (u['username'] as String).toLowerCase();
        if (!attKey.startsWith('leave/$uname/')) {
          throw const _Http(422, 'Key lampiran tidak valid.');
        }
        final ext = attKey.split('.').last.toLowerCase();
        if (!{'pdf', 'jpg', 'jpeg', 'png'}.contains(ext)) {
          throw const _Http(422, 'Lampiran harus PDF / JPG / PNG.');
        }
        final s3 = storeOf(cfg);
        if (s3 != null && !await s3.exists(attKey)) {
          throw const _Http(422, 'Upload lampiran tidak ditemukan. Unggah ulang.');
        }
      }

      final created = await db.pool.runTx((tx) async {
        if (type == 'annual') {
          final year = nowWib().year;
          final b2 = await annualBalance(tx, (u['id'] as Object).toString(), year);
          final avail =
              ((b2.quota - b2.used).clamp(0, b2.quota) - b2.pending)
                  .clamp(0, b2.quota);
          if (days > avail) {
            throw _Http(422, 'Sisa cuti tahunan yang bisa diajukan $avail hari.');
          }
        }
        final clash = await tx.execute(Sql.named('''
          SELECT type, start_date, end_date, status FROM leave_requests
          WHERE user_id=@i::uuid AND status IN ('pending','approved')
            AND start_date<=@e AND end_date>=@s LIMIT 1
        '''), parameters: {
          'i': (u['id'] as Object).toString(),
          's': ss.toIso8601String().substring(0, 10),
          'e': ee.toIso8601String().substring(0, 10),
        });
        if (clash.isNotEmpty) {
          final m = clash.first.toColumnMap();
          final t = (typeLabels[m['type']] ?? '').toString().toLowerCase();
          throw _Http(400, 'Bertabrakan dengan pengajuan $t yang ${m['status']}.');
        }
        final ins = await tx.execute(Sql.named('''
          INSERT INTO leave_requests(user_id, type, start_date, end_date,
            working_days, reason, attachment_name, attachment_size, attachment_key)
          VALUES(@i::uuid, @t, @s, @e, @d, @r, @an, @as, @ak) RETURNING *
        '''), parameters: {
          'i': (u['id'] as Object).toString(),
          't': type,
          's': ss.toIso8601String().substring(0, 10),
          'e': ee.toIso8601String().substring(0, 10),
          'd': days,
          'r': reason,
          'an': attOut,
          'as': attOut == null ? null : attSize,
          'ak': attKey.isEmpty ? null : attKey,
        });
        final row = ins.first.toColumnMap().map((k, v) => MapEntry(k.toString(), v));
        for (final rev in await reviewersFor(
            tx, u['username'] as String, u['role'] as String)) {
          await notifyTx(tx, rev['username'] as String,
              kind: 'reviewRequested',
              title: 'Pengajuan ${typeLabels[type]!.toLowerCase()} baru',
              body: '${u['full_name']} mengajukan ${typeLabels[type]!.toLowerCase()} '
                  '($days hari).',
              refType: 'leave',
              refId: (row['id'] as Object).toString());
        }
        return row;
      });
      return json(leaveJson(created), status: 201);
    } on _Http catch (h) {
      return json({'message': h.message}, status: h.status);
    }
  });

  r.post('/leave/requests/<id>/cancel', (Request req, String id) async {
    try {
      final u = await me(req);
      final row = await db.pool.runTx((tx) async {
        final upd = await tx.execute(Sql.named('''
          UPDATE leave_requests SET status='cancelled'
          WHERE id=@i::uuid AND user_id=@u::uuid AND status='pending' RETURNING *
        '''), parameters: {'i': id, 'u': (u['id'] as Object).toString()});
        if (upd.isEmpty) {
          throw const _Http(404, 'Pengajuan tidak ditemukan atau sudah diproses.');
        }
        return upd.first.toColumnMap().map((k, v) => MapEntry(k.toString(), v));
      });
      return json(leaveJson(row));
    } on _Http catch (h) {
      return json({'message': h.message}, status: h.status);
    }
  });

  // ---------- antrean persetujuan ----------
  r.get('/leave/queue', (Request req) async {
    try {
      final actor = await me(req);
      if (!isManagerLike(actor['role'] as String)) {
        throw const _Http(403, 'Hanya Manager dan Super Admin yang dapat memproses pengajuan.');
      }
      final rows = await db.pool.runTx((tx) => tx.execute(Sql.named('''
        SELECT l.*, u.username, u.full_name AS efn, u.role AS urel
        FROM leave_requests l JOIN users u ON u.id=l.user_id
        WHERE l.status<>'cancelled' AND u.username<>@me AND u.active
        ORDER BY l.submitted_at
      '''), parameters: {
        'me': actor['username'],
      }));
      final pending = <Map<String, dynamic>>[];
      final done = <Map<String, dynamic>>[];
      for (final row in rows) {
        final m = row.toColumnMap().map((k, v) => MapEntry(k.toString(), v));
        if (!canManageRole(actor['role'] as String, (m['urel'] ?? 'staff') as String)) {
          continue;
        }
        final year = nowWib().year;
        final bal = await db.pool.runTx((tx) =>
            annualBalance(tx, (m['user_id'] as Object).toString(), year));
        final item = {
          'employee': {'username': m['username'], 'fullName': m['efn']},
          'request': leaveJson(m),
          'balance': {
            'year': year,
            'quota': bal.quota,
            'used': bal.used,
            'pending': bal.pending,
          },
        };
        ((m['status'] == 'pending' ? pending : done)).add(item);
      }
      return json({
        'queue': [...pending, ...done.reversed]
      });
    } on _Http catch (h) {
      return json({'message': h.message}, status: h.status);
    }
  });

  r.post('/leave/requests/<id>/review', (Request req, String id) async {
    try {
      final actor = await me(req);
      if (!isManagerLike(actor['role'] as String)) {
        throw const _Http(403, 'Hanya Manager dan Super Admin yang dapat memproses pengajuan.');
      }
      final b = await readJson(req);
      final approve = b['approve'] == true;
      final note = ((b['note'] ?? '') as String).trim();
      if (!approve && note.length < 5) {
        throw const _Http(422, 'Tulis alasan penolakan minimal 5 karakter.');
      }
      if (note.length > 300) {
        throw const _Http(422, 'Catatan maksimal 300 karakter.');
      }
      final done = await db.pool.runTx((tx) async {
        final cur = await tx.execute(Sql.named('''
          SELECT l.*, u.username, u.full_name AS efn, u.role AS urel
          FROM leave_requests l JOIN users u ON u.id=l.user_id
          WHERE l.id=@i::uuid'''), parameters: {'i': id});
        if (cur.isEmpty) throw const _Http(404, 'Pengajuan tidak ditemukan.');
        final m = cur.first.toColumnMap().map((k, v) => MapEntry(k.toString(), v));
        if (m['status'] != 'pending') {
          throw _Http(400, 'Pengajuan ini sudah ${m['status']}. Muat ulang untuk melihat status terbaru.');
        }
        if (m['username'] == actor['username']) {
          throw const _Http(403, 'Anda tidak dapat memproses pengajuan Anda sendiri.');
        }
        if (!canManageRole(actor['role'] as String, (m['urel'] ?? 'staff') as String)) {
          throw const _Http(403, 'Anda tidak berhak memproses pengajuan karyawan ini.');
        }
        final year = nowWib().year;
        if (approve && m['type'] == 'annual') {
          final bal = await annualBalance(
              tx, (m['user_id'] as Object).toString(), year);
          final remain = (bal.quota - bal.used).clamp(0, bal.quota);
          if ((m['working_days'] as int) > remain) {
            throw _Http(400,
                'Sisa cuti tahunan ${m['efn']} tinggal $remain hari, tidak cukup untuk ${m['working_days']} hari.');
          }
        }
        final upd = await tx.execute(Sql.named('''
          UPDATE leave_requests SET status=@s, reviewed_by=@b, reviewed_at=now(), reviewer_note=@n
          WHERE id=@i::uuid RETURNING *
        '''), parameters: {
          's': approve ? 'approved' : 'rejected',
          'b': actor['full_name'],
          'n': note.isEmpty ? null : note,
          'i': id,
        });
        final rm = upd.first.toColumnMap().map((k, v) => MapEntry(k.toString(), v));
        await markReviewHandled(tx, 'leave', id);
        if (m['username'] != actor['username']) {
        await notifyTx(tx, m['username'] as String,
            kind: approve ? 'leaveApproved' : 'leaveRejected',
            title: approve ? 'Cuti disetujui' : 'Cuti ditolak',
            body: approve
                ? '${typeLabels[m['type']]} disetujui oleh ${actor['full_name']}.'
                : '${typeLabels[m['type']]} ditolak oleh ${actor['full_name']}'
                    '${note.isEmpty ? '.' : ': "$note"'}',
            refType: 'leave',
            refId: id);
        }
        final bal = await annualBalance(
            tx, (m['user_id'] as Object).toString(), year);
        return {
          'employee': {'username': m['username'], 'fullName': m['efn']},
          'request': leaveJson(rm),
          'balance': {
            'year': year,
            'quota': bal.quota,
            'used': bal.used,
            'pending': bal.pending,
          },
        };
      });
      return json(done);
    } on _Http catch (h) {
      return json({'message': h.message}, status: h.status);
    }
  });

  // ---------- cuti bersama ----------
  r.post('/leave/collective', (Request req) async {
    try {
      final actor = await me(req);
      if (actor['role'] != 'superadmin') {
        throw const _Http(403, 'Hanya Super Admin yang dapat memotong cuti bersama.');
      }
      final b = await readJson(req);
      final s = DateTime.tryParse(((b['start'] ?? '') as String));
      final e = DateTime.tryParse(((b['end'] ?? '') as String));
      final reason = ((b['reason'] ?? '') as String).trim();
      if (s == null || e == null || e.isBefore(s)) {
        throw const _Http(422, 'Tanggal selesai tidak boleh sebelum tanggal mulai.');
      }
      if (workingDaysBetween(s, e) == 0) {
        throw const _Http(422, 'Rentang tanggal hanya berisi hari libur akhir pekan.');
      }
      if (reason.length < 5) throw const _Http(422, 'Alasan minimal 5 karakter.');
      final names = [
        for (final v in ((b['usernames'] as List?) ?? []))
          (v as String).trim().toLowerCase()
      ].where((v) => v.isNotEmpty).toSet().toList();
      if (names.isEmpty) throw const _Http(422, 'Pilih minimal satu karyawan.');

      final results = <Map<String, dynamic>>[];
      for (final name in names) {
        final item = await db.pool.runTx((tx) async {
          final acc = await tx.execute(
              Sql.named('SELECT * FROM users WHERE username=@u'),
              parameters: {'u': name});
          if (acc.isEmpty || acc.first.toColumnMap()['active'] != true) {
            return {
              'employee': {'username': name, 'fullName': name},
              'days': 0,
              'skipped': 'Akun tidak ditemukan atau nonaktif.',
            };
          }
          final a = acc.first.toColumnMap().map((k, v) => MapEntry(k.toString(), v));
          // tanggal yg sudah tercakup cuti tahunan yg disetujui -> lewati
          final covered = await tx.execute(Sql.named('''
            SELECT start_date, end_date FROM leave_requests
            WHERE user_id=@i::uuid AND type='annual' AND status='approved'
              AND start_date<=@e AND end_date>=@s
          '''), parameters: {
            'i': (a['id'] as Object).toString(),
            's': dateOnly(s).toIso8601String().substring(0, 10),
            'e': dateOnly(e).toIso8601String().substring(0, 10),
          });
          var day = dateOnly(s);
          final last = dateOnly(e);
          var effective = 0;
          while (!day.isAfter(last)) {
            if (!isWeekend(day)) {
              var hit = false;
              for (final row in covered) {
                final m = row.toColumnMap();
                if (!day.isBefore(dateOnly(m['start_date'] as DateTime)) &&
                    !day.isAfter(dateOnly(m['end_date'] as DateTime))) {
                  hit = true;
                  break;
                }
              }
              if (!hit) effective++;
            }
            day = DateTime(day.year, day.month, day.day + 1);
          }
          if (effective == 0) {
            return {
              'employee': {'username': a['username'], 'fullName': a['full_name']},
              'days': 0,
              'skipped': 'Sudah tercakup cuti yang disetujui.',
            };
          }
          await tx.execute(Sql.named('''
            INSERT INTO leave_requests(user_id, type, start_date, end_date,
              working_days, reason, status, reviewed_by, reviewed_at)
            VALUES(@i::uuid, 'annual', @s, @e, @d, @r, 'approved', @b, now())
          '''), parameters: {
            'i': (a['id'] as Object).toString(),
            's': dateOnly(s).toIso8601String().substring(0, 10),
            'e': dateOnly(e).toIso8601String().substring(0, 10),
            'd': effective,
            'r': reason,
            'b': actor['full_name'],
          });
          final year = dateOnly(s).year;
          final bal = await annualBalance(
              tx, (a['id'] as Object).toString(), year);
          final remain = (bal.quota - bal.used).clamp(0, bal.quota);
          await notifyTx(tx, a['username'] as String,
              kind: 'collectiveLeaveApplied',
              title: 'Cuti bersama: $effective hari terpotong',
              body: '$reason memotong $effective hari cuti tahunan Anda. Sisa $remain hari.');
          return {
            'employee': {'username': a['username'], 'fullName': a['full_name']},
            'days': effective,
            'skipped': null,
          };
        });
        results.add(item);
      }
      return json({'results': results});
    } on _Http catch (h) {
      return json({'message': h.message}, status: h.status);
    }
  });

  // ---------- kuota cuti per karyawan (Super Admin) ----------
  //
  // Berbeda dari cuti bersama: penyesuaian ini menyasar satu karyawan dan
  // hanya boleh MENGURANGI kuota tahunannya (mis. sisa cuti tahun lalu yang
  // sudah hangus, atau sanksi administratif).
  Future<Map<String, dynamic>?> targetOf(TxSession tx, String username) async {
    final rows = await tx.execute(
      Sql.named('SELECT * FROM users WHERE username=@u'),
      parameters: {'u': username.trim().toLowerCase()},
    );
    return rows.isEmpty ? null : rows.first.toColumnMap().map(
          (k, v) => MapEntry(k.toString(), v),
        );
  }

  Future<Map<String, dynamic>> quotaPayload(
    TxSession tx,
    Map<String, dynamic> target,
    int year,
  ) async {
    final id = (target['id'] as Object).toString();
    final bal = await annualBalance(tx, id, year);
    final remain = (bal.quota - bal.used).clamp(0, bal.quota);
    final rows = await tx.execute(Sql.named('''
      SELECT id, days, note, created_by, created_at
      FROM leave_quota_adjustments
      WHERE user_id=@i::uuid AND year=@y
      ORDER BY created_at DESC
    '''), parameters: {'i': id, 'y': year});
    return {
      'employee': {
        'username': target['username'],
        'fullName': target['full_name'],
      },
      'year': year,
      'baseQuota': annualQuota,
      'adjustment': bal.quota - annualQuota,
      'quota': bal.quota,
      'used': bal.used,
      'pending': bal.pending,
      'remaining': remain,
      'available': (remain - bal.pending).clamp(0, bal.quota),
      'adjustments': [
        for (final row in rows)
          {
            'id': (row.toColumnMap()['id'] as Object).toString(),
            'days': (row.toColumnMap()['days'] as num).toInt(),
            'note': (row.toColumnMap()['note'] ?? '').toString(),
            'createdBy': (row.toColumnMap()['created_by'] ?? '').toString(),
            'createdAt':
                isoUtc(row.toColumnMap()['created_at'] as DateTime),
          },
      ],
    };
  }

  Future<Map<String, dynamic>> requireSuperadmin(Request req) async {
    final actor = await me(req);
    if (actor['role'] != 'superadmin') {
      throw const _Http(
          403, 'Hanya Super Admin yang dapat menyesuaikan kuota cuti.');
    }
    return actor;
  }

  int yearOf(Request req, [Map<String, dynamic>? body]) {
    final raw = (body?['year'] ?? req.url.queryParameters['year'] ?? '')
        .toString()
        .trim();
    final year = raw.isEmpty ? nowWib().year : int.tryParse(raw);
    if (year == null || year < 2000 || year > 2100) {
      throw const _Http(422, 'Tahun tidak valid.');
    }
    return year;
  }

  // Potong kuota cuti tahunan banyak karyawan sekaligus (Super Admin).
  // Didaftarkan SEBELUM /leave/quota/<username> agar tidak tertangkap
  // sebagai username "bulk".
  r.post('/leave/quota/bulk', (Request req) async {
    try {
      final actor = await requireSuperadmin(req);
      final b = await readJson(req);
      final year = yearOf(req, b);
      final days = (b['days'] as num?)?.toInt();
      final note = ((b['note'] ?? '') as Object).toString().trim();
      if (days == null || days >= 0) {
        throw const _Http(422, 'Penyesuaian hanya boleh mengurangi (angka negatif).');
      }
      if (days < -365) {
        throw const _Http(422, 'Pengurangan maksimal 365 hari.');
      }
      if (note.length < 5) {
        throw const _Http(422, 'Catatan wajib diisi minimal 5 karakter.');
      }
      if (note.length > 300) {
        throw const _Http(422, 'Catatan maksimal 300 karakter.');
      }
      final names = [
        for (final v in ((b['usernames'] as List?) ?? []))
          (v as String).trim().toLowerCase()
      ].where((v) => v.isNotEmpty).toSet().toList();
      if (names.isEmpty) throw const _Http(422, 'Pilih minimal satu karyawan.');

      // Satu batch agar semua potongan bisa dibatalkan sekaligus.
      final batchId = newJti();
      final results = <Map<String, dynamic>>[];
      for (final name in names) {
        final item = await db.pool.runTx((tx) async {
          final target = await targetOf(tx, name);
          if (target == null || target['active'] != true) {
            return {
              'employee': {'username': name, 'fullName': name},
              'days': 0,
              'skipped': 'Akun tidak ditemukan atau nonaktif.',
            };
          }
          final id = (target['id'] as Object).toString();
          final fullName = (target['full_name'] ?? name).toString();
          final bal = await annualBalance(tx, id, year);
          final next = bal.quota + days;
          if (next < 0) {
            return {
              'employee': {'username': target['username'], 'fullName': fullName},
              'days': 0,
              'skipped': 'Kuota tidak boleh negatif. Kuota saat ini ${bal.quota} hari.',
            };
          }
          if (next < bal.used) {
            return {
              'employee': {'username': target['username'], 'fullName': fullName},
              'days': 0,
              'skipped': 'Kuota tidak boleh di bawah cuti terpakai (${bal.used} hari).',
            };
          }
          await tx.execute(Sql.named('''
            INSERT INTO leave_quota_adjustments(user_id, year, days, note, created_by, batch_id)
            VALUES(@i::uuid, @y, @d, @n, @by, @b::uuid)
          '''), parameters: {
            'i': id,
            'y': year,
            'd': days,
            'n': note,
            'by': (actor['username'] ?? '').toString(),
            'b': batchId,
          });
          final remain = (next - bal.used).clamp(0, next);
          await notifyTx(tx, (target['username'] as Object).toString(),
              kind: 'leaveQuotaAdjusted',
              title: 'Kuota cuti dikurangi ${-days} hari',
              body: '$note. Sisa $remain hari.');
          return {
            'employee': {'username': target['username'], 'fullName': fullName},
            'days': -days,
            'skipped': null,
          };
        });
        results.add(item);
      }
      return json({'results': results, 'batchId': batchId});
    } on _Http catch (h) {
      return json({'message': h.message}, status: h.status);
    }
  });

  // Daftar batch potong kuota massal untuk dibatalkan sekaligus.
  r.get('/leave/quota/batches', (Request req) async {
    try {
      await requireSuperadmin(req);
      final rows = await db.pool.execute(Sql.named('''
        SELECT a.batch_id, a.year, MIN(a.note) AS note, MIN(a.days) AS days,
               MIN(a.created_by) AS created_by, MIN(a.created_at) AS created_at,
               COUNT(*)::int AS count,
               STRING_AGG(u.full_name, ', ' ORDER BY u.full_name) AS names
        FROM leave_quota_adjustments a
        JOIN users u ON u.id = a.user_id
        WHERE a.batch_id IS NOT NULL
        GROUP BY a.batch_id, a.year
        ORDER BY MIN(a.created_at) DESC
        LIMIT 30
      '''));
      return json({
        'batches': [
          for (final row in rows)
            () {
              final m = row.toColumnMap();
              return {
                'batchId': (m['batch_id'] as Object).toString(),
                'year': (m['year'] as num).toInt(),
                'note': (m['note'] ?? '').toString(),
                'days': (m['days'] as num).toInt(),
                'createdBy': (m['created_by'] ?? '').toString(),
                'createdAt': isoUtc(m['created_at'] as DateTime),
                'count': (m['count'] as num).toInt(),
                'names': (m['names'] ?? '').toString(),
              };
            }(),
        ],
      });
    } on _Http catch (h) {
      return json({'message': h.message}, status: h.status);
    }
  });

  // Batalkan semua pengurangan kuota dalam satu batch.
  r.post('/leave/quota/batches/<batchId>/cancel',
      (Request req, String batchId) async {
    try {
      await requireSuperadmin(req);
      if (!RegExp(r'^[0-9a-fA-F-]{36}$').hasMatch(batchId)) {
        throw const _Http(404, 'Potongan massal tidak ditemukan.');
      }
      final removed = await db.pool.runTx((tx) async {
        final rows = await tx.execute(Sql.named('''
          SELECT a.id, a.user_id, a.days, a.year, u.username
          FROM leave_quota_adjustments a
          JOIN users u ON u.id = a.user_id
          WHERE a.batch_id = @b::uuid
        '''), parameters: {'b': batchId});
        if (rows.isEmpty) {
          throw const _Http(404, 'Potongan massal tidak ditemukan.');
        }
        await tx.execute(Sql.named(
          'DELETE FROM leave_quota_adjustments WHERE batch_id = @b::uuid'),
          parameters: {'b': batchId});
        for (final row in rows) {
          final m = row.toColumnMap();
          final uid = (m['user_id'] as Object).toString();
          final year = (m['year'] as num).toInt();
          final days = (m['days'] as num).toInt();
          final username = (m['username'] ?? '').toString();
          final bal = await annualBalance(tx, uid, year);
          final remain = (bal.quota - bal.used).clamp(0, bal.quota);
          await notifyTx(tx, username,
              kind: 'leaveQuotaAdjusted',
              title: 'Kuota cuti dikembalikan ${-days} hari',
              body: 'Pemotongan kuota cuti dibatalkan oleh admin. Sisa $remain hari.');
        }
        return rows.length;
      });
      return json({'removed': removed});
    } on _Http catch (h) {
      return json({'message': h.message}, status: h.status);
    }
  });

  // Rekap kuota cuti tahunan semua karyawan aktif (Super Admin), untuk
  // ditampilkan sekaligus di halaman Cuti bersama / Potong kuota.
  r.get('/leave/quotas', (Request req) async {
    try {
      await requireSuperadmin(req);
      final year = yearOf(req);
      final rows = await db.pool.execute(Sql.named('''
        SELECT u.username, u.full_name, u.division, d.label AS division_label,
               COALESCE(adj.adj, 0) AS adj,
               COALESCE(lv.used, 0) AS used,
               COALESCE(lv.pending, 0) AS pending
        FROM users u
        LEFT JOIN divisions d ON d.code = u.division
        LEFT JOIN (
          SELECT user_id, SUM(days) AS adj
          FROM leave_quota_adjustments
          WHERE year = @y
          GROUP BY user_id
        ) adj ON adj.user_id = u.id
        LEFT JOIN (
          SELECT user_id,
                 SUM(CASE WHEN status='approved' THEN working_days ELSE 0 END) AS used,
                 SUM(CASE WHEN status='pending' THEN working_days ELSE 0 END) AS pending
          FROM leave_requests
          WHERE type='annual' AND status IN ('approved','pending')
            AND start_date >= @s AND start_date < @e
          GROUP BY user_id
        ) lv ON lv.user_id = u.id
        WHERE u.active = true
        ORDER BY u.full_name ASC
      '''), parameters: {
        'y': year,
        's': '$year-01-01',
        'e': '${year + 1}-01-01',
      });
      return json({
        'year': year,
        'employees': [
          for (final row in rows)
            () {
              final m = row.toColumnMap();
              final adj = (m['adj'] as num).toInt();
              final quota = (annualQuota + adj).clamp(0, annualQuota);
              final used = (m['used'] as num).toInt();
              final pending = (m['pending'] as num).toInt();
              final remaining = (quota - used).clamp(0, quota);
              final available = (remaining - pending).clamp(0, quota);
              return {
                'username': m['username'],
                'fullName': m['full_name'],
                'division': m['division'],
                'divisionLabel': m['division_label'] ?? m['division'],
                'baseQuota': annualQuota,
                'adjustment': quota - annualQuota,
                'quota': quota,
                'used': used,
                'pending': pending,
                'remaining': remaining,
                'available': available,
              };
            }(),
        ],
      });
    } on _Http catch (h) {
      return json({'message': h.message}, status: h.status);
    }
  });

  r.get('/leave/quota/<username>', (Request req, String username) async {
    try {
      await requireSuperadmin(req);
      final year = yearOf(req);
      final payload = await db.pool.runTx((tx) async {
        final target = await targetOf(tx, username);
        if (target == null) throw const _Http(404, 'Karyawan tidak ditemukan.');
        return quotaPayload(tx, target, year);
      });
      return json(payload);
    } on _Http catch (h) {
      return json({'message': h.message}, status: h.status);
    }
  });

  r.post('/leave/quota/<username>', (Request req, String username) async {
    try {
      final actor = await requireSuperadmin(req);
      final b = await readJson(req);
      final year = yearOf(req, b);
      final days = (b['days'] as num?)?.toInt();
      final note = ((b['note'] ?? '') as Object).toString().trim();
      if (days == null || days >= 0) {
        throw const _Http(422, 'Penyesuaian hanya boleh mengurangi (angka negatif).');
      }
      if (days < -365) {
        throw const _Http(422, 'Pengurangan maksimal 365 hari.');
      }
      if (note.length < 5) {
        throw const _Http(422, 'Tulis alasan minimal 5 karakter.');
      }
      if (note.length > 300) {
        throw const _Http(422, 'Alasan maksimal 300 karakter.');
      }
      final payload = await db.pool.runTx((tx) async {
        final target = await targetOf(tx, username);
        if (target == null) throw const _Http(404, 'Karyawan tidak ditemukan.');
        final id = (target['id'] as Object).toString();
        final bal = await annualBalance(tx, id, year);
        final next = bal.quota + days;
        if (next < 0) {
          throw _Http(422,
              'Kuota tidak boleh negatif. Kuota saat ini ${bal.quota} hari.');
        }
        if (next < bal.used) {
          throw _Http(422,
              'Kuota tidak boleh di bawah cuti terpakai (${bal.used} hari).');
        }
        await tx.execute(Sql.named('''
          INSERT INTO leave_quota_adjustments(user_id, year, days, note, created_by)
          VALUES(@i::uuid, @y, @d, @n, @by)
        '''), parameters: {
          'i': id,
          'y': year,
          'd': days,
          'n': note,
          'by': (actor['username'] ?? '').toString(),
        });
        final remain = (next - bal.used).clamp(0, next);
        await notifyTx(tx, (target['username'] as Object).toString(),
            kind: 'leaveQuotaAdjusted',
            title: 'Kuota cuti dikurangi ${-days} hari',
            body: '$note. Sisa $remain hari.');
        return quotaPayload(tx, target, year);
      });
      return json(payload, status: 201);
    } on _Http catch (h) {
      return json({'message': h.message}, status: h.status);
    }
  });

  r.delete('/leave/quota/adjustments/<id>',
      (Request req, String id) async {
    try {
      await requireSuperadmin(req);
      if (!RegExp(r'^[0-9a-fA-F-]{36}$').hasMatch(id)) {
        throw const _Http(404, 'Penyesuaian tidak ditemukan.');
      }
      await db.pool.runTx((tx) async {
        final rows = await tx.execute(
          Sql.named('DELETE FROM leave_quota_adjustments WHERE id=@i::uuid RETURNING id'),
          parameters: {'i': id},
        );
        if (rows.isEmpty) {
          throw const _Http(404, 'Penyesuaian tidak ditemukan.');
        }
      });
      return json({'ok': true});
    } on _Http catch (h) {
      return json({'message': h.message}, status: h.status);
    }
  });

  r.delete('/leave/requests/<id>', (Request req, String id) async {
    try {
      final actor = await me(req);
      if (actor['role'] != 'superadmin') {
        throw const _Http(403, 'Hanya Super Admin yang dapat menghapus riwayat.');
      }
      await db.pool.runTx((tx) async {
        final cur = await tx.execute(Sql.named(
            'SELECT 1 FROM leave_requests WHERE id=@i::uuid'), parameters: {'i': id});
        if (cur.isEmpty) throw const _Http(404, 'Pengajuan tidak ditemukan.');
        await tx.execute(Sql.named(
            'DELETE FROM leave_requests WHERE id=@i::uuid'), parameters: {'i': id});
      });
      return json({'ok': true});
    } on _Http catch (h) {
      return json({'message': h.message}, status: h.status);
    }
  });

  return r;
}

Router overtimeRouter(Db db, Config cfg) {
  final r = Router();

  Future<Map<String, dynamic>> me(Request req) async {
    final u = await authedUser(req, db, cfg);
    if (u == null) throw const _Http(401, 'Sesi berakhir. Silakan masuk kembali.');
    return u;
  }

  r.get('/overtime/requests', (Request req) async {
    try {
      final actor = await me(req);
      final u = await reportTarget(
          db, actor, req.url.queryParameters['username']);
      final rows = await db.pool.runTx((tx) => tx.execute(Sql.named(
            'SELECT * FROM overtime_requests WHERE user_id=@i::uuid ORDER BY submitted_at DESC',
          ), parameters: {'i': (u['id'] as Object).toString()}));
      return json({
        'requests': [
          for (final row in rows)
            overtimeJson(row.toColumnMap().map((k, v) => MapEntry(k.toString(), v)))
        ]
      });
    } on _Http catch (h) {
      return json({'message': h.message}, status: h.status);
    }
  });

  r.post('/overtime/requests', (Request req) async {
    try {
      final u = await me(req);
      final b = await readJson(req);
      final day = dateOnly(DateTime.tryParse(((b['date'] ?? '') as String)) ?? DateTime(1970));
      final s = DateTime.tryParse(((b['start'] ?? '') as String));
      final e = DateTime.tryParse(((b['end'] ?? '') as String));
      final reason = ((b['reason'] ?? '') as String).trim();
      final today = dateOnly(nowWib());
      if (day.isAfter(today)) {
        throw const _Http(422, 'Lembur diajukan setelah dikerjakan, bukan sebelumnya.');
      }
      if (today.difference(day).inDays > 30) {
        throw const _Http(422, 'Lembur hanya bisa diajukan untuk 30 hari terakhir.');
      }
      // Produksi Mutiari: Minggu memakai slot 'sunday' tanpa jam. Hari lain
      // memakai dua slot pagi/malam. Divisi lain tetap satu slot biasa.
      final isProduksiMutiari =
          normalizedDivision(u['division']) == 'produksimutiari';
      final isSunday = day.weekday == DateTime.sunday;
      final sundayOvertime = isProduksiMutiari && isSunday;
      final rawSlot = (b['slot'] ?? '').toString().trim().toLowerCase();
      late final String slot;
      late final DateTime ss;
      late final DateTime ee;
      if (sundayOvertime) {
        if (rawSlot.isNotEmpty && rawSlot != 'sunday') {
          throw const _Http(422, 'Lembur Minggu tidak memakai slot pagi/malam.');
        }
        slot = 'sunday';
        ss = DateTime.utc(day.year, day.month, day.day);
        ee = ss;
      } else {
        if (s == null || e == null || !e.isAfter(s)) {
          throw const _Http(422, 'Jam selesai harus setelah jam mulai pada tanggal yang sama.');
        }
        ss = wibWallClockToUtc(day, s.hour, s.minute);
        ee = wibWallClockToUtc(day, e.hour, e.minute);
        if (ee.difference(ss).inMinutes < 60) {
          throw const _Http(422, 'Durasi lembur minimal 60 menit (1 jam).');
        }
        if (isProduksiMutiari) {
          if (rawSlot != 'morning' && rawSlot != 'evening') {
            throw const _Http(422, 'Pilih lembur pagi atau lembur malam.');
          }
          slot = rawSlot;
        } else {
          slot = 'single';
        }
      }
      if (reason.length < 10) {
        throw const _Http(422, 'Keterangan minimal 10 karakter.');
      }
      final slotLabel = switch (slot) {
        'morning' => 'pagi',
        'evening' => 'malam',
        'sunday' => 'Minggu',
        _ => '',
      };
      final created = await db.pool.runTx((tx) async {
        final clash = await tx.execute(Sql.named('''
          SELECT type FROM leave_requests WHERE user_id=@i::uuid
            AND status IN ('pending','approved') AND start_date<=@d AND end_date>=@d LIMIT 1
        '''), parameters: {
          'i': (u['id'] as Object).toString(),
          'd': day.toIso8601String().substring(0, 10),
        });
        if (clash.isNotEmpty) {
          final t = (typeLabels[clash.first.toColumnMap()['type']] ?? '').toString().toLowerCase();
          throw _Http(400, 'Tanggal ini tercakup pengajuan $t. Lembur tidak bisa diajukan.');
        }
        final dup = await tx.execute(Sql.named('''
          SELECT status FROM overtime_requests WHERE user_id=@i::uuid AND date=@d
            AND slot=@slot AND status IN ('pending','approved') LIMIT 1
        '''), parameters: {
          'i': (u['id'] as Object).toString(),
          'd': day.toIso8601String().substring(0, 10),
          'slot': slot,
        });
        if (dup.isNotEmpty) {
          final status = (dup.first.toColumnMap()['status'] as String?) ?? '';
          final suffix = status == 'approved' ? 'sudah disetujui' : 'masih menunggu persetujuan';
          throw _Http(400, slotLabel.isEmpty
              ? 'Lembur pada tanggal ini sudah diajukan dan $suffix.'
              : 'Lembur $slotLabel pada tanggal ini sudah diajukan dan $suffix.');
        }
        final ins = await tx.execute(Sql.named('''
          INSERT INTO overtime_requests(user_id, date, start_time, end_time, reason, slot)
          VALUES(@i::uuid, @d, @s, @e, @r, @slot) RETURNING *
        '''), parameters: {
          'i': (u['id'] as Object).toString(),
          'd': day.toIso8601String().substring(0, 10),
          's': ss.toUtc().toIso8601String(),
          'e': ee.toUtc().toIso8601String(),
          'r': reason,
          'slot': slot,
        });
        final row = ins.first.toColumnMap().map((k, v) => MapEntry(k.toString(), v));
        for (final rev in await reviewersFor(
            tx, u['username'] as String, u['role'] as String)) {
          await notifyTx(tx, rev['username'] as String,
              kind: 'reviewRequested',
              title: 'Pengajuan lembur baru',
              body: '${u['full_name']} mengajukan lembur.',
              refType: 'overtime',
              refId: (row['id'] as Object).toString());
        }
        return row;
      });
      return json(overtimeJson(created), status: 201);
    } on _Http catch (h) {
      return json({'message': h.message}, status: h.status);
    }
  });

  r.post('/overtime/requests/<id>/cancel', (Request req, String id) async {
    try {
      final u = await me(req);
      final row = await db.pool.runTx((tx) async {
        final upd = await tx.execute(Sql.named('''
          UPDATE overtime_requests SET status='cancelled'
          WHERE id=@i::uuid AND user_id=@u::uuid AND status='pending' RETURNING *
        '''), parameters: {'i': id, 'u': (u['id'] as Object).toString()});
        if (upd.isEmpty) {
          throw const _Http(404, 'Pengajuan lembur tidak ditemukan atau sudah diproses.');
        }
        return upd.first.toColumnMap().map((k, v) => MapEntry(k.toString(), v));
      });
      return json(overtimeJson(row));
    } on _Http catch (h) {
      return json({'message': h.message}, status: h.status);
    }
  });

  r.get('/overtime/queue', (Request req) async {
    try {
      final actor = await me(req);
      if (!isManagerLike(actor['role'] as String)) {
        throw const _Http(403, 'Hanya Manager dan Super Admin yang dapat memproses pengajuan.');
      }
      final rows = await db.pool.runTx((tx) => tx.execute(Sql.named('''
        SELECT o.*, u.username, u.full_name AS efn, u.role AS urel
        FROM overtime_requests o JOIN users u ON u.id=o.user_id
        WHERE o.status<>'cancelled' AND u.username<>@me AND u.active
        ORDER BY o.submitted_at
      '''), parameters: {
        'me': actor['username'],
      }));
      final pending = <Map<String, dynamic>>[];
      final done = <Map<String, dynamic>>[];
      for (final row in rows) {
        final m = row.toColumnMap().map((k, v) => MapEntry(k.toString(), v));
        if (!canManageRole(actor['role'] as String, (m['urel'] ?? 'staff') as String)) continue;
        final item = {
          'employee': {'username': m['username'], 'fullName': m['efn']},
          'request': overtimeJson(m),
        };
        ((m['status'] == 'pending' ? pending : done)).add(item);
      }
      return json({
        'queue': [...pending, ...done.reversed]
      });
    } on _Http catch (h) {
      return json({'message': h.message}, status: h.status);
    }
  });

  r.post('/overtime/requests/<id>/review', (Request req, String id) async {
    try {
      final actor = await me(req);
      if (!isManagerLike(actor['role'] as String)) {
        throw const _Http(403, 'Hanya Manager dan Super Admin yang dapat memproses pengajuan.');
      }
      final b = await readJson(req);
      final approve = b['approve'] == true;
      final note = ((b['note'] ?? '') as String).trim();
      if (!approve && note.length < 5) {
        throw const _Http(422, 'Tulis alasan penolakan minimal 5 karakter.');
      }
      if (note.length > 300) {
        throw const _Http(422, 'Catatan maksimal 300 karakter.');
      }
      final done = await db.pool.runTx((tx) async {
        final cur = await tx.execute(Sql.named('''
          SELECT o.*, u.username, u.full_name AS efn, u.role AS urel
          FROM overtime_requests o JOIN users u ON u.id=o.user_id
          WHERE o.id=@i::uuid'''), parameters: {'i': id});
        if (cur.isEmpty) throw const _Http(404, 'Pengajuan lembur tidak ditemukan.');
        final m = cur.first.toColumnMap().map((k, v) => MapEntry(k.toString(), v));
        if (m['status'] != 'pending') {
          throw _Http(400, 'Pengajuan ini sudah ${m['status']}. Muat ulang untuk melihat status terbaru.');
        }
        if (m['username'] == actor['username']) {
          throw const _Http(403, 'Anda tidak dapat memproses pengajuan Anda sendiri.');
        }
        if (!canManageRole(actor['role'] as String, (m['urel'] ?? 'staff') as String)) {
          throw const _Http(403, 'Anda tidak berhak memproses pengajuan ini.');
        }
        final upd = await tx.execute(Sql.named('''
          UPDATE overtime_requests SET status=@s, reviewed_by=@b, reviewed_at=now(), reviewer_note=@n
          WHERE id=@i::uuid RETURNING *
        '''), parameters: {
          's': approve ? 'approved' : 'rejected',
          'b': actor['full_name'],
          'n': note.isEmpty ? null : note,
          'i': id,
        });
        final rm = upd.first.toColumnMap().map((k, v) => MapEntry(k.toString(), v));
        await markReviewHandled(tx, 'overtime', id);
        if (m['username'] != actor['username']) {
        await notifyTx(tx, m['username'] as String,
            kind: approve ? 'overtimeApproved' : 'overtimeRejected',
            title: approve ? 'Pengajuan lembur disetujui' : 'Pengajuan lembur ditolak',
            body: approve
                ? 'Lembur disetujui oleh ${actor['full_name']}.'
                : 'Lembur ditolak oleh ${actor['full_name']}${note.isEmpty ? '.' : ': "$note"'}',
            refType: 'overtime',
            refId: id);
        }
        return {
          'employee': {'username': m['username'], 'fullName': m['efn']},
          'request': overtimeJson(rm),
        };
      });
      return json(done);
    } on _Http catch (h) {
      return json({'message': h.message}, status: h.status);
    }
  });

  r.delete('/overtime/requests/<id>', (Request req, String id) async {
    try {
      final actor = await me(req);
      if (actor['role'] != 'superadmin') {
        throw const _Http(403, 'Hanya Super Admin yang dapat menghapus riwayat.');
      }
      await db.pool.runTx((tx) async {
        final cur = await tx.execute(Sql.named(
            'SELECT 1 FROM overtime_requests WHERE id=@i::uuid'), parameters: {'i': id});
        if (cur.isEmpty) throw const _Http(404, 'Pengajuan tidak ditemukan.');
        await tx.execute(Sql.named(
            'DELETE FROM overtime_requests WHERE id=@i::uuid'), parameters: {'i': id});
      });
      return json({'ok': true});
    } on _Http catch (h) {
      return json({'message': h.message}, status: h.status);
    }
  });

  return r;
}

Router notificationRouter(Db db, Config cfg) {
  final r = Router();

  Future<Map<String, dynamic>> me(Request req) async {
    final u = await authedUser(req, db, cfg);
    if (u == null) throw const _Http(401, 'Sesi berakhir. Silakan masuk kembali.');
    return u;
  }

  Map<String, dynamic> nJson(Map<String, dynamic> m) => {
        'id': (m['id'] as Object).toString(),
        'kind': m['kind'],
        'title': m['title'],
        'body': m['body'],
        'createdAt': isoUtc(m['created_at'] as DateTime),
        'read': m['read'],
        'refType': m['ref_type'],
        'refId': m['ref_id'] == null ? null : (m['ref_id'] as Object).toString(),
      };

  r.get('/notifications', (Request req) async {
    try {
      final u = await me(req);
      final limit =
          (int.tryParse(req.url.queryParameters['limit'] ?? '') ?? 50).clamp(1, 100);
      // pengingat kontrak: id stabil per karyawan+tanggal berakhir, insert
      // idempoten agar bisa ditandai dibaca & muncul lagi bila diperpanjang
      final today = dateOnly(nowWib());
      await db.pool.runTx((tx) async {
        final emps = await tx.execute(Sql.named('''
          SELECT username, full_name, role, contract_months, join_date
          FROM users WHERE active AND employment_status IN ('contract','internship')
            AND contract_months IS NOT NULL AND username<>@me
        '''), parameters: {'me': u['username']});
        for (final row in emps) {
          final m = row.toColumnMap().map((k, v) => MapEntry(k.toString(), v));
          if (!canManageRole(u['role'] as String, (m['role'] ?? 'staff') as String)) {
            continue;
          }
          final end = addMonths(
            dateOnly(m['join_date'] as DateTime),
            (m['contract_months'] as int),
          );
          final left = end.difference(today).inDays;
          final stamp = end.toIso8601String().substring(0, 10).replaceAll('-', '');
          if (left >= 0 && left <= 30) {
            await tx.execute(Sql.named('''
              INSERT INTO notifications(id, username, kind, title, body)
              VALUES(@i,@u,'contractExpiring',@t,@b) ON CONFLICT (id) DO NOTHING
            '''), parameters: {
              'i': 'contract-${m['username']}-$stamp',
              'u': u['username'],
              't': 'Kontrak segera berakhir',
              'b': 'Kontrak ${m['full_name']} tersisa $left hari.',
            });
          } else if (left < 0 && left >= -90) {
            await tx.execute(Sql.named('''
              INSERT INTO notifications(id, username, kind, title, body)
              VALUES(@i,@u,'contractExpired',@t,@b) ON CONFLICT (id) DO NOTHING
            '''), parameters: {
              'i': 'contract-${m['username']}-$stamp',
              'u': u['username'],
              't': 'Kontrak sudah berakhir',
              'b': 'Kontrak ${m['full_name']} sudah lewat ${-left} hari.',
            });
          }
        }
      });
      final rows = await db.pool.runTx((tx) => tx.execute(Sql.named(
            'SELECT * FROM notifications WHERE username=@u ORDER BY created_at DESC LIMIT @l',
          ), parameters: {'u': u['username'], 'l': limit}));
      return json({
        'notifications': [
          for (final row in rows)
            nJson(row.toColumnMap().map((k, v) => MapEntry(k.toString(), v)))
        ]
      });
    } on _Http catch (h) {
      return json({'message': h.message}, status: h.status);
    }
  });

  r.get('/notifications/unread-count', (Request req) async {
    try {
      final u = await me(req);
      final rows = await db.pool.runTx((tx) => tx.execute(Sql.named(
            'SELECT COUNT(*) AS c FROM notifications WHERE username=@u AND NOT read',
          ), parameters: {'u': u['username']}));
      return json(
          {'unread': int.parse((rows.first.toColumnMap()['c'] as Object).toString())});
    } on _Http catch (h) {
      return json({'message': h.message}, status: h.status);
    }
  });

  r.post('/notifications/<id>/read', (Request req, String id) async {
    try {
      final u = await me(req);
      await db.pool.runTx((tx) => tx.execute(Sql.named(
            'UPDATE notifications SET read=TRUE WHERE id=@i AND username=@u',
          ), parameters: {'i': id, 'u': u['username']}));
      return json({'ok': true});
    } on _Http catch (h) {
      return json({'message': h.message}, status: h.status);
    }
  });

  r.post('/notifications/read-all', (Request req) async {
    try {
      final u = await me(req);
      await db.pool.runTx((tx) => tx.execute(Sql.named(
            'UPDATE notifications SET read=TRUE WHERE username=@u',
          ), parameters: {'u': u['username']}));
      return json({'ok': true});
    } on _Http catch (h) {
      return json({'message': h.message}, status: h.status);
    }
  });

  r.delete('/notifications', (Request req) async {
    try {
      final u = await me(req);
      await db.pool.runTx((tx) => tx.execute(Sql.named(
            'DELETE FROM notifications WHERE username=@u',
          ), parameters: {'u': u['username']}));
      return json({'ok': true});
    } on _Http catch (h) {
      return json({'message': h.message}, status: h.status);
    }
  });

  // ---------- siaran superadmin: judul + isi bebas ----------
  r.post('/notifications/broadcast', (Request req) async {
    try {
      final actor = await me(req);
      if (actor['role'] != 'superadmin') {
        throw const _Http(403, 'Hanya Super Admin yang dapat mengirim siaran.');
      }
      final b = await readJson(req);
      final title = ((b['title'] ?? '') as String).trim();
      final body = ((b['body'] ?? '') as String).trim();
      final audience = ((b['audience'] ?? 'all') as String);
      if (title.length < 3) {
        throw const _Http(422, 'Judul siaran minimal 3 karakter.');
      }
      if (title.length > 120) {
        throw const _Http(422, 'Judul siaran maksimal 120 karakter.');
      }
      if (body.isEmpty) {
        throw const _Http(422, 'Isi siaran wajib diisi.');
      }
      if (body.length > 500) {
        throw const _Http(422, 'Isi siaran maksimal 500 karakter.');
      }
      if (audience != 'all' && audience != 'staff' && audience != 'managers') {
        throw const _Http(422, 'Sasaran siaran tidak dikenal.');
      }
      final sent = await db.pool.runTx((tx) async {
        final rs = await tx.execute(Sql.named('''
          SELECT username, role, id FROM users
          WHERE active ORDER BY full_name
        '''));
        final targets = <String>[];
        for (final row in rs) {
          final m = row.toColumnMap();
          final role = (m['role'] ?? 'staff') as String;
          if (audience == 'staff' && role != 'staff') continue;
          if (audience == 'managers' && !isManagerLike(role)) {
            continue;
          }
          targets.add(m['username'] as String);
        }
        for (final username in targets) {
          await notifyTx(tx, username,
              kind: 'announcement', title: title, body: body);
        }
        var devices = 0;
        if (targets.isNotEmpty) {
          final dc = await tx.execute(Sql.named('''
            SELECT COUNT(DISTINCT f.token) AS c FROM fcm_tokens f
            JOIN users u ON u.id=f.user_id WHERE u.username = ANY(@ns)
          '''), parameters: {
            'ns': targets,
          });
          devices =
              int.tryParse((dc.first.toColumnMap()['c'] as Object).toString()) ?? 0;
        }
        return (sent: targets.length, devices: devices);
      });
      if (sent.sent == 0) {
        return json({'message': 'Tidak ada penerima yang cocok.'}, status: 422);
      }
      return json({'sent': sent.sent, 'devices': sent.devices});
    } on _Http catch (h) {
      return json({'message': h.message}, status: h.status);
    }
  });

  // ---------- token push per perangkat ----------
  r.post('/users/me/push-tokens', (Request req) async {
    try {
      final u = await me(req);
      final b = await readJson(req);
      final token = ((b['token'] ?? '') as String).trim();
      final platform = ((b['platform'] ?? 'android') as String).trim();
      if (token.length < 10) throw const _Http(422, 'Token push tidak valid.');
      await db.pool.runTx((tx) => tx.execute(Sql.named('''
        INSERT INTO fcm_tokens(token, user_id, platform, updated_at)
        VALUES(@t,@i::uuid,@p,now())
        ON CONFLICT (token) DO UPDATE SET user_id=@i::uuid, updated_at=now()
      '''), parameters: {
        't': token,
        'i': (u['id'] as Object).toString(),
        'p': platform.isEmpty ? 'android' : platform,
      }));
      return json({'ok': true});
    } on _Http catch (h) {
      return json({'message': h.message}, status: h.status);
    }
  });

  r.delete('/users/me/push-tokens', (Request req) async {
    try {
      final u = await me(req);
      final b = await readJson(req);
      final token = ((b['token'] ?? '') as String).trim();
      await db.pool.runTx((tx) => tx.execute(
            token.isEmpty
                ? Sql.named('DELETE FROM fcm_tokens WHERE user_id=@i::uuid')
                : Sql.named(
                    'DELETE FROM fcm_tokens WHERE user_id=@i::uuid AND token=@t'),
            parameters: {
              'i': (u['id'] as Object).toString(),
              if (token.isNotEmpty) 't': token,
            },
          ));
      return json({'ok': true});
    } on _Http catch (h) {
      return json({'message': h.message}, status: h.status);
    }
  });

  return r;
}
