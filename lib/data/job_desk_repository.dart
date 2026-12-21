import 'dart:convert';

import 'package:http/http.dart' as http;

import '../core/session_storage.dart';
import 'api/api_time.dart';
import 'app_exception.dart';
import 'auth_repository.dart';

class JobDeskItem {
  const JobDeskItem({
    required this.id,
    required this.username,
    required this.fullName,
    required this.title,
    required this.description,
    required this.assignedBy,
    required this.assignedByName,
    required this.report,
    required this.submittedAt,
    required this.createdAt,
    required this.updatedAt,
  });

  final String id;
  final String username;
  final String fullName;
  final String title;
  final String description;
  final String assignedBy;
  final String assignedByName;
  final String report;
  final DateTime? submittedAt;
  final DateTime createdAt;
  final DateTime? updatedAt;

  bool get isSubmitted => submittedAt != null && report.trim().isNotEmpty;
}

abstract class JobDeskRepository {
  Future<List<JobDeskItem>> fetchMine(AuthUser user);
  Future<List<JobDeskItem>> fetchAll(AuthUser actor, {String? username});
  Future<JobDeskItem> create({
    required AuthUser actor,
    required String username,
    required String title,
    required String description,
  });
  Future<JobDeskItem> submitReport({
    required AuthUser actor,
    required String id,
    required String report,
  });
  Future<void> delete({required AuthUser actor, required String id});
}

class ApiJobDeskRepository implements JobDeskRepository {
  ApiJobDeskRepository({
    http.Client? client,
    required String baseUrl,
    required SessionStorage sessionStorage,
  })  : _client = client ?? http.Client(),
        _base = baseUrl.replaceAll(RegExp(r'/$'), ''),
        _sessions = sessionStorage;

  final http.Client _client;
  final String _base;
  final SessionStorage _sessions;

  Future<Map<String, String>> _h() async {
    final t = await _sessions.readToken();
    if (t == null || t.isEmpty) {
      throw const AuthException('Sesi berakhir. Silakan masuk kembali.');
    }
    return {
      'content-type': 'application/json',
      'authorization': 'Bearer $t',
    };
  }

  Never _throw(String body, int status) {
    String msg = 'Terjadi kesalahan. Coba lagi.';
    try {
      final m = jsonDecode(body);
      if (m is Map && m['error'] != null) msg = m['error'].toString();
      if (m is Map && m['message'] != null) msg = m['message'].toString();
    } catch (_) {}
    if (status == 401) throw const AuthException('Sesi berakhir. Silakan masuk kembali.');
    if (status == 403) throw const AppException('Akses ditolak.');
    throw AppException(msg);
  }

  JobDeskItem _item(Map<String, dynamic> m) => JobDeskItem(
        id: (m['id'] ?? '').toString(),
        username: (m['username'] ?? '').toString(),
        fullName: (m['fullName'] ?? '').toString(),
        title: (m['title'] ?? '').toString(),
        description: (m['description'] ?? '').toString(),
        assignedBy: (m['assignedBy'] ?? '').toString(),
        assignedByName: (m['assignedByName'] ?? '').toString(),
        report: (m['report'] ?? '').toString(),
        submittedAt: apiDateTimeOpt(m['submittedAt']),
        createdAt: apiDateTime(m['createdAt']),
        updatedAt: apiDateTimeOpt(m['updatedAt']),
      );

  List<JobDeskItem> _list(String body) {
    final data = jsonDecode(body) as List;
    return [for (final e in data) _item(Map<String, dynamic>.from(e as Map))];
  }

  @override
  Future<List<JobDeskItem>> fetchMine(AuthUser user) async {
    final res = await _client.get(
      Uri.parse('$_base/job-desks/mine'),
      headers: await _h(),
    );
    if (res.statusCode != 200) _throw(res.body, res.statusCode);
    return _list(res.body);
  }

  @override
  Future<List<JobDeskItem>> fetchAll(AuthUser actor, {String? username}) async {
    final q = (username != null && username.trim().isNotEmpty)
        ? '?username=${Uri.encodeQueryComponent(username.trim())}'
        : '';
    final res = await _client.get(
      Uri.parse('$_base/job-desks$q'),
      headers: await _h(),
    );
    if (res.statusCode != 200) _throw(res.body, res.statusCode);
    return _list(res.body);
  }

  @override
  Future<JobDeskItem> create({
    required AuthUser actor,
    required String username,
    required String title,
    required String description,
  }) async {
    final res = await _client.post(
      Uri.parse('$_base/job-desks'),
      headers: await _h(),
      body: jsonEncode({
        'username': username,
        'title': title,
        'description': description,
      }),
    );
    if (res.statusCode != 200) _throw(res.body, res.statusCode);
    return _item(jsonDecode(res.body) as Map<String, dynamic>);
  }

  @override
  Future<JobDeskItem> submitReport({
    required AuthUser actor,
    required String id,
    required String report,
  }) async {
    final res = await _client.put(
      Uri.parse('$_base/job-desks/$id/report'),
      headers: await _h(),
      body: jsonEncode({'report': report}),
    );
    if (res.statusCode != 200) _throw(res.body, res.statusCode);
    return _item(jsonDecode(res.body) as Map<String, dynamic>);
  }

  @override
  Future<void> delete({required AuthUser actor, required String id}) async {
    final res = await _client.delete(
      Uri.parse('$_base/job-desks/$id'),
      headers: await _h(),
    );
    if (res.statusCode != 200) _throw(res.body, res.statusCode);
  }
}
