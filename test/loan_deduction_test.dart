import 'package:flutter_test/flutter_test.dart';

import 'package:hrms_app/data/loan_repository.dart';

LoanItem _loan({
  String id = 'l1',
  String username = 'rani',
  String fullName = 'Rani',
  String status = 'approved',
  List<LoanInstallment> installments = const [],
}) =>
    LoanItem(
      id: id,
      username: username,
      fullName: fullName,
      amount: 1000000,
      reason: 'Kebutuhan',
      installmentCount: installments.length,
      installmentAmount: 250000,
      deductionDay: 28,
      status: status,
      approvedBy: 'goden',
      approvedByName: 'Goden',
      approvedAt: DateTime(2026, 11, 1),
      note: '',
      createdAt: DateTime(2026, 11, 1),
      installments: installments,
    );

LoanInstallment _ins(
  int no,
  int month,
  int amount, {
  DateTime? paidAt,
  String? paidBy,
}) =>
    LoanInstallment(
      no: no,
      dueDate: DateTime(2026, month, 28),
      amount: amount,
      paidAt: paidAt,
      paidBy: paidBy,
    );

void main() {
  test('hanya pinjaman disetujui + cicilan pada bulan terpilih', () {
    final loans = [
      _loan(
        id: 'l1',
        installments: [
          _ins(1, 11, 250000, paidAt: DateTime(2026, 11, 28), paidBy: 'goden'),
          _ins(2, 12, 250000),
          _ins(3, 1, 250000),
        ],
      ),
      _loan(
        id: 'l2',
        status: 'pending',
        installments: [_ins(1, 12, 500000)],
      ),
      _loan(
        id: 'l3',
        status: 'rejected',
        installments: [_ins(1, 12, 500000)],
      ),
    ];
    final dec = loanDeductionsForMonth(loans, DateTime(2026, 12));
    expect(dec, hasLength(1));
    expect(dec.first.installment.no, 2);
    expect(dec.first.installment.amount, 250000);
    expect(dec.first.loan.amount, 1000000);
    expect(dec.first.installment.isPaid, isFalse);

    final nov = loanDeductionsForMonth(loans, DateTime(2026, 11));
    expect(nov, hasLength(1));
    expect(nov.first.installment.isPaid, isTrue);

    expect(loanDeductionsForMonth(loans, DateTime(2026, 10)), isEmpty);
  });

  test('dua pinjaman di bulan sama diurutkan berdasarkan tanggal potong', () {
    final loans = [
      _loan(
        id: 'l1',
        username: 'andi',
        fullName: 'Andi',
        installments: [
          LoanInstallment(
            no: 1,
            dueDate: DateTime(2026, 12, 20),
            amount: 100000,
          ),
        ],
      ),
      _loan(
        id: 'l2',
        username: 'rani',
        fullName: 'Rani',
        installments: [
          LoanInstallment(
            no: 1,
            dueDate: DateTime(2026, 12, 5),
            amount: 200000,
          ),
        ],
      ),
    ];
    final dec = loanDeductionsForMonth(loans, DateTime(2026, 12));
    expect(dec.map((d) => d.loan.username).toList(), ['rani', 'andi']);
  });
}
