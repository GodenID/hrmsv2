import 'package:prasasti_server/validate.dart';
import 'package:test/test.dart';

void main() {
  group('validateEmployeeId', () {
    test('wajib diisi', () {
      expect(validateEmployeeId(null), 'Nomor Induk Karyawan wajib diisi');
      expect(validateEmployeeId('  '), 'Nomor Induk Karyawan wajib diisi');
    });

    test('maksimal 16 karakter, format bebas', () {
      expect(validateEmployeeId('PG-0201'), isNull);
      expect(validateEmployeeId('001/HR 2026'), isNull);
      expect(validateEmployeeId('1234567890123456'), isNull);
      expect(
        validateEmployeeId('12345678901234567'),
        'Nomor Induk Karyawan maksimal 16 karakter',
      );
    });
  });

  group('parseEmployeeIdUpdates', () {
    test('menerima daftar valid', () {
      final items = parseEmployeeIdUpdates([
        {'username': 'Budi', 'employeeId': 'PG-0201'},
        {'username': 'sari', 'employeeId': '001/HR'},
      ]);
      expect(items, hasLength(2));
      expect(items[0].username, 'budi');
      expect(items[0].employeeId, 'PG-0201');
      expect(items[1].employeeId, '001/HR');
    });

    test('menolak daftar kosong', () {
      expect(
        () => parseEmployeeIdUpdates([]),
        throwsA(
          isA<EmployeeIdBulkException>()
              .having((e) => e.status, 'status', 422)
              .having(
                (e) => e.message,
                'message',
                'Daftar perubahan wajib diisi.',
              ),
        ),
      );
    });

    test('menolak nomor induk kosong', () {
      expect(
        () => parseEmployeeIdUpdates([
          {'username': 'budi', 'employeeId': ' '},
        ]),
        throwsA(
          isA<EmployeeIdBulkException>()
              .having((e) => e.status, 'status', 422)
              .having((e) => e.message, 'message', contains('wajib diisi')),
        ),
      );
    });

    test('menolak nomor induk lebih dari 16 karakter', () {
      expect(
        () => parseEmployeeIdUpdates([
          {'username': 'budi', 'employeeId': '12345678901234567'},
        ]),
        throwsA(
          isA<EmployeeIdBulkException>().having(
            (e) => e.message,
            'message',
            contains('maksimal 16 karakter'),
          ),
        ),
      );
    });

    test('menolak nomor induk ganda di daftar', () {
      expect(
        () => parseEmployeeIdUpdates([
          {'username': 'budi', 'employeeId': 'PG-0001'},
          {'username': 'sari', 'employeeId': 'PG-0001'},
        ]),
        throwsA(
          isA<EmployeeIdBulkException>()
              .having((e) => e.status, 'status', 409)
              .having((e) => e.message, 'message', contains('duplikat')),
        ),
      );
    });

    test('menolak username ganda di daftar (tanpa beda huruf besar)', () {
      expect(
        () => parseEmployeeIdUpdates([
          {'username': 'budi', 'employeeId': 'PG-0001'},
          {'username': 'BUDI', 'employeeId': 'PG-0002'},
        ]),
        throwsA(
          isA<EmployeeIdBulkException>().having(
            (e) => e.message,
            'message',
            contains('lebih dari sekali'),
          ),
        ),
      );
    });
  });
}
