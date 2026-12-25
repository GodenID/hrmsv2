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
    required this.createdBy,
    required this.createdAt,
    required this.entries,
  });
  final String id;
  final String username;
  final String fullName;
  final String title;
  final String kind; // project|client|percent_admin|note|daily_task|monthly_target
  final double? dailyTarget;

  /// Perusahaan / entitas pemilik indikator (null = umum).
  final String? entityId;
  final String? entityName;
  final String createdBy;
  final DateTime createdAt;
  final List<KpiEntry> entries;
}

class KpiMonthData {
  const KpiMonthData({required this.month, required this.assignments});
  final String month;
  final List<KpiAssignment> assignments;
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
  Future<List<KpiCompany>> fetchCompanies(AuthUser user);
  Future<KpiCompany> createCompany({required AuthUser actor, required String name});
  Future<KpiCompany> updateCompany({required AuthUser actor, required String id, required String name, required bool active});
  Future<void> deleteCompany({required AuthUser actor, required String id});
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
}
