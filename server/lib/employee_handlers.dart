import 'dart:convert';
import 'dart:math';

import 'package:bcrypt/bcrypt.dart';
import 'package:postgres/postgres.dart';
import 'package:shelf/shelf.dart';
import 'package:shelf_router/shelf_router.dart';

import 'authz.dart';
import 'config.dart';
import 'db.dart';
import 's3.dart';
import 'tokens.dart' show sha256Hex;
import 'validate.dart';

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

/// Password sementara: 10 char [A-Z a-z 2-9] + strip, lolos aturan server.
String tempPassword() {
  final r = Random.secure();
  const upper = 'ABCDEFGHJKLMNPQRSTUVWXYZ';
  const lower = 'abcdefghijkmnpqrstuvwxyz';
  const digits = '23456789';
  const all = '$upper$lower$digits';
  String pick(String s) => s[r.nextInt(s.length)];
  final chars = [pick(upper), pick(lower), pick(digits), for (var i = 0; i < 7; i++) pick(all)]
    ..shuffle(r);
  return '${chars.sublist(0, 5).join()}-${chars.sublist(5).join()}';
}

Map<String, dynamic> toAccount(
  Map<String, dynamic> a,
  Map<String, dynamic> actor, [
  S3Store? s3,
  bool avatarPublic = true,
]) {
  final isSuper = actor['role'] == 'superadmin';
  final canEdit = isSuper && canManageRole(actor['role'] as String, a['role'] as String);
  final canActOn = isSuper &&
      actor['username'] != a['username'] &&
      canManageRole(actor['role'] as String, a['role'] as String);
  return {
    'username': a['username'],
    'fullName': a['full_name'],
    'role': a['role'],
    'employeeId': a['employee_id'],
    'position': a['position'],
    'division': a['division'],
    'divisionLabel': (a['division_label'] ?? a['division'])?.toString(),
    'employmentStatus': a['employment_status'],
    'contractMonths': a['contract_months'],
    'joinDate': (a['join_date'] as DateTime).toIso8601String().substring(0, 10),
    'email': a['email'],
    'phone': a['phone'],
    'nikMasked': maskNik((a['nik'] ?? '') as String),
    'nik': canEdit ? a['nik'] : null,
    'active': a['active'],
    'gender': a['gender'],
    'birthPlace': canEdit ? a['birth_place'] : null,
    'birthDate': canEdit && a['birth_date'] != null
        ? (a['birth_date'] as DateTime).toIso8601String().substring(0, 10)
        : null,
    'address': canEdit ? a['address'] : null,
    'emergencyContact': canEdit && a['emergency_name'] != null
        ? {
            'name': a['emergency_name'],
            'relation': a['emergency_relation'],
            'phone': a['emergency_phone'],
          }
        : null,
    'canEdit': canEdit,
    'canChangeRole': canEdit && a['username'] != actor['username'],
    'canChangeStatus': canActOn,
    'canResetPassword': canActOn && a['active'] == true,
    'photoUrl': _photoUrl(s3, avatarPublic, a['photo_key'] as String?),
  };
}

String? _photoUrl(S3Store? s3, bool avatarPublic, String? key) {
  if (s3 == null || key == null || key.isEmpty) return null;
  return avatarPublic ? s3.publicUrl(key) : s3.presignGet(key);
}

/// Satu akun + label divisinya (dipakai setelah INSERT/UPDATE agar
/// `RETURNING *` tidak perlu ikut join).
Future<Map<String, dynamic>> accountRow(TxSession tx, String username) async {
  final rows = await tx.execute(
    Sql.named('''
      SELECT u.*, d.label AS division_label
      FROM users u LEFT JOIN divisions d ON d.code=u.division
      WHERE u.username=@u
    '''),
    parameters: {'u': username},
  );
  return rows.first.toColumnMap().map((k, v) => MapEntry(k.toString(), v));
}

String? validateDraft(Map<String, dynamic> b) {
  String s(String k) => ((b[k] ?? '') as Object).toString();
  return validateFullName(s('fullName')) ??
      validateNik(s('nik')) ??
      validateEmployeeId(s('employeeId')) ??
      (s('position').trim().length < 2 ? 'Jabatan wajib diisi' : null) ??
      (s('division').trim().isEmpty ? 'Divisi wajib diisi' : null) ??
      (!employmentStatuses.contains(s('employmentStatus')) ? 'Status kepegawaian tidak dikenal.' : null) ??
      validateEmail(s('email')) ??
      validatePhone(s('phone'));
}

/// Divisi & jabatan harus ada di master data. Nilai yang sudah dipakai
/// karyawan tetap boleh dipertahankan walau sudah dinonaktifkan, agar
/// penyuntingan data lama tidak gagal.
Future<void> requireMaster(
  TxSession tx, {
  required String division,
  required String position,
  String? keepDivision,
  String? keepPosition,
}) async {
  final div = await tx.execute(
    Sql.named('SELECT active FROM divisions WHERE code=@c'),
    parameters: {'c': division},
  );
  if (div.isEmpty) {
    throw const _Http(422, 'Divisi tidak dikenal. Tambahkan dulu di Pengaturan.');
  }
  if (div.first.toColumnMap()['active'] != true && division != keepDivision) {
    throw const _Http(422, 'Divisi sudah nonaktif. Pilih divisi lain.');
  }
  final pos = await tx.execute(
    Sql.named('SELECT active FROM positions WHERE lower(btrim(name))=lower(btrim(@n))'),
    parameters: {'n': position},
  );
  if (pos.isEmpty) {
    throw const _Http(422, 'Jabatan tidak dikenal. Tambahkan dulu di Pengaturan.');
  }
  if (pos.first.toColumnMap()['active'] != true && position != keepPosition) {
    throw const _Http(422, 'Jabatan sudah nonaktif. Pilih jabatan lain.');
  }
}

Router employeeRouter(Db db, Config cfg) {
  final r = Router();

  Future<Map<String, dynamic>> requireManager(Request req) async {
    final u = await authedUser(req, db, cfg);
    if (u == null) throw const _Http(401, 'Sesi berakhir. Silakan masuk kembali.');
    return u;
  }

  Future<Map<String, dynamic>> requireSuperAdmin(Request req) async {
    final u = await authedUser(req, db, cfg);
    if (u == null) throw const _Http(401, 'Sesi berakhir. Silakan masuk kembali.');
    if (u['role'] != 'superadmin') {
      throw const _Http(403, 'Hanya Super Admin yang dapat mengelola data karyawan.');
    }
    return u;
  }

  /// Akun Super Admin disembunyikan dari non-Super Admin.
  bool hiddenFrom(Map<String, dynamic> actor, Map<String, dynamic> a) =>
      a['role'] == 'superadmin' && actor['role'] != 'superadmin';

  r.get('/employees', (Request req) async {
    try {
      final actor = await requireManager(req);
      final rows = await db.pool.runTx((tx) => tx.execute(
            Sql.named('''
              SELECT u.*, d.label AS division_label
              FROM users u LEFT JOIN divisions d ON d.code=u.division
              WHERE NOT COALESCE(u.is_testing, FALSE)
              ORDER BY u.full_name
            '''),
          ));
      final list = [
        for (final row in rows)
          toAccount(row.toColumnMap().map((k, v) => MapEntry(k.toString(), v)), actor, storeOf(cfg), cfg.s3avatarPublic),
      ];
      list.removeWhere(
          (e) => actor['role'] != 'superadmin' && (e['role'] == 'superadmin'));
      return json({'employees': list});
    } on _Http catch (h) {
      return json({'message': h.message}, status: h.status);
    }
  });

  r.get('/employees/testing', (Request req) async {
    try {
      final actor = await requireSuperAdmin(req);
      final rows = await db.pool.runTx((tx) => tx.execute(Sql.named('''
        SELECT u.*, d.label AS division_label
        FROM users u LEFT JOIN divisions d ON d.code=u.division
        WHERE COALESCE(u.is_testing, FALSE) ORDER BY u.username
      ''')));
      return json({
        'employees': [
          for (final row in rows)
            toAccount(
              row.toColumnMap().map((k, v) => MapEntry(k.toString(), v)),
              actor,
              storeOf(cfg),
              cfg.s3avatarPublic,
            ),
        ],
      });
    } on _Http catch (h) {
      return json({'message': h.message}, status: h.status);
    }
  });

  r.get('/employees/<username>', (Request req, String username) async {
    try {
      final actor = await requireManager(req);
      final rows = await db.pool.runTx((tx) => tx.execute(
            Sql.named('''
              SELECT u.*, d.label AS division_label
              FROM users u LEFT JOIN divisions d ON d.code=u.division
              WHERE u.username=@u
            '''),
            parameters: {'u': username.trim().toLowerCase()},
          ));
      if (rows.isEmpty) return json({'message': 'Karyawan tidak ditemukan.'}, status: 404);
      final target =
          rows.first.toColumnMap().map((k, v) => MapEntry(k.toString(), v));
      if (hiddenFrom(actor, target)) {
        return json({'message': 'Karyawan tidak ditemukan.'}, status: 404);
      }
      return json(toAccount(target, actor, storeOf(cfg), cfg.s3avatarPublic));
    } on _Http catch (h) {
      return json({'message': h.message}, status: h.status);
    }
  });

  r.post('/employees', (Request req) async {
    try {
      final actor = await requireSuperAdmin(req);
      final b = await readJson(req);
      final name = ((b['username'] ?? '') as String).trim().toLowerCase();
      final uErr = validateUsername(name);
      if (uErr != null) return json({'message': uErr}, status: 422);
      final dErr = validateDraft(b);
      if (dErr != null) return json({'message': dErr}, status: 422);
      final role = ((b['role'] ?? 'staff') as String);
      if (!canManageRole(actor['role'] as String, role)) {
        return json({'message': 'Anda tidak berhak memberikan role $role.'}, status: 403);
      }
      final password = tempPassword();
      final created = await db.pool.runTx((tx) async {
        final exists = await tx.execute(
          Sql.named('SELECT 1 FROM users WHERE username=@u'),
          parameters: {'u': name},
        );
        if (exists.isNotEmpty) {
          throw const _Http(409, 'Username sudah dipakai (termasuk akun nonaktif). Pilih yang lain.');
        }
        String s(String k) => ((b[k] ?? '') as Object).toString();
        final eidTaken = await tx.execute(
          Sql.named('SELECT 1 FROM users WHERE employee_id=@e'),
          parameters: {'e': s('employeeId').trim()},
        );
        if (eidTaken.isNotEmpty) {
          throw _Http(409, 'Nomor Induk Karyawan "${s('employeeId').trim()}" sudah dipakai karyawan lain.');
        }
        await requireMaster(
          tx,
          division: s('division'),
          position: s('position').trim(),
        );
        final ins = await tx.execute(Sql.named('''
          INSERT INTO users(username, full_name, role, nik, employee_id, position,
            division, employment_status, contract_months, join_date, email, phone,
            password_hash, gender, birth_place, birth_date,
            address, emergency_name, emergency_relation, emergency_phone,
            must_change_password, profile_complete)
          VALUES(@u,@fn,@role,@nik,@eid,@pos,@div,@es,@cm,@jd,@em,@ph,
            @pw,@g,@bp,@bd,@ad,@en,@er,@ep,TRUE,FALSE)
          RETURNING username
        '''), parameters: {
          'u': name,
          'fn': s('fullName').trim(),
          'role': role,
          'nik': s('nik').trim(),
          'eid': s('employeeId').trim(),
          'pos': s('position').trim(),
          'div': s('division'),
          'es': s('employmentStatus'),
          'cm': b['contractMonths'] is int ? b['contractMonths'] : int.tryParse(s('contractMonths')),
          'jd': s('joinDate').isEmpty
              ? DateTime.now().toUtc().toIso8601String().substring(0, 10)
              : s('joinDate').substring(0, 10),
          'em': s('email').trim().toLowerCase(),
          'ph': s('phone').trim(),
          'pw': BCrypt.hashpw(password, BCrypt.gensalt()),
          'g': s('gender').isEmpty ? null : s('gender'),
          'bp': s('birthPlace').isEmpty ? null : s('birthPlace').trim(),
          'bd': s('birthDate').isEmpty ? null : s('birthDate').substring(0, 10),
          'ad': s('address').isEmpty ? null : s('address').trim(),
          'en': s('emergencyName').isEmpty ? null : s('emergencyName').trim(),
          'er': s('emergencyRelation').isEmpty ? null : s('emergencyRelation'),
          'ep': s('emergencyPhone').isEmpty ? null : s('emergencyPhone').trim(),
        });
        return accountRow(tx, ins.first.toColumnMap()['username'] as String);
      });
      return json(
        {'account': toAccount(created, actor, storeOf(cfg), cfg.s3avatarPublic), 'temporaryPassword': password},
        status: 201,
      );
    } on _Http catch (h) {
      return json({'message': h.message}, status: h.status);
    }
  });

  // Akun testing khusus web: hanya username, password, dan divisi.
  r.post('/employees/testing', (Request req) async {
    try {
      final actor = await requireSuperAdmin(req);
      final b = await readJson(req);
      final name = ((b['username'] ?? '') as String).trim().toLowerCase();
      final password = ((b['password'] ?? '') as String).trim();
      final division = ((b['division'] ?? '') as String).trim();
      final uErr = validateUsername(name);
      if (uErr != null) return json({'message': uErr}, status: 422);
      if (password.length < 6) {
        return json({'message': 'Password minimal 6 karakter.'}, status: 422);
      }
      if (division.isEmpty) {
        return json({'message': 'Pilih divisi terlebih dahulu.'}, status: 422);
      }
      final created = await db.pool.runTx((tx) async {
        final exists = await tx.execute(
          Sql.named('SELECT 1 FROM users WHERE username=@u'),
          parameters: {'u': name},
        );
        if (exists.isNotEmpty) {
          throw const _Http(409, 'Username sudah dipakai. Pilih yang lain.');
        }
        final div = await tx.execute(Sql.named(
          'SELECT code FROM divisions WHERE LOWER(code)=LOWER(@d) AND active',
        ), parameters: {'d': division});
        if (div.isEmpty) {
          throw const _Http(422, 'Divisi tidak ditemukan atau sudah nonaktif.');
        }
        final code = (div.first.toColumnMap()['code'] as Object).toString();
        // kolom nik/employee_id hanya VARCHAR(16) dan UNIQUE.
        final marker = sha256Hex('testing:$name').substring(0, 16);
        await tx.execute(Sql.named('''
          INSERT INTO users(username, full_name, role, nik, employee_id, position,
            division, employment_status, join_date, email, phone, password_hash,
            must_change_password, profile_complete, is_testing)
          VALUES(@u,@fn,'staff',@nik,@eid,'Staf',@div,'external',@jd,@em,@ph,@pw,FALSE,TRUE,TRUE)
          RETURNING username
        '''), parameters: {
          'u': name,
          'fn': name,
          'nik': marker,
          'eid': marker,
          'div': code,
          'jd': DateTime.now().toUtc().toIso8601String().substring(0, 10),
          'em': '$name@testing.local',
          'ph': '080000000000',
          'pw': BCrypt.hashpw(password, BCrypt.gensalt()),
        });
        return accountRow(tx, name);
      });
      return json(
        {
          'account': toAccount(created, actor, storeOf(cfg), cfg.s3avatarPublic),
          'temporaryPassword': password,
        },
        status: 201,
      );
    } on _Http catch (h) {
      return json({'message': h.message}, status: h.status);
    }
  });

  String randomUsername(Random r) {
    const letters = 'abcdefghjkmnpqrstuvwxyz';
    const digits = '23456789';
    String pick(String s) => s[r.nextInt(s.length)];
    return 'pg${pick(letters)}${pick(letters)}${List.generate(4, (_) => pick(digits)).join()}';
  }

  Future<String> nextEmployeeId(TxSession tx) async {
    final rs = await tx.execute(Sql.named(
      "SELECT employee_id FROM users WHERE employee_id ~ '^PG-[0-9]+\$'",
    ));
    var max = 0;
    for (final row in rs) {
      final m = RegExp(r'^PG-(\d+)$')
          .firstMatch((row.toColumnMap()['employee_id'] ?? '').toString());
      final n = int.tryParse(m?.group(1) ?? '');
      if (n != null && n > max) max = n;
    }
    return 'PG-${(max + 1).toString().padLeft(4, '0')}';
  }

  r.post('/employees/bulk', (Request req) async {
    try {
      final actor = await requireSuperAdmin(req);
      final b = await readJson(req);
      final rawAccounts = b['accounts'];
      final custom = rawAccounts is List;
      final division = ((b['division'] ?? '') as String);
      final status = ((b['employmentStatus'] ?? 'contract') as String);
      final months = (b['contractMonths'] as num?)?.toInt();

      final divRows = await db.pool.runTx((tx) => tx.execute(
            Sql.named('SELECT active FROM divisions WHERE code=@c'),
            parameters: {'c': division},
          ));
      if (divRows.isEmpty ||
          divRows.first.toColumnMap()['active'] != true) {
        throw const _Http(422, 'Divisi tidak dikenal atau sudah nonaktif.');
      }
      if (!employmentStatuses.contains(status)) {
        throw const _Http(422, 'Status kepegawaian tidak dikenal.');
      }
      if ((status == 'contract' || status == 'internship') &&
          (months == null || months < 1)) {
        throw const _Http(422, 'Isi durasi kontrak/magang dalam bulan.');
      }

      if (custom) {
        if (rawAccounts.isEmpty || rawAccounts.length > 200) {
          throw const _Http(422, 'Daftar akun 1-200 baris.');
        }
        final seen = <String>{};
        for (final raw in rawAccounts) {
          final m = (raw as Map?)?.map((k, v) => MapEntry(k.toString(), v)) ??
              const <String, dynamic>{};
          final username =
              ((m['username'] ?? '') as Object).toString().trim().toLowerCase();
          final uerr = validateUsername(username);
          if (uerr != null) {
            throw _Http(422, '$uerr (baris: ${m['username']})');
          }
          if (!seen.add(username)) {
            throw _Http(409, 'Username "$username" duplikat dalam daftar.');
          }
          final role = ((m['role'] ?? 'staff') as Object).toString().trim().toLowerCase();
          if (!canManageRole(actor['role'] as String, role)) {
            throw _Http(422, 'Role "$role" tidak dapat diberikan.');
          }
          final pw = ((m['password'] ?? '') as Object).toString();
          if (pw.isNotEmpty && !passwordOk(pw, username)) {
            throw _Http(422,
                'Password untuk "$username" belum memenuhi ketentuan.');
          }
        }
      } else {
        final count = (b['count'] as num?)?.toInt() ?? 0;
        if (count < 1 || count > 50) {
          throw const _Http(422, 'Jumlah akun 1-50 per sekali buat.');
        }
        final role = ((b['role'] ?? 'staff') as String).trim().toLowerCase();
        if (!canManageRole(actor['role'] as String, role)) {
          throw const _Http(422, 'Role massal tidak dapat diberikan.');
        }
      }

      final r = Random.secure();
      final created = await db.pool.runTx((tx) async {
        final out = <Map<String, dynamic>>[];
        if (custom) {
          for (final raw in rawAccounts) {
            final m = (raw as Map?)?.map((k, v) => MapEntry(k.toString(), v)) ??
                const <String, dynamic>{};
            final username =
                ((m['username'] ?? '') as Object).toString().trim().toLowerCase();
            final role =
                ((m['role'] ?? 'staff') as Object).toString().trim().toLowerCase();
            final provided = ((m['password'] ?? '') as Object).toString();
            final password = provided.trim().isEmpty ? tempPassword() : provided;

            final exists = await tx.execute(
              Sql.named('SELECT 1 FROM users WHERE username=@u'),
              parameters: {'u': username},
            );
            if (exists.isNotEmpty) {
              throw _Http(409, 'Username "$username" sudah dipakai.');
            }
            final eid = await nextEmployeeId(tx);
            await tx.execute(Sql.named('''
              INSERT INTO users(username, full_name, role, employee_id, position,
                division, employment_status, contract_months, join_date,
                password_hash, must_change_password, profile_complete)
              VALUES(@u,'Karyawan Baru',@role,@eid,'Staf',@div,@es,@cm,@jd,
                @pw,TRUE,FALSE)
            '''), parameters: {
              'u': username,
              'role': role,
              'eid': eid,
              'div': division,
              'es': status,
              'cm': (status == 'contract' || status == 'internship') ? months : null,
              'jd': DateTime.now().toUtc().toIso8601String().substring(0, 10),
              'pw': BCrypt.hashpw(password, BCrypt.gensalt()),
            });
            out.add({'username': username, 'temporaryPassword': password});
          }
        } else {
          final count = (b['count'] as num).toInt();
          final role = ((b['role'] ?? 'staff') as String).trim().toLowerCase();
          for (var i = 0; i < count; i++) {
            var name = '';
            for (var attempt = 0; attempt < 20; attempt++) {
              final cand = randomUsername(r);
              final exists = await tx.execute(
                Sql.named('SELECT 1 FROM users WHERE username=@u'),
                parameters: {'u': cand},
              );
              if (exists.isEmpty) {
                name = cand;
                break;
              }
            }
            if (name.isEmpty) {
              throw const _Http(500, 'Gagal membuat username unik. Coba lagi.');
            }
            final password = tempPassword();
            final eid = await nextEmployeeId(tx);
            await tx.execute(Sql.named('''
              INSERT INTO users(username, full_name, role, employee_id, position,
                division, employment_status, contract_months, join_date,
                password_hash, must_change_password, profile_complete)
              VALUES(@u,'Karyawan Baru',@role,@eid,'Staf',@div,@es,@cm,@jd,
                @pw,TRUE,FALSE)
            '''), parameters: {
              'u': name,
              'role': role,
              'eid': eid,
              'div': division,
              'es': status,
              'cm': (status == 'contract' || status == 'internship') ? months : null,
              'jd': DateTime.now().toUtc().toIso8601String().substring(0, 10),
              'pw': BCrypt.hashpw(password, BCrypt.gensalt()),
            });
            out.add({'username': name, 'temporaryPassword': password});
          }
        }
        return out;
      });
      return json({'accounts': created}, status: 201);
    } on _Http catch (h) {
      return json({'message': h.message}, status: h.status);
    }
  });

  // Ubah Nomor Induk Karyawan (employee_id) banyak karyawan sekaligus.
  // Body: { items: [{ username, employeeId }] }. Hanya Super Admin.
  r.patch('/employees/bulk', (Request req) async {
    try {
      await requireSuperAdmin(req);
      final b = await readJson(req);
      final updates = <String, String>{
        for (final item in parseEmployeeIdUpdates(b['items']))
          item.username: item.employeeId,
      };
      final updated = await db.pool.runTx((tx) async {
        final rows = await tx.execute(
          Sql.named('SELECT username, employee_id FROM users'),
        );
        final current = <String, Map<String, dynamic>>{};
        for (final row in rows) {
          final m = row.toColumnMap().map((k, v) => MapEntry(k.toString(), v));
          current[(m['username'] as Object).toString().toLowerCase()] = m;
        }
        final missing = [
          for (final u in updates.keys)
            if (!current.containsKey(u)) u,
        ];
        if (missing.isNotEmpty) {
          throw _Http(422, 'Karyawan tidak ditemukan: ${missing.join(', ')}.');
        }
        final finalIds = <String, String>{
          for (final e in current.entries)
            e.key: (e.value['employee_id'] ?? '').toString(),
        };
        finalIds.addAll(updates);
        final owners = <String, String>{};
        for (final e in finalIds.entries) {
          final prev = owners[e.value];
          if (prev != null) {
            throw _Http(
              409,
              'Nomor Induk Karyawan "${e.value}" dipakai lebih dari satu '
              'karyawan ($prev, ${e.key}).',
            );
          }
          owners[e.value] = e.key;
        }
        final changed = [
          for (final e in updates.entries)
            if ((current[e.key]!['employee_id'] ?? '').toString() != e.value) e,
        ];
        if (changed.isEmpty) return 0;
        // Dua tahap: parkir sementara baris yang berubah supaya UNIQUE
        // tidak bentrok saat nomor ditukar antar karyawan.
        final taken = <String>{
          for (final e in current.values) (e['employee_id'] ?? '').toString(),
          ...updates.values,
        };
        final stamp = DateTime.now().microsecondsSinceEpoch.toRadixString(36);
        var seq = 0;
        for (final e in changed) {
          String tmp;
          do {
            seq++;
            final candidate = '~$stamp${seq.toRadixString(36)}';
            tmp = candidate.length > 16 ? candidate.substring(0, 16) : candidate;
          } while (taken.contains(tmp));
          taken.add(tmp);
          await tx.execute(
            Sql.named('UPDATE users SET employee_id=@t WHERE username=@u'),
            parameters: {'t': tmp, 'u': current[e.key]!['username']},
          );
        }
        for (final e in changed) {
          await tx.execute(
            Sql.named(
              'UPDATE users SET employee_id=@e, updated_at=now() WHERE username=@u',
            ),
            parameters: {'e': e.value, 'u': current[e.key]!['username']},
          );
        }
        return changed.length;
      });
      return json({'updated': updated});
    } on EmployeeIdBulkException catch (e) {
      return json({'message': e.message}, status: e.status);
    } on _Http catch (h) {
      return json({'message': h.message}, status: h.status);
    }
  });

  r.put('/employees/<username>', (Request req, String username) async {
    try {
      final actor = await requireSuperAdmin(req);
      final b = await readJson(req);
      final dErr = validateDraft(b);
      if (dErr != null) return json({'message': dErr}, status: 422);
      final updated = await db.pool.runTx((tx) async {
        final cur = await tx.execute(
          Sql.named('SELECT * FROM users WHERE username=@u'),
          parameters: {'u': username.trim().toLowerCase()},
        );
        if (cur.isEmpty) throw const _Http(404, 'Karyawan tidak ditemukan.');
        final old = cur.first.toColumnMap().map((k, v) => MapEntry(k.toString(), v));
        if (!canManageRole(actor['role'] as String, old['role'] as String)) {
          throw _Http(403, '${actor['role']} tidak dapat mengubah data akun ${old['role']}.');
        }
        String s(String k) => ((b[k] ?? '') as Object).toString();
        final role = s('role').isEmpty ? (old['role'] as String) : s('role');
        if (!canManageRole(actor['role'] as String, role)) {
          throw _Http(403, 'Anda tidak berhak memberikan role $role.');
        }
        if ((old['username'] as String) == actor['username'] && role != old['role']) {
          throw const _Http(403, 'Anda tidak dapat mengganti role akun Anda sendiri.');
        }
        final eidTaken = await tx.execute(
          Sql.named('SELECT 1 FROM users WHERE employee_id=@e AND username<>@u'),
          parameters: {'e': s('employeeId').trim(), 'u': old['username']},
        );
        if (eidTaken.isNotEmpty) {
          throw _Http(409, 'Nomor Induk Karyawan "${s('employeeId').trim()}" sudah dipakai karyawan lain.');
        }
        await requireMaster(
          tx,
          division: s('division'),
          position: s('position').trim(),
          keepDivision: (old['division'] ?? '').toString(),
          keepPosition: (old['position'] ?? '').toString(),
        );
        final upd = await tx.execute(Sql.named('''
          UPDATE users SET full_name=@fn, role=@role, nik=@nik, employee_id=@eid,
            position=@pos, division=@div, employment_status=@es, contract_months=@cm,
            join_date=@jd, email=@em, phone=@ph, gender=@g,
            birth_place=@bp, birth_date=@bd, address=@ad, emergency_name=@en,
            emergency_relation=@er, emergency_phone=@ep, updated_at=now()
          WHERE username=@u RETURNING username
        '''), parameters: {
          'u': (old['username'] as String),
          'fn': s('fullName').trim(),
          'role': role,
          'nik': s('nik').trim(),
          'eid': s('employeeId').trim(),
          'pos': s('position').trim(),
          'div': s('division'),
          'es': s('employmentStatus'),
          'cm': b['contractMonths'] is int ? b['contractMonths'] : int.tryParse(s('contractMonths')),
          'jd': s('joinDate').isEmpty
              ? (old['join_date'] as DateTime).toIso8601String().substring(0, 10)
              : s('joinDate').substring(0, 10),
          'em': s('email').trim().toLowerCase(),
          'ph': s('phone').trim(),
          'g': s('gender').isEmpty ? null : s('gender'),
          'bp': s('birthPlace').isEmpty ? null : s('birthPlace').trim(),
          'bd': s('birthDate').isEmpty ? null : s('birthDate').substring(0, 10),
          'ad': s('address').isEmpty ? null : s('address').trim(),
          'en': s('emergencyName').isEmpty ? null : s('emergencyName').trim(),
          'er': s('emergencyRelation').isEmpty ? null : s('emergencyRelation'),
          'ep': s('emergencyPhone').isEmpty ? null : s('emergencyPhone').trim(),
        });
        return accountRow(tx, upd.first.toColumnMap()['username'] as String);
      });
      return json(toAccount(updated, actor, storeOf(cfg), cfg.s3avatarPublic));
    } on _Http catch (h) {
      return json({'message': h.message}, status: h.status);
    }
  });

  r.patch('/employees/<username>/active', (Request req, String username) async {
    try {
      final actor = await requireSuperAdmin(req);
      final b = await readJson(req);
      final active = b['active'] == true;
      final updated = await db.pool.runTx((tx) async {
        final cur = await tx.execute(
          Sql.named('SELECT * FROM users WHERE username=@u'),
          parameters: {'u': username.trim().toLowerCase()},
        );
        if (cur.isEmpty) throw const _Http(404, 'Karyawan tidak ditemukan.');
        final old = cur.first.toColumnMap().map((k, v) => MapEntry(k.toString(), v));
        if ((old['username'] as String) == actor['username']) {
          throw const _Http(403, 'Anda tidak dapat menonaktifkan akun Anda sendiri.');
        }
        if (!canManageRole(actor['role'] as String, old['role'] as String)) {
          throw _Http(403, '${actor['role']} tidak dapat mengubah status akun ${old['role']}.');
        }
        final upd = await tx.execute(
          Sql.named('UPDATE users SET active=@a, updated_at=now() WHERE username=@u RETURNING username'),
          parameters: {'a': active, 'u': (old['username'] as String)},
        );
        if (!active) {
          await tx.execute(Sql.named(
            'UPDATE sessions SET revoked_at=now() WHERE user_id=@i::uuid AND revoked_at IS NULL',
          ), parameters: {'i': (old['id'] as Object).toString()});
        }
        return accountRow(tx, upd.first.toColumnMap()['username'] as String);
      });
      return json(toAccount(updated, actor, storeOf(cfg), cfg.s3avatarPublic));
    } on _Http catch (h) {
      return json({'message': h.message}, status: h.status);
    }
  });

  r.delete('/employees/<username>', (Request req, String username) async {
    try {
      final actor = await requireSuperAdmin(req);
      final name = username.trim().toLowerCase();
      await db.pool.runTx((tx) async {
        final cur = await tx.execute(
          Sql.named('SELECT * FROM users WHERE username=@u'),
          parameters: {'u': name},
        );
        if (cur.isEmpty) throw const _Http(404, 'Karyawan tidak ditemukan.');
        final old = cur.first.toColumnMap().map((k, v) => MapEntry(k.toString(), v));
        if ((old['username'] as String) == actor['username']) {
          throw const _Http(403, 'Anda tidak dapat menghapus akun Anda sendiri.');
        }
        if (!canManageRole(actor['role'] as String, old['role'] as String)) {
          throw _Http(403, ' tidak dapat menghapus akun .');
        }
        await tx.execute(
          Sql.named('DELETE FROM users WHERE username=@u'),
          parameters: {'u': name},
        );
      });
      return json({'ok': true});
    } on _Http catch (h) {
      return json({'message': h.message}, status: h.status);
    }
  });

  r.post('/employees/<username>/reset-password', (Request req, String username) async {
    try {
      final actor = await requireSuperAdmin(req);
      final password = await db.pool.runTx((tx) async {
        final cur = await tx.execute(
          Sql.named('SELECT * FROM users WHERE username=@u'),
          parameters: {'u': username.trim().toLowerCase()},
        );
        if (cur.isEmpty) throw const _Http(404, 'Karyawan tidak ditemukan.');
        final old = cur.first.toColumnMap().map((k, v) => MapEntry(k.toString(), v));
        if ((old['username'] as String) == actor['username']) {
          throw const _Http(403, 'Untuk akun Anda sendiri, gunakan Profil > Ganti password.');
        }
        if (!canManageRole(actor['role'] as String, old['role'] as String)) {
          throw _Http(403, '${actor['role']} tidak dapat mereset password akun ${old['role']}.');
        }
        if (old['active'] != true) {
          throw const _Http(400, 'Akun nonaktif. Aktifkan akun terlebih dahulu.');
        }
        final pw = tempPassword();
        await tx.execute(
          Sql.named('UPDATE users SET password_hash=@p, must_change_password=TRUE, updated_at=now() WHERE username=@u'),
          parameters: {'p': BCrypt.hashpw(pw, BCrypt.gensalt()), 'u': (old['username'] as String)},
        );
        await tx.execute(Sql.named(
          'UPDATE sessions SET revoked_at=now() WHERE user_id=@i::uuid AND revoked_at IS NULL',
        ), parameters: {'i': (old['id'] as Object).toString()});
        return pw;
      });
      return json({'temporaryPassword': password});
    } on _Http catch (h) {
      return json({'message': h.message}, status: h.status);
    }
  });

  r.put('/settings/registration', (Request req) async {
    final u = await authedUser(req, db, cfg);
    if (u == null) return json({'message': 'Sesi berakhir. Silakan masuk kembali.'}, status: 401);
    if (u['role'] != 'superadmin') {
      return json(
          {'message': 'Hanya Super Admin yang dapat membuka atau menutup pendaftaran.'},
          status: 403);
    }
    final b = await readJson(req);
    final open = b['open'] == true;
    await db.pool.runTx((tx) => tx.execute(
          Sql.named(
              'INSERT INTO settings(key,value) VALUES(\'registration_open\',@v) ON CONFLICT (key) DO UPDATE SET value=@v'),
          parameters: {'v': open ? 'true' : 'false'},
        ));
    return json({'open': open});
  });

  return r;
}
