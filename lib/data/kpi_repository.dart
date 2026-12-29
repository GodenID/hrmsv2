import 'dart:convert';

import 'package:http/http.dart' as http;

import '../core/session_storage.dart';
import 'api/api_time.dart';
import 'auth_repository.dart';

class KpiEntry {
  const KpiEntry({
    required this.id,
    required this.assignmentId,
    required this.periodMonth,
    required this.projectName,
    required this.amount,
    required this.clientName,
    required this.note,
    required this.percentValue,
    required this.entryDate,
    required this.targetValue,
    required this.actualValue,
    required this.isDone,
    required this.createdBy,
    required this.createdAt,
  });
  final String id;
  final String assignmentId;
  final String periodMonth; // YYYY-MM
  final String projectName;
  final int amount;
  final String clientName;
  final String note;
  final double? percentValue;
  final DateTime? entryDate;
  final double? targetValue;
  final double? actualValue;
  final bool isDone;
  final String createdBy;
  final DateTime createdAt;
}

class KpiAssignment {
  const KpiAssignment({
    required this.id,
    required this.username,
    required this.fullName,
    required this.title,
    required this.kind,
    this.dailyTarget,
    this.entityId,
    this.entityName,
    this.templateId,
    required this.createdBy,
    required this.createdAt,
    required this.entries,
  });
  final String id;
  final String username;
  final String fullName;
  final String title;
  final String kind; // project|client|percent_admin|note|daily_task|monthly_target

  /// Tugas harian yang punya target per hari (mode terukur) atau tidak
  /// (mode checklist). Hanya bermakna untuk kind `daily_task`.
  bool get hasDailyTarget => dailyTarget != null && dailyTarget! > 0;
  final double? dailyTarget;

  /// Perusahaan / entitas pemilik indikator (null = umum).
  final String? entityId;
  final String? entityName;

  /// Template KPI asal indikator (null = dibuat manual).
  final String? templateId;
  final String createdBy;
  final DateTime createdAt;
  final List<KpiEntry> entries;
}

class KpiMonthData {
  const KpiMonthData({required this.month, required this.assignments});
  final String month;
  final List<KpiAssignment> assignments;
}

/// Rekap KPI satu karyawan (untuk halaman rekap management & laporan).
class KpiEmployeeOverview {
  const KpiEmployeeOverview({
    required this.username,
    required this.fullName,
    required this.division,
    required this.divisionLabel,
    required this.position,
    required this.assignments,
  });
  final String username;
  final String fullName;
  final String division;
  final String divisionLabel;
  final String position;
  final List<KpiAssignment> assignments;
}

/// Satu indikator di dalam template KPI.
class KpiTemplateItem {
  const KpiTemplateItem({
    required this.id,
    required this.title,
    required this.kind,
    this.dailyTarget,
    this.entityId,
    this.entityName,
  });
  final String id;
  final String title;
  final String kind;
  final double? dailyTarget;

  /// Perusahaan pemilik item; null = umum (semua perusahaan).
  final String? entityId;
  final String? entityName;

  bool get isGeneral => entityId == null || entityId!.isEmpty;
}

/// Draft indikator saat membuat/mengubah template.
class KpiTemplateItemDraft {
  const KpiTemplateItemDraft({
    required this.title,
    required this.kind,
    this.dailyTarget,
    this.entityId,
  });
  final String title;
  final String kind;
  final double? dailyTarget;
  final String? entityId;
}

/// Item template yang berlaku untuk perusahaan terpilih.
/// Item umum (tanpa perusahaan) selalu ikut; [selectedEntityIds] kosong berarti
/// hanya item umum yang berlaku.
List<KpiTemplateItem> filterTemplateItemsByEntity(
  KpiTemplate template,
  Set<String> selectedEntityIds,
) {
  return [
    for (final it in template.items)
      if (it.isGeneral || selectedEntityIds.contains(it.entityId)) it,
  ];
}

/// Template KPI per divisi (mis. KPI Business Development).
class KpiTemplate {
  const KpiTemplate({
    required this.id,
    required this.division,
    required this.divisionLabel,
    required this.name,
    required this.active,
    required this.appliedCount,
    required this.items,
  });
  final String id;
  final String division;
  final String divisionLabel;
  final String name;
  final bool active;

  /// Jumlah indikator karyawan yang berasal dari template ini.
  final int appliedCount;
  final List<KpiTemplateItem> items;
}

/// Hari libur nasional (master data KPI) — tidak dihitung "terlewat".
class KpiHoliday {
  const KpiHoliday({required this.date, required this.name});
  final DateTime date;
  final String name;
}

/// Perusahaan/entitas pemilik indikator KPI (master data KPI).
class KpiCompany {
  const KpiCompany({
    required this.id,
    required this.name,
    required this.active,
  });
  final String id;
  final String name;
  final bool active;
}

/// Ringkasan kepatuhan isi KPI harian per karyawan (untuk admin).
class KpiDailyComplianceItem {
  const KpiDailyComplianceItem({
    required this.username,
    required this.fullName,
    required this.total,
    required this.filled,
  });
  final String username;
  final String fullName;
  final int total;
  final int filled;
  bool get isComplete => total > 0 && filled >= total;
}

class KpiDailyCompliance {
  const KpiDailyCompliance({required this.date, required this.items});
  final String date;
  final List<KpiDailyComplianceItem> items;
}

abstract class KpiRepository {
  Future<KpiMonthData> fetchMine(AuthUser user, {required String month});
  Future<KpiMonthData> fetchForUser(AuthUser actor, {required String username, required String month});

  /// Rekap semua karyawan aktif untuk satu bulan (management: Super Admin,
  /// BOD, Manager).
  Future<List<KpiEmployeeOverview>> fetchOverview(
    AuthUser actor, {
    required String month,
  });
  Future<KpiAssignment> createAssignment({
    required AuthUser actor,
    required String username,
    required String title,
    required String kind,
    double? dailyTarget,
    String? entityId,
  });
  Future<KpiAssignment> updateAssignment({
    required AuthUser actor,
    required String id,
    required String title,
    double? dailyTarget,
    String? entityId,
  });
  Future<void> deleteAssignment({required AuthUser actor, required String id});
  Future<List<KpiTemplate>> fetchTemplates(AuthUser actor);
  Future<KpiTemplate> saveTemplate({
    required AuthUser actor,
    String? id,
    required String division,
    required String name,
    required bool active,
    required List<KpiTemplateItemDraft> items,
  });
  Future<void> deleteTemplate({required AuthUser actor, required String id});
  Future<({int applied, int skipped})> applyTemplate({
    required AuthUser actor,
    required String id,
    List<String> usernames = const [],
    List<String> entityIds = const [],
  });
  Future<int> unapplyTemplate({required AuthUser actor, required String id});
  Future<List<KpiCompany>> fetchCompanies(AuthUser user);
  Future<KpiCompany> createCompany({required AuthUser actor, required String name});
  Future<KpiCompany> updateCompany({required AuthUser actor, required String id, required String name, required bool active});
  Future<void> deleteCompany({required AuthUser actor, required String id});
  Future<List<KpiHoliday>> fetchHolidays(AuthUser user, {int? year});
  Future<KpiHoliday> addHoliday({required AuthUser actor, required DateTime date, required String name});
  Future<void> deleteHoliday({required AuthUser actor, required DateTime date});
  Future<KpiDailyCompliance> fetchDailyStatus(AuthUser actor, {required String date});
  Future<KpiEntry> addEntry({
    required AuthUser actor,
    required String assignmentId,
    required String month,
    String projectName = '',
    int amount = 0,
    String clientName = '',
    String note = '',
    double? percentValue,
    String? entryDate,
    double? targetValue,
    double? actualValue,
    bool isDone = false,
    bool isTargetSet = false,
  });
  Future<void> deleteEntry({required AuthUser actor, required String id});

  /// Simpan daftar "Aktivitas Lainnya" (indikator note) untuk satu tanggal.
  /// Mengganti seluruh daftar aktivitas tanggal itu.
  Future<void> saveDailyNotes({
    required AuthUser actor,
    required String assignmentId,
    required DateTime date,
    required List<String> items,
  });
}

class ApiKpiRepository implements KpiRepository {
  ApiKpiRepository({http.Client? client, required String baseUrl, required SessionStorage sessionStorage})
      : _client = client ?? http.Client(),
        _base = baseUrl.replaceAll(RegExp(r'/$'), ''),
        _sessions = sessionStorage;
  final http.Client _client;
  final String _base;
  final SessionStorage _sessions;

  Future<Map<String, String>> _h() async {
    final t = await _sessions.readToken();
    if (t == null || t.isEmpty) throw const AuthException('Sesi berakhir. Silakan masuk kembali.');
    return {'content-type': 'application/json', 'authorization': 'Bearer $t'};
  }

  Never _throw(String body, int status) {
    String msg = 'Terjadi kesalahan. Coba lagi.';
    try { final m = jsonDecode(body); if (m is Map && m['error'] != null) msg = m['error'].toString(); if (m is Map && m['message'] != null) msg = m['message'].toString(); } catch (_) {}
    throw Exception(msg);
  }

  KpiEntry _entry(Map<String, dynamic> m) => KpiEntry(
        id: (m['id'] ?? '').toString(),
        assignmentId: (m['assignmentId'] ?? '').toString(),
        periodMonth: (m['periodMonth'] ?? '').toString(),
        projectName: (m['projectName'] ?? '').toString(),
        amount: (m['amount'] as num?)?.toInt() ?? 0,
        clientName: (m['clientName'] ?? '').toString(),
        note: (m['note'] ?? '').toString(),
        percentValue: (m['percentValue'] as num?)?.toDouble(),
        entryDate: m['entryDate'] == null ? null : DateTime.tryParse(m['entryDate'].toString()),
        targetValue: (m['targetValue'] as num?)?.toDouble(),
        actualValue: (m['actualValue'] as num?)?.toDouble(),
        isDone: m['isDone'] == true,
        createdBy: (m['createdBy'] ?? '').toString(),
        createdAt: apiDateTime(m['createdAt']),
      );

  KpiAssignment _assignment(Map<String, dynamic> m) => KpiAssignment(
        id: (m['id'] ?? '').toString(),
        username: (m['username'] ?? '').toString(),
        fullName: (m['fullName'] ?? '').toString(),
        title: (m['title'] ?? '').toString(),
        kind: (m['kind'] ?? '').toString(),
        dailyTarget: (m['dailyTarget'] as num?)?.toDouble(),
        entityId: m['entityId']?.toString(),
        entityName: m['entityName']?.toString(),
        templateId: m['templateId']?.toString(),
        createdBy: (m['createdBy'] ?? '').toString(),
        createdAt: apiDateTime(m['createdAt']),
        entries: [for (final e in (m['entries'] as List? ?? [])) _entry(Map<String, dynamic>.from(e as Map))],
      );

  KpiMonthData _monthData(String body) {
    final m = jsonDecode(body) as Map<String, dynamic>;
    return KpiMonthData(
      month: (m['month'] ?? '').toString(),
      assignments: [for (final e in (m['assignments'] as List? ?? [])) _assignment(Map<String, dynamic>.from(e as Map))],
    );
  }

  @override
  Future<KpiMonthData> fetchMine(AuthUser user, {required String month}) async {
    final res = await _client.get(Uri.parse('$_base/kpi/mine?month=$month'), headers: await _h());
    if (res.statusCode != 200) _throw(res.body, res.statusCode);
    return _monthData(res.body);
  }

  @override
  Future<KpiMonthData> fetchForUser(AuthUser actor, {required String username, required String month}) async {
    final res = await _client.get(Uri.parse('$_base/kpi?username=${Uri.encodeQueryComponent(username)}&month=$month'), headers: await _h());
    if (res.statusCode != 200) _throw(res.body, res.statusCode);
    return _monthData(res.body);
  }

  @override
  Future<List<KpiEmployeeOverview>> fetchOverview(AuthUser actor, {required String month}) async {
    final res = await _client.get(Uri.parse('$_base/kpi/overview?month=$month'), headers: await _h());
    if (res.statusCode != 200) _throw(res.body, res.statusCode);
    final m = jsonDecode(res.body) as Map<String, dynamic>;
    return [
      for (final e in (m['employees'] as List? ?? []))
        () {
          final x = Map<String, dynamic>.from(e as Map);
          return KpiEmployeeOverview(
            username: (x['username'] ?? '').toString(),
            fullName: (x['fullName'] ?? '').toString(),
            division: (x['division'] ?? '').toString(),
            divisionLabel: (x['divisionLabel'] ?? x['division'] ?? '').toString(),
            position: (x['position'] ?? '').toString(),
            assignments: [
              for (final a in (x['assignments'] as List? ?? []))
                _assignment(Map<String, dynamic>.from(a as Map)),
            ],
          );
        }(),
    ];
  }

  @override
  Future<KpiAssignment> createAssignment({required AuthUser actor, required String username, required String title, required String kind, double? dailyTarget, String? entityId}) async {
    final res = await _client.post(Uri.parse('$_base/kpi/assignments'), headers: await _h(), body: jsonEncode({'username': username, 'title': title, 'kind': kind, 'dailyTarget': dailyTarget, 'entityId': entityId}));
    if (res.statusCode != 200) _throw(res.body, res.statusCode);
    return _assignment(jsonDecode(res.body) as Map<String, dynamic>);
  }

  @override
  Future<KpiAssignment> updateAssignment({required AuthUser actor, required String id, required String title, double? dailyTarget, String? entityId}) async {
    final res = await _client.put(Uri.parse('$_base/kpi/assignments/$id'), headers: await _h(), body: jsonEncode({'title': title, 'dailyTarget': dailyTarget, 'entityId': entityId}));
    if (res.statusCode != 200) _throw(res.body, res.statusCode);
    return _assignment(jsonDecode(res.body) as Map<String, dynamic>);
  }

  @override
  Future<void> deleteAssignment({required AuthUser actor, required String id}) async {
    final res = await _client.delete(Uri.parse('$_base/kpi/assignments/$id'), headers: await _h());
    if (res.statusCode != 200) _throw(res.body, res.statusCode);
  }

  KpiTemplate _template(Map<String, dynamic> m) => KpiTemplate(
        id: (m['id'] ?? '').toString(),
        division: (m['division'] ?? '').toString(),
        divisionLabel: (m['divisionLabel'] ?? m['division'] ?? '').toString(),
        name: (m['name'] ?? '').toString(),
        active: m['active'] == true,
        appliedCount: (m['appliedCount'] as num?)?.toInt() ?? 0,
        items: [
          for (final e in (m['items'] as List? ?? []))
            () {
              final x = Map<String, dynamic>.from(e as Map);
              return KpiTemplateItem(
                id: (x['id'] ?? '').toString(),
                title: (x['title'] ?? '').toString(),
                kind: (x['kind'] ?? '').toString(),
                dailyTarget: (x['dailyTarget'] as num?)?.toDouble(),
                entityId: x['entityId']?.toString(),
                entityName: x['entityName']?.toString(),
              );
            }(),
        ],
      );

  @override
  Future<List<KpiTemplate>> fetchTemplates(AuthUser actor) async {
    final res = await _client.get(Uri.parse('$_base/kpi/templates'), headers: await _h());
    if (res.statusCode != 200) _throw(res.body, res.statusCode);
    final m = jsonDecode(res.body) as Map<String, dynamic>;
    return [
      for (final e in (m['templates'] as List? ?? []))
        _template(Map<String, dynamic>.from(e as Map)),
    ];
  }

  @override
  Future<KpiTemplate> saveTemplate({
    required AuthUser actor,
    String? id,
    required String division,
    required String name,
    required bool active,
    required List<KpiTemplateItemDraft> items,
  }) async {
    final payload = jsonEncode({
      'division': division,
      'name': name,
      'active': active,
      'items': [
        for (final it in items)
          {
            'title': it.title,
            'kind': it.kind,
            'dailyTarget': it.dailyTarget,
            'entityId': it.entityId,
          },
      ],
    });
    final res = id == null
        ? await _client.post(Uri.parse('$_base/kpi/templates'), headers: await _h(), body: payload)
        : await _client.put(Uri.parse('$_base/kpi/templates/$id'), headers: await _h(), body: payload);
    if (res.statusCode != 200) _throw(res.body, res.statusCode);
    return _template(jsonDecode(res.body) as Map<String, dynamic>);
  }

  @override
  Future<void> deleteTemplate({required AuthUser actor, required String id}) async {
    final res = await _client.delete(Uri.parse('$_base/kpi/templates/$id'), headers: await _h());
    if (res.statusCode != 200) _throw(res.body, res.statusCode);
  }

  @override
  Future<({int applied, int skipped})> applyTemplate({
    required AuthUser actor,
    required String id,
    List<String> usernames = const [],
    List<String> entityIds = const [],
  }) async {
    final res = await _client.post(
      Uri.parse('$_base/kpi/templates/$id/apply'),
      headers: await _h(),
      body: jsonEncode({
        'usernames': usernames,
        if (entityIds.isNotEmpty) 'entityIds': entityIds,
      }),
    );
    if (res.statusCode != 200) _throw(res.body, res.statusCode);
    final m = jsonDecode(res.body) as Map<String, dynamic>;
    return (
      applied: (m['applied'] as num?)?.toInt() ?? 0,
      skipped: (m['skipped'] as num?)?.toInt() ?? 0,
    );
  }

  @override
  Future<int> unapplyTemplate({required AuthUser actor, required String id}) async {
    final res = await _client.post(Uri.parse('$_base/kpi/templates/$id/unapply'), headers: await _h());
    if (res.statusCode != 200) _throw(res.body, res.statusCode);
    final m = jsonDecode(res.body) as Map<String, dynamic>;
    return (m['removed'] as num?)?.toInt() ?? 0;
  }

  KpiHoliday _holiday(Map<String, dynamic> m) => KpiHoliday(
        date: DateTime.tryParse((m['date'] ?? '').toString()) ?? DateTime.now(),
        name: (m['name'] ?? '').toString(),
      );

  @override
  Future<List<KpiHoliday>> fetchHolidays(AuthUser user, {int? year}) async {
    final q = year == null ? '' : '?year=$year';
    final res = await _client.get(Uri.parse('$_base/kpi/holidays$q'), headers: await _h());
    if (res.statusCode != 200) _throw(res.body, res.statusCode);
    final m = jsonDecode(res.body) as Map<String, dynamic>;
    return [
      for (final e in (m['holidays'] as List? ?? []))
        _holiday(Map<String, dynamic>.from(e as Map)),
    ];
  }

  @override
  Future<KpiHoliday> addHoliday({required AuthUser actor, required DateTime date, required String name}) async {
    final res = await _client.post(
      Uri.parse('$_base/kpi/holidays'),
      headers: await _h(),
      body: jsonEncode({'date': '${date.year.toString().padLeft(4, '0')}-${date.month.toString().padLeft(2, '0')}-${date.day.toString().padLeft(2, '0')}', 'name': name}),
    );
    if (res.statusCode != 200) _throw(res.body, res.statusCode);
    return _holiday(jsonDecode(res.body) as Map<String, dynamic>);
  }

  @override
  Future<void> deleteHoliday({required AuthUser actor, required DateTime date}) async {
    final iso = '${date.year.toString().padLeft(4, '0')}-${date.month.toString().padLeft(2, '0')}-${date.day.toString().padLeft(2, '0')}';
    final res = await _client.delete(Uri.parse('$_base/kpi/holidays/$iso'), headers: await _h());
    if (res.statusCode != 200) _throw(res.body, res.statusCode);
  }

  KpiCompany _company(Map<String, dynamic> m) => KpiCompany(
        id: (m['id'] ?? '').toString(),
        name: (m['name'] ?? '').toString(),
        active: m['active'] == true,
      );

  @override
  Future<List<KpiCompany>> fetchCompanies(AuthUser user) async {
    final res = await _client.get(Uri.parse('$_base/kpi/companies'), headers: await _h());
    if (res.statusCode != 200) _throw(res.body, res.statusCode);
    final m = jsonDecode(res.body) as Map<String, dynamic>;
    return [for (final e in (m['companies'] as List? ?? [])) _company(Map<String, dynamic>.from(e as Map))];
  }

  @override
  Future<KpiCompany> createCompany({required AuthUser actor, required String name}) async {
    final res = await _client.post(Uri.parse('$_base/kpi/companies'), headers: await _h(), body: jsonEncode({'name': name}));
    if (res.statusCode != 200) _throw(res.body, res.statusCode);
    return _company(jsonDecode(res.body) as Map<String, dynamic>);
  }

  @override
  Future<KpiCompany> updateCompany({required AuthUser actor, required String id, required String name, required bool active}) async {
    final res = await _client.put(Uri.parse('$_base/kpi/companies/$id'), headers: await _h(), body: jsonEncode({'name': name, 'active': active}));
    if (res.statusCode != 200) _throw(res.body, res.statusCode);
    return _company(jsonDecode(res.body) as Map<String, dynamic>);
  }

  @override
  Future<void> deleteCompany({required AuthUser actor, required String id}) async {
    final res = await _client.delete(Uri.parse('$_base/kpi/companies/$id'), headers: await _h());
    if (res.statusCode != 200) _throw(res.body, res.statusCode);
  }

  @override
  Future<KpiDailyCompliance> fetchDailyStatus(AuthUser actor, {required String date}) async {
    final res = await _client.get(Uri.parse('$_base/kpi/daily-status?date=$date'), headers: await _h());
    if (res.statusCode != 200) _throw(res.body, res.statusCode);
    final m = jsonDecode(res.body) as Map<String, dynamic>;
    return KpiDailyCompliance(
      date: (m['date'] ?? date).toString(),
      items: [
        for (final e in (m['items'] as List? ?? []))
          () {
            final x = Map<String, dynamic>.from(e as Map);
            return KpiDailyComplianceItem(
              username: (x['username'] ?? '').toString(),
              fullName: (x['fullName'] ?? '').toString(),
              total: (x['total'] as num?)?.toInt() ?? 0,
              filled: (x['filled'] as num?)?.toInt() ?? 0,
            );
          }(),
      ],
    );
  }

  @override
  Future<KpiEntry> addEntry({required AuthUser actor, required String assignmentId, required String month, String projectName = '', int amount = 0, String clientName = '', String note = '', double? percentValue, String? entryDate, double? targetValue, double? actualValue, bool isDone = false, bool isTargetSet = false}) async {
    final res = await _client.post(Uri.parse('$_base/kpi/entries'), headers: await _h(), body: jsonEncode({
      'assignmentId': assignmentId,
      'month': month,
      'projectName': projectName,
      'amount': amount,
      'clientName': clientName,
      'note': note,
      'percentValue': percentValue,
      'entryDate': entryDate,
      'targetValue': targetValue,
      'actualValue': actualValue,
      'isDone': isDone,
      'isTargetSet': isTargetSet,
    }));
    if (res.statusCode != 200) _throw(res.body, res.statusCode);
    return _entry(jsonDecode(res.body) as Map<String, dynamic>);
  }

  @override
  Future<void> deleteEntry({required AuthUser actor, required String id}) async {
    final res = await _client.delete(Uri.parse('$_base/kpi/entries/$id'), headers: await _h());
    if (res.statusCode != 200) _throw(res.body, res.statusCode);
  }

  @override
  Future<void> saveDailyNotes({
    required AuthUser actor,
    required String assignmentId,
    required DateTime date,
    required List<String> items,
  }) async {
    final dateIso =
        '${date.year.toString().padLeft(4, '0')}-${date.month.toString().padLeft(2, '0')}-${date.day.toString().padLeft(2, '0')}';
    final res = await _client.put(
      Uri.parse('$_base/kpi/assignments/$assignmentId/daily-notes'),
      headers: await _h(),
      body: jsonEncode({'date': dateIso, 'items': items}),
    );
    if (res.statusCode != 200) _throw(res.body, res.statusCode);
  }
}
