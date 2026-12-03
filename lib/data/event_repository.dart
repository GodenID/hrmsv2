import 'package:flutter/foundation.dart';

import '../core/utils/currency_format.dart';
import 'auth_repository.dart';

/// Kontrak event.
///
/// - Semua role: melihat event & mendaftarkan diri sebagai crew.
/// - Manager & Super Admin: membuat, mengubah & menghapus event; mengelola
///   daftar kategori event; menambah entity event; mengatur ambang nilai PO
///   (kecil/sedang/besar).
/// - Nilai PO terlihat semua role (keputusan produk).
/// - Server mengingatkan crew pada hari-H event berlangsung.
///
/// Implementasi WAJIB menegakkan aturan ini di server.
abstract class EventRepository {
  Listenable get changes;

  Future<EventThresholds> fetchThresholds();

  Future<EventThresholds> updateThresholds(
    AuthUser actor,
    EventThresholds thresholds,
  );

  /// Semua kategori event (untuk formulir). Semua role boleh melihat.
  Future<List<EventCategory>> fetchCategories(AuthUser viewer);

  /// Tambah ([id] null) / ubah nama kategori — Manager & Super Admin.
  /// Nama wajib unik (abaikan kapitalisasi).
  Future<EventCategory> saveCategory(
    AuthUser actor, {
    String? id,
    required String name,
  });

  /// Hapus kategori — Manager & Super Admin. Ditolak bila kategori masih
  /// dipakai event (pesan menyebut jumlahnya); minimal satu kategori
  /// tersisa.
  Future<void> deleteCategory(AuthUser actor, {required String id});

  /// Semua entity event, termasuk yang nonaktif. Formulir hanya menampilkan
  /// yang aktif (plus entity event yang sedang diubah).
  Future<List<EventEntity>> fetchEntities(AuthUser viewer);

  /// Menambah entity baru — Manager & Super Admin. Nama wajib unik
  /// (abaikan kapitalisasi).
  Future<EventEntity> createEntity(AuthUser actor, {required String name});

  /// Mengubah nama dan/atau status aktif entity — Manager & Super Admin.
  /// Nama wajib unik (abaikan kapitalisasi).
  Future<EventEntity> updateEntity(
    AuthUser actor, {
    required String id,
    required String name,
    required bool active,
  });

  /// Hapus entity — Manager & Super Admin. Ditolak bila entity masih dipakai
  /// event (pesan menyebut jumlahnya).
  Future<void> deleteEntity(AuthUser actor, {required String id});

  /// Semua bagian event (Master data), termasuk jumlah partisipan pemakai.
  Future<List<CrewRole>> fetchCrewRoles(AuthUser actor);

  /// Tambah bagian event baru — Super Admin.
  Future<CrewRole> createCrewRole(AuthUser actor, {required String label});

  /// Hapus bagian event — Super Admin. Ditolak bila masih dipakai
  /// partisipan, dan minimal satu bagian harus tersisa.
  Future<void> deleteCrewRole(AuthUser actor, {required String id});

  /// Semua event, terdekat lebih dulu (urut tanggal mulai).
  Future<List<EventItem>> fetchEvents(AuthUser viewer);

  Future<EventItem> fetchEvent(AuthUser viewer, {required String id});

  /// Tanggal selesai ≥ tanggal mulai (event 1 hari: isi sama dengan mulai).
  Future<EventItem> createEvent(
    AuthUser actor, {
    required String name,
    required String company,
    required String categoryId,
    required String entityId,
    required DateTime startDate,
    required DateTime endDate,
    required String location,
    required int poValue,
  });

  Future<EventItem> updateEvent(
    AuthUser actor, {
    required String id,
    required String name,
    required String company,
    required String categoryId,
    required String entityId,
    required DateTime startDate,
    required DateTime endDate,
    required String location,
    required int poValue,
  });

  /// Menghapus event (mis. batal diadakan). Seluruh tim event menerima
  /// notifikasi pembatalan.
  Future<void> deleteEvent(AuthUser actor, {required String id});

  /// Mendaftarkan / mengubah bagian pengguna sendiri di event.
  /// Satu orang satu bagian per event.
  Future<EventItem> joinEvent(
    AuthUser user, {
    required String id,
    required CrewRole role,
    required String note,

    /// Hari yang diikuti. Kosong = semua hari event.
    List<DateTime> dates = const [],
  });

  Future<EventItem> leaveEvent(AuthUser user, {required String id});

  /// Super Admin mengubah bagian/catatan partisipan event.
  Future<EventItem> updateCrew(
    AuthUser actor, {
    required String eventId,
    required String username,
    required String role,
    required String note,

    /// Kosong = hanya [role].
    List<String> roles = const [],

    /// Kosong = semua hari event.
    List<DateTime> dates = const [],
  });

  /// Super Admin menghapus partisipan event.
  Future<EventItem> removeCrew(
    AuthUser actor, {
    required String eventId,
    required String username,
  });
}

/// Bagian di dalam tim event. Daftar awalnya tetap, lalu Super Admin dapat
/// menambah/menghapusnya di Master data. [code] yang disimpan pada crew,
/// sehingga label aman berubah tanpa memutus keanggotaan.
class CrewRole {
  const CrewRole({
    required this.id,
    required this.code,
    required this.label,
    required this.noteHint,
    this.requiresNote = false,
    this.used = 0,
  });

  /// ID baris master data; kosong untuk bagian bawaan yang belum dimuat.
  final String id;
  final String code;
  final String label;
  final String noteHint;

  /// PIC wajib menjelaskan bagian apa; bagian lain tidak.
  final bool requiresNote;

  /// Jumlah partisipan yang memakai bagian ini (untuk Master data).
  final int used;

  static const crew = CrewRole(
    id: '',
    code: 'crew',
    label: 'Crew',
    noteHint: 'mis. Crew panggung, crew logistik',
  );
  static const pic = CrewRole(
    id: '',
    code: 'pic',
    label: 'PIC',
    noteHint: 'mis. PIC Venue, PIC Talent, PIC Konsumsi',
    requiresNote: true,
  );
  static const pm = CrewRole(
    id: '',
    code: 'pm',
    label: 'PM',
    noteHint: 'mis. Project manager utama',
  );
  static const sla = CrewRole(
    id: '',
    code: 'sla',
    label: 'SLA',
    noteHint: 'Tambahkan keterangan bila perlu',
  );
  static const slb = CrewRole(
    id: '',
    code: 'slb',
    label: 'SLB',
    noteHint: 'Tambahkan keterangan bila perlu',
  );
  static const slc = CrewRole(
    id: '',
    code: 'slc',
    label: 'SLC',
    noteHint: 'Tambahkan keterangan bila perlu',
  );
  static const design = CrewRole(
    id: '',
    code: 'design',
    label: 'Design',
    noteHint: 'mis. Desain panggung, materi publikasi',
  );

  static const defaults = <CrewRole>[crew, pic, pm, sla, slb, slc, design];

  @override
  bool operator ==(Object other) => other is CrewRole && other.code == code;

  @override
  int get hashCode => code.hashCode;
}

enum EventSize {
  small('Kecil'),
  medium('Sedang'),
  large('Besar'),
  overLimit('Melebihi batas');

  const EventSize(this.label);

  final String label;
}

/// Ambang nilai PO dari Manager / Super Admin. Setiap angka adalah nilai
/// PO MAKSIMAL untuk kategorinya.
class EventThresholds {
  const EventThresholds({
    required this.smallMax,
    required this.mediumMax,
    required this.largeMax,
  });

  final int smallMax;
  final int mediumMax;
  final int largeMax;

  EventSize classify(int poValue) {
    if (poValue <= smallMax) return EventSize.small;
    if (poValue <= mediumMax) return EventSize.medium;
    if (poValue <= largeMax) return EventSize.large;
    return EventSize.overLimit;
  }

  /// Penjelasan rentang, mis. "Rp50.000.001 – Rp200.000.000".
  String rangeLabel(EventSize size) => switch (size) {
    EventSize.small => 's.d. ${Rupiah.format(smallMax)}',
    EventSize.medium =>
      '${Rupiah.format(smallMax + 1)} – ${Rupiah.format(mediumMax)}',
    EventSize.large =>
      '${Rupiah.format(mediumMax + 1)} – ${Rupiah.format(largeMax)}',
    EventSize.overLimit => 'di atas ${Rupiah.format(largeMax)}',
  };

  /// Pesan galat bila tidak valid, null bila valid.
  String? validate() {
    if (smallMax <= 0 || mediumMax <= 0 || largeMax <= 0) {
      return 'Semua batas harus lebih dari Rp 0.';
    }
    if (smallMax >= mediumMax) {
      return 'Batas event sedang harus lebih besar dari batas event kecil.';
    }
    if (mediumMax >= largeMax) {
      return 'Batas event besar harus lebih besar dari batas event sedang.';
    }
    return null;
  }
}

class CrewMember {
  const CrewMember({
    required this.username,
    required this.fullName,
    required this.role,
    required this.note,
    required this.joinedAt,
    this.roles = const [],
    this.dates = const [],
  });

  final String username;
  final String fullName;
  final CrewRole role;

  /// Semua bagian yang dipegang. Kosong = hanya [role].
  final List<CrewRole> roles;
  final String note;
  final DateTime joinedAt;

  /// Hari yang diikuti. Kosong = semua hari event (data lama).
  final List<DateTime> dates;

  List<CrewRole> get effectiveRoles => roles.isEmpty ? [role] : roles;
}

/// Kategori event (Employee Gathering, Family Gathering, dsb.) yang
/// dikelola Manager & Super Admin.
class EventCategory {
  const EventCategory({required this.id, required this.name});

  final String id;
  final String name;
}

/// Entity penyelenggara event (mis. PT Prasasti Group). Dibuat Manager &
/// Super Admin langsung dari formulir event, lalu dipilih per event.
class EventEntity {
  const EventEntity({
    required this.id,
    required this.name,
    this.active = true,
  });

  final String id;
  final String name;

  /// Entity nonaktif tidak muncul di pilihan event baru, tetapi tetap
  /// tampil pada event yang sudah memakainya.
  final bool active;

  @override
  bool operator ==(Object other) => other is EventEntity && other.id == id;

  @override
  int get hashCode => id.hashCode;
}

class EventItem {
  const EventItem({
    required this.id,
    required this.name,
    required this.company,
    required this.category,
    required this.startDate,
    required this.endDate,
    required this.location,
    required this.size,
    required this.createdBy,
    required this.crew,
    this.entity,
    this.poValue,
    this.crewRoles = CrewRole.defaults,
  });

  final String id;
  final String name;

  /// Perusahaan penyelenggara / klien event.
  final String company;

  final EventCategory category;

  /// Entity pemilik event; null untuk event lama yang dibuat sebelum entity
  /// ada.
  final EventEntity? entity;

  /// Tanggal mulai. Event 1 hari: [endDate] sama dengan ini.
  final DateTime startDate;
  final DateTime endDate;
  final String location;

  /// null bila peminta tidak berhak melihat nilai PO.
  final int? poValue;

  /// Dihitung server dari nilai PO & ambang saat ini.
  final EventSize size;
  final String createdBy;

  /// Diurutkan per bagian lalu nama.
  final List<CrewMember> crew;

  /// Bagian tim yang berlaku untuk event ini (master data global).
  final List<CrewRole> crewRoles;

  bool get isMultiDay =>
      startDate.year != endDate.year ||
      startDate.month != endDate.month ||
      startDate.day != endDate.day;

  CrewMember? memberFor(String username) {
    for (final m in crew) {
      if (m.username == username) return m;
    }
    return null;
  }
}
