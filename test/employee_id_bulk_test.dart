import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';

import 'package:hrms_app/core/session_storage.dart';
import 'package:hrms_app/data/api/api_employee_repository.dart';
import 'package:hrms_app/data/auth_repository.dart';
import 'package:hrms_app/data/employee_repository.dart';

void main() {
  group('EmployeeRules.validateEmployeeId', () {
    test('wajib diisi', () {
      expect(
        EmployeeRules.validateEmployeeId(null),
        'Nomor Induk Karyawan wajib diisi',
      );
      expect(
        EmployeeRules.validateEmployeeId('   '),
        'Nomor Induk Karyawan wajib diisi',
      );
    });

    test('maksimal 16 karakter tanpa format khusus', () {
      expect(EmployeeRules.validateEmployeeId('A'), isNull);
      expect(EmployeeRules.validateEmployeeId('PG-0201'), isNull);
      expect(EmployeeRules.validateEmployeeId('001/HR 2026'), isNull);
      expect(EmployeeRules.validateEmployeeId('1234567890123456'), isNull);
      expect(
        EmployeeRules.validateEmployeeId('12345678901234567'),
        'Nomor Induk Karyawan maksimal 16 karakter',
      );
    });
  });

  group('EmployeeRules.parseEmployeeIdBulk', () {
    test('parse baris username, nomor induk', () {
      final result = EmployeeRules.parseEmployeeIdBulk(
        'Budi, PG-0201\n'
        '\n'
        'sari;001/HR\n'
        '@goden\tPG-0001\n',
      );
      expect(result.errors, isEmpty);
      expect(result.isValid, isTrue);
      expect(result.entries, hasLength(3));
      expect(result.entries[0].line, 1);
      expect(result.entries[0].username, 'budi');
      expect(result.entries[0].employeeId, 'PG-0201');
      expect(result.entries[1].line, 3);
      expect(result.entries[1].username, 'sari');
      expect(result.entries[1].employeeId, '001/HR');
      expect(result.entries[2].line, 4);
      expect(result.entries[2].username, 'goden');
      expect(result.entries[2].employeeId, 'PG-0001');
    });

    test('format salah dilaporkan dengan nomor baris', () {
      final result = EmployeeRules.parseEmployeeIdBulk(
        'budi\n'
        'sari, PG-0002, ekstra\n'
        'goden, PG-0003\n',
      );
      expect(result.isValid, isFalse);
      expect(result.entries, hasLength(1));
      expect(result.entries.single.username, 'goden');
      expect(result.errors, hasLength(2));
      expect(result.errors[0], contains('Baris 1:'));
      expect(result.errors[1], contains('Baris 2:'));
    });

    test('username dan nomor induk wajib valid', () {
      final result = EmployeeRules.parseEmployeeIdBulk(
        'ab, PG-0001\n'
        'Budi, \n'
        'Sari, 12345678901234567\n',
      );
      expect(result.entries, isEmpty);
      expect(result.errors, hasLength(3));
      expect(result.errors[0], contains('Baris 1:'));
      expect(result.errors[1], contains('Baris 2: Nomor Induk Karyawan wajib diisi'));
      expect(result.errors[2], contains('maksimal 16 karakter'));
    });

    test('duplikat username dan nomor induk ditolak', () {
      final result = EmployeeRules.parseEmployeeIdBulk(
        'budi, PG-0001\n'
        'budi, PG-0002\n'
        'sari, PG-0001\n',
      );
      expect(result.entries, hasLength(1));
      expect(result.errors, hasLength(2));
      expect(result.errors[0], contains('username "budi" sudah ada di baris 1'));
      expect(result.errors[1], contains('"PG-0001" duplikat dengan baris 1'));
    });

    test('kosong diberi petunjuk', () {
      final result = EmployeeRules.parseEmployeeIdBulk('  \n\n');
      expect(result.entries, isEmpty);
      expect(result.errors, hasLength(1));
      expect(result.errors.single, contains('Belum ada baris'));
    });
  });

  group('ApiEmployeeRepository.bulkUpdateEmployeeIds', () {
    test('mengirim PATCH /employees/bulk dan mengembalikan jumlah', () async {
      late http.Request captured;
      final client = MockClient((request) async {
        captured = request;
        return http.Response(jsonEncode({'updated': 2}), 200);
      });
      final repo = ApiEmployeeRepository(
        client: client,
        baseUrl: 'https://api.test',
        sessionStorage: MemorySessionStorage('token'),
      );
      const actor = AuthUser(
        username: 'goden',
        fullName: 'Goden',
        role: UserRole.superadmin,
      );
      final updated = await repo.bulkUpdateEmployeeIds(
        actor,
        items: {'budi': 'PG-0201', 'sari': 'PG-0202'},
      );
      expect(updated, 2);
      expect(captured.method, 'PATCH');
      expect(captured.url.path, '/employees/bulk');
      expect(captured.headers['authorization'], 'Bearer token');
      expect(jsonDecode(captured.body), {
        'items': [
          {'username': 'budi', 'employeeId': 'PG-0201'},
          {'username': 'sari', 'employeeId': 'PG-0202'},
        ],
      });
    });

    test('pesan galat server diteruskan ke pengguna', () async {
      final client = MockClient(
        (_) async => http.Response(
          jsonEncode({'message': 'Nomor Induk Karyawan sudah dipakai.'}),
          409,
        ),
      );
      final repo = ApiEmployeeRepository(
        client: client,
        baseUrl: 'https://api.test',
        sessionStorage: MemorySessionStorage('token'),
      );
      const actor = AuthUser(
        username: 'goden',
        fullName: 'Goden',
        role: UserRole.superadmin,
      );
      await expectLater(
        repo.bulkUpdateEmployeeIds(actor, items: {'budi': 'PG-0201'}),
        throwsA(
          isA<AppException>().having(
            (e) => e.message,
            'message',
            'Nomor Induk Karyawan sudah dipakai.',
          ),
        ),
      );
    });
  });
}
