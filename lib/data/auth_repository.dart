import 'app_exception.dart';

export 'app_exception.dart';
export 'registration.dart';

/// Kontrak autentikasi (implementasi: `ApiAuthRepository`).
abstract class AuthRepository {
  /// Mengembalikan sesi berisi token yang disimpan aplikasi agar pengguna
  /// tetap masuk setelah aplikasi dibuka ulang / web di-refresh.
  ///
  /// Pesan galat dibedakan: username tak dikenal → "tidak ditemukan",
  /// password salah → "password salah" (keputusan produk: kejelasan bagi
  /// pengguna didahulukan; akibatnya keberadaan suatu akun memang bisa
  /// ditebak dari pesan ini). Server WAJIB membatasi laju: 5x gagal
  /// beruntun untuk satu username mengunci login selama 15 menit. Pesan
  /// galat menyebut sisa waktu tunggu; login yang berhasil menghapus
  /// hitungan gagal.
  /// Super Admin melihat akun lain tanpa bisa mengubah data.
  Future<({String token, AuthUser user, DateTime expiresAt})> impersonate(
    AuthUser actor, {
    required String username,
  });

  Future<AuthSession> login({
    required String username,
    required String password,
  });

  /// Verifikasi password user yang sedang login (untuk gate sensitif seperti slip gaji).
  Future<void> verifyPassword({
    required String password,
  });

  /// Memulihkan sesi dari token tersimpan. Melempar [AuthException] bila
  /// token tidak valid, kedaluwarsa (umur sesi 30 hari sejak login), atau
  /// akun sudah dinonaktifkan.
  Future<AuthUser> restoreSession(String token);

  /// Mencabut token di server. Aplikasi tetap menghapus token lokal
  /// walaupun panggilan ini gagal.
  Future<void> logout(String token);

  /// Mencabut SEMUA sesi milik [user] kecuali [currentToken] (mis. "keluar
  /// dari semua perangkat lain"). Server WAJIB mencatat semua token yang
  /// diterbitkannya agar bisa mencabut yang lain.
  Future<void> logoutOthers(AuthUser user, {required String currentToken});

  /// Langkah 1 lupa password: memastikan username terdaftar.
  /// Server WAJIB membatasi laju (5x gagal → kunci 15 menit).
  Future<void> verifyUsername(String username);

  /// Langkah 2 lupa password: mencocokkan NIK KTP dengan username.
  /// Mengembalikan token reset yang wajib dipakai di langkah 3.
  /// Token hanya berlaku 30 menit dan sekali pakai; permintaan baru
  /// menggugurkan token sebelumnya milik akun yang sama.
  /// Server WAJIB membatasi laju (5x gagal → kunci 15 menit).
  Future<String> verifyNik({required String username, required String nik});

  /// Langkah 3 lupa password: menyimpan password baru. Token kedaluwarsa
  /// atau sudah dipakai melempar [AuthException] dan alur harus diulang
  /// dari langkah 1. Password baru wajib memenuhi kekuatan minimum yang
  /// sama dengan pendaftaran.
  Future<void> resetPassword({
    required String resetToken,
    required String newPassword,
  });
}

/// Empat role pengguna Prasasti Connect.
enum UserRole {
  staff('Staff'),
  manager('Manager'),
  bod('BOD'),
  superadmin('Super Admin');

  const UserRole(this.label);

  final String label;

  /// Hak kelola pengumuman (tambah/ubah/hapus) — Manager & Super Admin.
  bool get canManageAnnouncements =>
      this == UserRole.manager ||
      this == UserRole.bod ||
      this == UserRole.superadmin;

  /// Hak melihat siapa saja yang sudah/belum membaca pengumuman — semua
  /// role.
  bool get canViewAnnouncementReaders => true;

  /// Semua role boleh membuat event. Perubahan dihitung per event oleh
  /// server: Manager/BOD/Super Admin atau pembuatnya sendiri.
  bool get canManageEvents => true;

  /// Mengatur ambang nilai PO (event kecil/sedang/besar) — Manager &
  /// Super Admin.
  bool get canManageEventThresholds =>
      this == UserRole.manager ||
      this == UserRole.bod ||
      this == UserRole.superadmin;

  /// Menyetujui / menolak cuti & koreksi absensi karyawan lain.
  bool get canReviewRequests =>
      this == UserRole.manager ||
      this == UserRole.bod ||
      this == UserRole.superadmin;

  /// Membuka menu Karyawan (daftar, tambah, ubah, nonaktifkan, reset
  /// password).
  bool get canManageEmployees =>
      this == UserRole.manager ||
      this == UserRole.bod ||
      this == UserRole.superadmin;

  /// Membuka menu Laporan — BOD & Super Admin.
  bool get canViewReports =>
      this == UserRole.bod || this == UserRole.superadmin;

  /// Mengatur lokasi & radius absen — hanya Super Admin.
  bool get canManageAttendanceLocations => this == UserRole.superadmin;

  /// Apakah role ini boleh mengelola (dan memberikan) role [target].
  /// - Super Admin: semua role.
  /// - Manager & BOD: hanya Staff.
  /// Aturan yang sama dipakai untuk persetujuan cuti/koreksi.
  bool canManageRole(UserRole target) => switch (this) {
    UserRole.superadmin => true,
    UserRole.manager => target == UserRole.staff,
    UserRole.bod => target == UserRole.staff,
    UserRole.staff => false,
  };

  /// Role yang boleh dipilih saat membuat / mengubah akun.
  List<UserRole> get assignableRoles => [
    for (final r in UserRole.values)
      if (canManageRole(r)) r,
  ];
}

class AuthUser {
  const AuthUser({
    required this.username,
    required this.fullName,
    required this.role,
    this.division = '',
    this.mustChangePassword = false,
    this.profileIncomplete = false,
  });

  final String username;
  final String fullName;
  final UserRole role;
  final String division;

  /// Login pertama (password sementara): wajib ganti sebelum masuk.
  final bool mustChangePassword;

  /// Data diri belum lengkap: wajib isi formulir sebelum masuk.
  final bool profileIncomplete;

  /// Wajib onboarding (ganti password dan/atau lengkapi profil).
  bool get needsOnboarding => mustChangePassword || profileIncomplete;

  /// Nama depan untuk sapaan.
  String get firstName => fullName.trim().split(RegExp(r'\s+')).first;
}

/// Pengguna yang login + token sesinya.
class AuthSession {
  const AuthSession({required this.token, required this.user});

  final String token;
  final AuthUser user;
}

class AuthException extends AppException {
  const AuthException(super.message);
}
