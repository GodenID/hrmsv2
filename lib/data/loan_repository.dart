import 'dart:convert';

import 'package:http/http.dart' as http;

import '../core/session_storage.dart';
import 'api/api_time.dart';
import 'auth_repository.dart';

class LoanSettings {
  const LoanSettings({required this.enabled, required this.maxAmount, required this.deductionDay});
  final bool enabled;
  final int maxAmount;
  final int deductionDay;
}

class LoanInstallment {
  const LoanInstallment({required this.no, required this.dueDate, required this.amount, this.paidAt, this.paidBy});
  final int no;
  final DateTime dueDate;
  final int amount;
  final DateTime? paidAt;
  final String? paidBy;
  bool get isPaid => paidAt != null;
}

class LoanItem {
  const LoanItem({
    required this.id,
    required this.username,
    required this.fullName,
    required this.amount,
    required this.reason,
    required this.installmentCount,
    required this.installmentAmount,
    required this.deductionDay,
    required this.status,
    required this.approvedBy,
    required this.approvedByName,
    required this.approvedAt,
    required this.note,
    required this.createdAt,
    required this.installments,
  });

  final String id;
  final String username;
  final String fullName;
  final int amount;
  final String reason;
  final int installmentCount;
  final int installmentAmount;
  final int deductionDay;
  final String status; // pending|approved|rejected
  final String? approvedBy;
  final String? approvedByName;
  final DateTime? approvedAt;
  final String note;
  final DateTime createdAt;
  final List<LoanInstallment> installments;

  bool get isPending => status == 'pending';
  bool get isApproved => status == 'approved';
  bool get isRejected => status == 'rejected';
  bool get isCancelled => status == 'cancelled';
}

/// Satu potongan cicilan pinjaman pada bulan tertentu.
class LoanDeduction {
  const LoanDeduction({required this.loan, required this.installment});
  final LoanItem loan;
  final LoanInstallment installment;
}

/// Semua cicilan dari pinjaman yang disetujui yang jatuh tempo pada bulan
/// [month] (tahun & bulan sama), diurutkan berdasarkan tanggal.
List<LoanDeduction> loanDeductionsForMonth(
  List<LoanItem> loans,
  DateTime month,
) {
  final out = <LoanDeduction>[];
  for (final loan in loans) {
    if (!loan.isApproved) continue;
    for (final ins in loan.installments) {
      if (ins.dueDate.year == month.year &&
          ins.dueDate.month == month.month) {
        out.add(LoanDeduction(loan: loan, installment: ins));
      }
    }
  }
  out.sort((a, b) => a.installment.dueDate.compareTo(b.installment.dueDate));
  return out;
}

abstract class LoanRepository {
  Future<LoanSettings> fetchSettings(AuthUser user);
  Future<LoanSettings> updateSettings({required AuthUser actor, required bool enabled});
  Future<List<LoanItem>> fetchMine(AuthUser user);
  Future<List<LoanItem>> fetchAll(AuthUser actor);
  Future<LoanItem> create({
    required AuthUser actor,
    required int amount,
    required int installmentCount,
    required String reason,
  });
  Future<LoanItem> decide({
    required AuthUser actor,
    required String id,
    required String status,
    String? note,
  });
  Future<LoanItem> markInstallmentPaid({
    required AuthUser actor,
    required String loanId,
    required int installmentNo,
    required bool paid,
  });
  Future<LoanItem> cancel({required AuthUser actor, required String id});
}

class ApiLoanRepository implements LoanRepository {
  ApiLoanRepository({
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
    if (status == 403) throw AppException(msg == 'Terjadi kesalahan. Coba lagi.' ? 'Akses ditolak.' : msg);
    throw AppException(msg);
  }

  LoanSettings _settings(Map<String, dynamic> m) => LoanSettings(
        enabled: m['enabled'] == true,
        maxAmount: (m['maxAmount'] as num?)?.toInt() ?? 1000000,
        deductionDay: (m['deductionDay'] as num?)?.toInt() ?? 28,
      );

  LoanItem _item(Map<String, dynamic> m) => LoanItem(
        id: (m['id'] ?? '').toString(),
        username: (m['username'] ?? '').toString(),
        fullName: (m['fullName'] ?? '').toString(),
        amount: (m['amount'] as num?)?.toInt() ?? 0,
        reason: (m['reason'] ?? '').toString(),
        installmentCount: (m['installmentCount'] as num?)?.toInt() ?? 0,
        installmentAmount: (m['installmentAmount'] as num?)?.toInt() ?? 0,
        deductionDay: (m['deductionDay'] as num?)?.toInt() ?? 28,
        status: (m['status'] ?? '').toString(),
        approvedBy: m['approvedBy']?.toString(),
        approvedByName: m['approvedByName']?.toString(),
        approvedAt: apiDateTimeOpt(m['approvedAt']),
        note: (m['note'] ?? '').toString(),
        createdAt: apiDateTime(m['createdAt']),
        installments: [
          for (final e in (m['installments'] as List? ?? []))
            () {
              final x = Map<String, dynamic>.from(e as Map);
              return LoanInstallment(
                no: (x['no'] as num?)?.toInt() ?? 0,
                dueDate: DateTime.tryParse((x['dueDate'] ?? '').toString()) ?? DateTime.now(),
                amount: (x['amount'] as num?)?.toInt() ?? 0,
                paidAt: apiDateTimeOpt(x['paidAt']),
                paidBy: x['paidBy']?.toString(),
              );
            }(),
        ],
      );

  List<LoanItem> _list(String body) {
    final data = jsonDecode(body) as List;
    return [for (final e in data) _item(Map<String, dynamic>.from(e as Map))];
  }

  @override
  Future<LoanSettings> fetchSettings(AuthUser user) async {
    final res = await _client.get(Uri.parse('$_base/loans/settings'), headers: await _h());
    if (res.statusCode != 200) _throw(res.body, res.statusCode);
    return _settings(jsonDecode(res.body) as Map<String, dynamic>);
  }

  @override
  Future<LoanSettings> updateSettings({required AuthUser actor, required bool enabled}) async {
    final res = await _client.put(
      Uri.parse('$_base/loans/settings'),
      headers: await _h(),
      body: jsonEncode({'enabled': enabled}),
    );
    if (res.statusCode != 200) _throw(res.body, res.statusCode);
    return _settings(jsonDecode(res.body) as Map<String, dynamic>);
  }

  @override
  Future<List<LoanItem>> fetchMine(AuthUser user) async {
    final res = await _client.get(Uri.parse('$_base/loans/mine'), headers: await _h());
    if (res.statusCode != 200) _throw(res.body, res.statusCode);
    return _list(res.body);
  }

  @override
  Future<List<LoanItem>> fetchAll(AuthUser actor) async {
    final res = await _client.get(Uri.parse('$_base/loans'), headers: await _h());
    if (res.statusCode != 200) _throw(res.body, res.statusCode);
    return _list(res.body);
  }

  @override
  Future<LoanItem> create({
    required AuthUser actor,
    required int amount,
    required int installmentCount,
    required String reason,
  }) async {
    final res = await _client.post(
      Uri.parse('$_base/loans'),
      headers: await _h(),
      body: jsonEncode({
        'amount': amount,
        'installmentCount': installmentCount,
        'reason': reason,
      }),
    );
    if (res.statusCode != 200) _throw(res.body, res.statusCode);
    return _item(jsonDecode(res.body) as Map<String, dynamic>);
  }

  @override
  Future<LoanItem> decide({
    required AuthUser actor,
    required String id,
    required String status,
    String? note,
  }) async {
    final res = await _client.put(
      Uri.parse('$_base/loans/$id/status'),
      headers: await _h(),
      body: jsonEncode({'status': status, 'note': note ?? ''}),
    );
    if (res.statusCode != 200) _throw(res.body, res.statusCode);
    return _item(jsonDecode(res.body) as Map<String, dynamic>);
  }

  @override
  Future<LoanItem> markInstallmentPaid({
    required AuthUser actor,
    required String loanId,
    required int installmentNo,
    required bool paid,
  }) async {
    final res = await _client.put(
      Uri.parse('$_base/loans/$loanId/installments/$installmentNo/paid'),
      headers: await _h(),
      body: jsonEncode({'paid': paid}),
    );
    if (res.statusCode != 200) _throw(res.body, res.statusCode);
    return _item(jsonDecode(res.body) as Map<String, dynamic>);
  }

  @override
  Future<LoanItem> cancel({required AuthUser actor, required String id}) async {
    final res = await _client.put(
      Uri.parse('$_base/loans/$id/cancel'),
      headers: await _h(),
    );
    if (res.statusCode != 200) _throw(res.body, res.statusCode);
    return _item(jsonDecode(res.body) as Map<String, dynamic>);
  }
}
