import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:http/http.dart' as http;

import '../../core/session_storage.dart';
import 'api_time.dart';
import '../auth_repository.dart';
import '../leave_repository.dart';
import '../notification_repository.dart' show approvalBadgeNotifier;

/// [LeaveRepository] via REST.
class ApiLeaveRepository implements LeaveRepository {
  ApiLeaveRepository({
    http.Client? client,
    required String baseUrl,
    required SessionStorage sessionStorage,
  })  : _client = client ?? http.Client(),
        _base = baseUrl.replaceAll(RegExp(r'/$'), ''),
        _sessions = sessionStorage;

  final http.Client _client;
  final String _base;
  final SessionStorage _sessions;
  final _notifier = ValueNotifier<int>(0);

  @override
  Listenable get changes => _notifier;
  void _ping() => _notifier.value++;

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
      if (m is Map && m['message'] != null) msg = m['message'].toString();
    } catch (_) {}
    if (status == 401 || status == 403) throw PermissionDeniedException(msg);
    throw AppException(msg);
  }

  Map<String, dynamic> _map(Object? e) => Map<String, dynamic>.from(e as Map);

  LeaveType _type(Object? v) {
    for (final t in LeaveType.values) {
      if (t.name == v) return t;
    }
    return LeaveType.annual;
  }

  RequestStatus _status(Object? v) {
    for (final s in RequestStatus.values) {
      if (s.name == v) return s;
    }
    return RequestStatus.pending;
  }

  DateTime _dt(Object? v, [DateTime? fallback]) =>
      apiDateTime(v, fallback);

  LeaveRequest _req(Map<String, dynamic> m) {
    LeaveAttachment? att;
    if (m['attachment'] is Map) {
      final a = _map(m['attachment']);
      att = LeaveAttachment(
        name: (a['name'] ?? '').toString(),
        sizeBytes: (a['sizeBytes'] as num?)?.toInt() ?? 0,
        key: a['key'] as String?,
      );
    }
    return LeaveRequest(
      id: (m['id'] ?? '').toString(),
      type: _type(m['type']),
      start: _dt(m['start']),
      end: _dt(m['end']),
      workingDays: (m['workingDays'] as num?)?.toInt() ?? 0,
      reason: (m['reason'] ?? '').toString(),
      status: _status(m['status']),
      submittedAt: _dt(m['submittedAt']),
      attachment: att,
      reviewedBy: m['reviewedBy'] as String?,
      reviewedAt: apiDateTimeOpt(m['reviewedAt']),
      reviewerNote: m['reviewerNote'] as String?,
    );
  }

  LeaveBalance _balance(Map<String, dynamic> m) => LeaveBalance(
        year: (m['year'] as num?)?.toInt() ?? DateTime.now().year,
        quota: (m['quota'] as num?)?.toInt() ?? 12,
        used: (m['used'] as num?)?.toInt() ?? 0,
        pending: (m['pending'] as num?)?.toInt() ?? 0,
        baseQuota: (m['baseQuota'] as num?)?.toInt(),
        adjustments: [
          for (final e in (m['adjustments'] as List? ?? []))
            LeaveQuotaAdjustment(
              id: (_map(e)['id'] ?? '').toString(),
              days: (_map(e)['days'] as num?)?.toInt() ?? 0,
              note: (_map(e)['note'] ?? '').toString(),
              createdBy: (_map(e)['createdBy'] ?? '').toString(),
              createdAt: _dt(_map(e)['createdAt']),
            ),
        ],
      );

  LeaveQuota _quota(Map<String, dynamic> m) {
    final emp = _map(m['employee']);
    return LeaveQuota(
      username: (emp['username'] ?? '').toString(),
      fullName: (emp['fullName'] ?? '').toString(),
      year: (m['year'] as num?)?.toInt() ?? DateTime.now().year,
      baseQuota: (m['baseQuota'] as num?)?.toInt() ?? 12,
      adjustment: (m['adjustment'] as num?)?.toInt() ?? 0,
      quota: (m['quota'] as num?)?.toInt() ?? 12,
      used: (m['used'] as num?)?.toInt() ?? 0,
      pending: (m['pending'] as num?)?.toInt() ?? 0,
      adjustments: [
        for (final e in (m['adjustments'] as List? ?? []))
          LeaveQuotaAdjustment(
            id: (_map(e)['id'] ?? '').toString(),
            days: (_map(e)['days'] as num?)?.toInt() ?? 0,
            note: (_map(e)['note'] ?? '').toString(),
            createdBy: (_map(e)['createdBy'] ?? '').toString(),
            createdAt: _dt(_map(e)['createdAt']),
          ),
      ],
    );
  }

  LeaveReviewItem _item(Map<String, dynamic> m) => LeaveReviewItem(
        employee: EmployeeRef(
          username: ((_map(m['employee']))['username'] ?? '').toString(),
          fullName: ((_map(m['employee']))['fullName'] ?? '').toString(),
        ),
        request: _req(_map(m['request'])),
        balance: _balance(_map(m['balance'])),
      );

  @override
  Future<LeaveBalance> fetchBalance(AuthUser user) async {
    final res = await _client.get(
      Uri.parse('$_base/leave/balance'),
      headers: await _h(),
    );
    if (res.statusCode != 200) _throw(res.body, res.statusCode);
    return _balance(jsonDecode(res.body) as Map<String, dynamic>);
  }

  @override
  Future<List<LeaveRequest>> fetchRequests(AuthUser user,
      {String? username}) async {
    final target = username == null || username.isEmpty
        ? ''
        : '?username=${Uri.encodeComponent(username)}';
    final res = await _client.get(
      Uri.parse('$_base/leave/requests$target'),
      headers: await _h(),
    );
    if (res.statusCode != 200) _throw(res.body, res.statusCode);
    final m = jsonDecode(res.body) as Map<String, dynamic>;
    return List<LeaveRequest>.unmodifiable(
      [for (final e in (m['requests'] as List? ?? [])) _req(_map(e))],
    );
  }

  @override
  Future<LeaveRequest> submit(
    AuthUser user, {
    required LeaveType type,
    required DateTime start,
    required DateTime end,
    required String reason,
    LeaveAttachment? attachment,
  }) async {
    final res = await _client.post(
      Uri.parse('$_base/leave/requests'),
      headers: await _h(),
      body: jsonEncode({
        'type': type.name,
        'start': start.toIso8601String().substring(0, 10),
        'end': end.toIso8601String().substring(0, 10),
        'reason': reason,
        'attachmentName': attachment?.name,
        'attachmentSize': attachment?.sizeBytes,
        'attachmentKey': attachment?.key,
      }),
    );
    if (res.statusCode != 200 && res.statusCode != 201) {
      _throw(res.body, res.statusCode);
    }
    _ping();
    return _req(jsonDecode(res.body) as Map<String, dynamic>);
  }

  @override
  Future<LeaveRequest> cancel(AuthUser user, {required String id}) async {
    final res = await _client.post(
      Uri.parse('$_base/leave/requests/$id/cancel'),
      headers: await _h(),
    );
    if (res.statusCode != 200) _throw(res.body, res.statusCode);
    _ping();
    return _req(jsonDecode(res.body) as Map<String, dynamic>);
  }

  @override
  Future<List<LeaveReviewItem>> fetchReviewQueue(AuthUser actor) async {
    final res = await _client.get(
      Uri.parse('$_base/leave/queue'),
      headers: await _h(),
    );
    if (res.statusCode != 200) _throw(res.body, res.statusCode);
    final m = jsonDecode(res.body) as Map<String, dynamic>;
    return List<LeaveReviewItem>.unmodifiable(
      [for (final e in (m['queue'] as List? ?? [])) _item(_map(e))],
    );
  }

  @override
  Future<LeaveReviewItem> review(
    AuthUser actor, {
    required String id,
    required bool approve,
    String? note,
  }) async {
    final res = await _client.post(
      Uri.parse('$_base/leave/requests/$id/review'),
      headers: await _h(),
      body: jsonEncode({'approve': approve, 'note': note}),
    );
    if (res.statusCode != 200) _throw(res.body, res.statusCode);
    _ping();
    approvalBadgeNotifier.value++;
    return _item(jsonDecode(res.body) as Map<String, dynamic>);
  }
  @override
  Future<void> delete(AuthUser actor, {required String id}) async {
    final res = await _client.delete(
    Uri.parse('$_base/leave/requests/$id'),
      headers: await _h(),
    );
    if (res.statusCode != 200 && res.statusCode != 204) {
      _throw(res.body, res.statusCode);
    }
    _ping();
  }


  @override
  Future<List<CollectiveLeaveResult>> applyCollectiveLeave(
    AuthUser actor, {
    required List<String> usernames,
    required DateTime start,
    required DateTime end,
    required String reason,
  }) async {
    final res = await _client.post(
      Uri.parse('$_base/leave/collective'),
      headers: await _h(),
      body: jsonEncode({
        'usernames': usernames,
        'start': start.toIso8601String().substring(0, 10),
        'end': end.toIso8601String().substring(0, 10),
        'reason': reason,
      }),
    );
    if (res.statusCode != 200) _throw(res.body, res.statusCode);
    _ping();
    final m = jsonDecode(res.body) as Map<String, dynamic>;
    return List<CollectiveLeaveResult>.unmodifiable(
      [
        for (final e in (m['results'] as List? ?? []))
          CollectiveLeaveResult(
            employee: EmployeeRef(
              username: ((_map(e))['employee'] as Map? ?? {})['username']?.toString() ?? '',
              fullName: ((_map(e))['employee'] as Map? ?? {})['fullName']?.toString() ?? '',
            ),
            days: ((_map(e))['days'] as num?)?.toInt() ?? 0,
            skipped: (_map(e))['skipped'] as String?,
          ),
      ],
    );
  }

  @override
  Future<List<LeaveQuotaSummary>> fetchQuotas(
    AuthUser actor, {
    int? year,
  }) async {
    final uri = Uri.parse('$_base/leave/quotas').replace(
      queryParameters: year == null ? null : {'year': '$year'},
    );
    final res = await _client.get(uri, headers: await _h());
    if (res.statusCode != 200) _throw(res.body, res.statusCode);
    final m = jsonDecode(res.body) as Map<String, dynamic>;
    return List<LeaveQuotaSummary>.unmodifiable(
      [
        for (final e in (m['employees'] as List? ?? []))
          LeaveQuotaSummary(
            username: (_map(e)['username'] ?? '').toString(),
            fullName: (_map(e)['fullName'] ?? '').toString(),
            division: (_map(e)['division'] ?? '').toString(),
            divisionLabel: (_map(e)['divisionLabel'] ?? '').toString(),
            baseQuota: (_map(e)['baseQuota'] as num?)?.toInt() ?? 12,
            adjustment: (_map(e)['adjustment'] as num?)?.toInt() ?? 0,
            quota: (_map(e)['quota'] as num?)?.toInt() ?? 12,
            used: (_map(e)['used'] as num?)?.toInt() ?? 0,
            pending: (_map(e)['pending'] as num?)?.toInt() ?? 0,
            remaining: (_map(e)['remaining'] as num?)?.toInt() ?? 0,
            available: (_map(e)['available'] as num?)?.toInt() ?? 0,
          ),
      ],
    );
  }

  @override
  Future<LeaveQuota> fetchQuota(
    AuthUser actor, {
    required String username,
    int? year,
  }) async {
    final uri = Uri.parse(
      '$_base/leave/quota/${Uri.encodeComponent(username)}',
    ).replace(queryParameters: year == null ? null : {'year': '$year'});
    final res = await _client.get(uri, headers: await _h());
    if (res.statusCode != 200) _throw(res.body, res.statusCode);
    return _quota(jsonDecode(res.body) as Map<String, dynamic>);
  }

  @override
  Future<LeaveQuota> adjustQuota(
    AuthUser actor, {
    required String username,
    required int days,
    required String note,
    int? year,
  }) async {
    final res = await _client.post(
      Uri.parse('$_base/leave/quota/${Uri.encodeComponent(username)}'),
      headers: await _h(),
      body: jsonEncode({
        'days': days,
        'note': note,
        'year': ?year,
      }),
    );
    if (res.statusCode != 200 && res.statusCode != 201) {
      _throw(res.body, res.statusCode);
    }
    _ping();
    return _quota(jsonDecode(res.body) as Map<String, dynamic>);
  }

  @override
  Future<({List<CollectiveLeaveResult> results, String? batchId})>
      applyQuotaBulk(
    AuthUser actor, {
    required List<String> usernames,
    required int days,
    required String note,
    int? year,
  }) async {
    final res = await _client.post(
      Uri.parse('$_base/leave/quota/bulk'),
      headers: await _h(),
      body: jsonEncode({
        'usernames': usernames,
        'days': days,
        'note': note,
        'year': ?year,
      }),
    );
    if (res.statusCode != 200 && res.statusCode != 201) {
      _throw(res.body, res.statusCode);
    }
    _ping();
    final m = jsonDecode(res.body) as Map<String, dynamic>;
    return (
      results: List<CollectiveLeaveResult>.unmodifiable(
        [
          for (final e in (m['results'] as List? ?? []))
            CollectiveLeaveResult(
              employee: EmployeeRef(
                username: ((_map(e)['employee'] as Map? ?? {})['username']?.toString() ?? ''),
                fullName: ((_map(e)['employee'] as Map? ?? {})['fullName']?.toString() ?? ''),
              ),
              days: ((_map(e)['days'] as num?)?.toInt() ?? 0),
              skipped: (_map(e)['skipped'] as String?),
            ),
        ],
      ),
      batchId: m['batchId']?.toString(),
    );
  }

  @override
  Future<List<LeaveQuotaBatch>> fetchQuotaBatches(AuthUser actor) async {
    final res = await _client.get(
      Uri.parse('$_base/leave/quota/batches'),
      headers: await _h(),
    );
    if (res.statusCode != 200) _throw(res.body, res.statusCode);
    final m = jsonDecode(res.body) as Map<String, dynamic>;
    return List<LeaveQuotaBatch>.unmodifiable(
      [
        for (final e in (m['batches'] as List? ?? []))
          LeaveQuotaBatch(
            batchId: (_map(e)['batchId'] ?? '').toString(),
            year: (_map(e)['year'] as num?)?.toInt() ?? DateTime.now().year,
            days: (_map(e)['days'] as num?)?.toInt() ?? 0,
            note: (_map(e)['note'] ?? '').toString(),
            createdBy: (_map(e)['createdBy'] ?? '').toString(),
            createdAt: _dt(_map(e)['createdAt']),
            count: (_map(e)['count'] as num?)?.toInt() ?? 0,
            names: (_map(e)['names'] ?? '').toString(),
          ),
      ],
    );
  }

  @override
  Future<int> cancelQuotaBatch(
    AuthUser actor, {
    required String batchId,
  }) async {
    final res = await _client.post(
      Uri.parse(
        '$_base/leave/quota/batches/${Uri.encodeComponent(batchId)}/cancel',
      ),
      headers: await _h(),
    );
    if (res.statusCode != 200) _throw(res.body, res.statusCode);
    _ping();
    final m = jsonDecode(res.body) as Map<String, dynamic>;
    return (m['removed'] as num?)?.toInt() ?? 0;
  }

  @override
  Future<void> deleteQuotaAdjustment(
    AuthUser actor, {
    required String id,
  }) async {
    final res = await _client.delete(
      Uri.parse('$_base/leave/quota/adjustments/${Uri.encodeComponent(id)}'),
      headers: await _h(),
    );
    if (res.statusCode != 200 && res.statusCode != 204) {
      _throw(res.body, res.statusCode);
    }
    _ping();
  }
}
