// Cerminan aturan validasi Flutter (EmployeeRules, RegistrationRules,
// Validators). Server memvalidasi ulang semuanya.

final RegExp usernameRe = RegExp(r'^[a-z][a-z0-9._]{2,29}$');
final RegExp nikRe = RegExp(r'^\d{16}$');
final RegExp emailRe = RegExp(r'^[^\s@]+@[^\s@]+\.[^\s@]+$');
final RegExp phoneRe = RegExp(r'^\+?[\d\s-]{9,20}$');

String? validateUsername(String? v) {
  final s = (v ?? '').trim();
  if (s.isEmpty) return 'Username wajib diisi';
  if (!usernameRe.hasMatch(s)) {
    return '3–30 karakter: huruf kecil, angka, titik, atau garis bawah; diawali huruf';
  }
  return null;
}

String? validateFullName(String? v) {
  final s = (v ?? '').trim();
  if (s.isEmpty) return 'Nama lengkap wajib diisi';
  if (s.length < 3) return 'Minimal 3 karakter';
  return null;
}

String? validateNik(String? v) {
  final s = (v ?? '').trim();
  if (s.isEmpty) return 'NIK wajib diisi';
  if (!nikRe.hasMatch(s)) return 'NIK harus 16 digit angka (saat ini ${s.length} digit)';
  return null;
}

/// Nomor Induk Karyawan (employee_id): wajib, maks 16 karakter, format bebas.
/// Sama dengan EmployeeRules.validateEmployeeId di Flutter.
const int maxEmployeeIdLength = 16;

String? validateEmployeeId(String? v) {
  final s = (v ?? '').trim();
  if (s.isEmpty) return 'Nomor Induk Karyawan wajib diisi';
  if (s.length > maxEmployeeIdLength) {
    return 'Nomor Induk Karyawan maksimal $maxEmployeeIdLength karakter';
  }
  return null;
}

/// Satu item update massal Nomor Induk Karyawan.
class EmployeeIdUpdate {
  const EmployeeIdUpdate({required this.username, required this.employeeId});

  final String username;
  final String employeeId;
}

/// Galat validasi update massal Nomor Induk Karyawan (status + pesan).
class EmployeeIdBulkException implements Exception {
  const EmployeeIdBulkException(this.status, this.message);

  final int status;
  final String message;

  @override
  String toString() => message;
}

/// Validasi payload `items` untuk PATCH /employees/bulk.
/// Menolak daftar kosong, item tidak valid, username ganda, dan nomor induk
/// ganda di dalam daftar yang sama.
List<EmployeeIdUpdate> parseEmployeeIdUpdates(Object? rawItems) {
  if (rawItems is! List || rawItems.isEmpty) {
    throw const EmployeeIdBulkException(422, 'Daftar perubahan wajib diisi.');
  }
  if (rawItems.length > 500) {
    throw const EmployeeIdBulkException(
      422,
      'Maksimal 500 karyawan per sekali ubah.',
    );
  }
  final updates = <String, String>{};
  final idOwners = <String, String>{};
  for (final raw in rawItems) {
    final m = raw is Map
        ? raw.map((k, v) => MapEntry(k.toString(), v))
        : const <String, dynamic>{};
    final username =
        ((m['username'] ?? '') as Object).toString().trim().toLowerCase();
    if (username.isEmpty) {
      throw const EmployeeIdBulkException(422, 'Username wajib diisi.');
    }
    final uErr = validateUsername(username);
    if (uErr != null) {
      throw EmployeeIdBulkException(422, '$uErr (username: "$username").');
    }
    final eid = ((m['employeeId'] ?? '') as Object).toString().trim();
    final idErr = validateEmployeeId(eid);
    if (idErr != null) {
      throw EmployeeIdBulkException(422, '$idErr (username: $username).');
    }
    if (updates.containsKey(username)) {
      throw EmployeeIdBulkException(
        422,
        'Username "$username" muncul lebih dari sekali.',
      );
    }
    final prevOwner = idOwners[eid];
    if (prevOwner != null) {
      throw EmployeeIdBulkException(
        409,
        'Nomor Induk Karyawan "$eid" duplikat untuk $prevOwner dan $username.',
      );
    }
    idOwners[eid] = username;
    updates[username] = eid;
  }
  return [
    for (final e in updates.entries)
      EmployeeIdUpdate(username: e.key, employeeId: e.value),
  ];
}

String? validateEmail(String? v) {
  final s = (v ?? '').trim();
  if (s.isEmpty) return 'Email wajib diisi';
  if (!emailRe.hasMatch(s)) return 'Format email tidak valid';
  return null;
}

String? validatePhone(String? v) {
  final s = (v ?? '').trim();
  if (s.isEmpty) return 'Nomor telepon wajib diisi';
  final digits = s.replaceAll(RegExp(r'\D'), '').length;
  if (!phoneRe.hasMatch(s) || digits < 10 || digits > 13) {
    return 'Nomor telepon 10–13 digit, mis. 0812-3456-7890';
  }
  return null;
}

String canonicalPhone(String raw) {
  final digits = raw.replaceAll(RegExp(r'\D'), '');
  return digits.startsWith('62') ? '0${digits.substring(2)}' : digits;
}

/// Aturan password: sama dengan Flutter — semua kriteria wajib terpenuhi
/// (8+ karakter, besar+kecil, angka, tidak memuat username).
bool passwordOk(String password, String username) {
  if (password.length < 8) return false;
  if (!RegExp(r'[A-Z]').hasMatch(password)) return false;
  if (!RegExp(r'[a-z]').hasMatch(password)) return false;
  if (!RegExp(r'\d').hasMatch(password)) return false;
  final name = username.trim().toLowerCase();
  if (name.length >= 3 && password.toLowerCase().contains(name)) return false;
  return true;
}

/// Divisi & jabatan kini berupa master data di database (tabel `divisions`
/// dan `positions`), dikelola Super Admin lewat `/master/...`.

const Set<String> employmentStatuses = {
  'permanent',
  'contract',
  'internship',
  'external',
};

const Set<String> genders = {'male', 'female'};

const Set<String> emergencyRelations = {
  'parent',
  'spouse',
  'sibling',
  'child',
  'relative',
  'friend',
  'other',
};
