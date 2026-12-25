import 'package:flutter_test/flutter_test.dart';

import 'package:hrms_app/data/leave_repository.dart';

void main() {
  group('LeaveBalance penyesuaian kuota', () {
    test('kuota dasar 12 dipotong 2 jadi 10', () {
      final b = LeaveBalance(
        year: 2026,
        quota: 10,
        used: 0,
        pending: 0,
        baseQuota: 12,
        adjustments: [
          LeaveQuotaAdjustment(
            id: 'a1',
            days: -2,
            note: 'Cuti bersama Natal',
            createdBy: 'goden',
            createdAt: DateTime(2026, 12, 26),
          ),
        ],
      );
      expect(b.adjustment, -2);
      expect(b.hasAdjustment, isTrue);
      expect(b.quota, 10);
      expect(b.remaining, 10);
      expect(b.adjustments.first.note, 'Cuti bersama Natal');
      expect(b.adjustments.first.days, -2);
    });

    test('tanpa penyesuaian tetap normal', () {
      final b = LeaveBalance(
        year: 2026,
        quota: 12,
        used: 3,
        pending: 1,
        baseQuota: 12,
      );
      expect(b.adjustment, 0);
      expect(b.hasAdjustment, isFalse);
      expect(b.remaining, 9);
      expect(b.available, 8);
    });
  });
}
