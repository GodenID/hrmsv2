import 'dart:convert';
import 'dart:io';

import 'package:prasasti_server/error_handler.dart';
import 'package:shelf/shelf.dart';
import 'package:shelf_cors_headers/shelf_cors_headers.dart';
import 'package:test/test.dart';

void main() {
  test('error tak tertangani jadi 500 JSON dengan header CORS', () async {
    final app = const Pipeline()
        .addMiddleware(corsHeaders())
        .addMiddleware(catchServerErrors())
        .addHandler((Request req) => throw StateError('boom'));

    final res = await app(
      Request(
        'POST',
        Uri.parse('http://localhost/kpi/assignments'),
        headers: {'origin': 'https://connect.prasastigroup.id'},
      ),
    );

    expect(res.statusCode, 500);
    expect(res.headers['content-type'], contains('application/json'));
    expect(
      res.headers['access-control-allow-origin'],
      'https://connect.prasastigroup.id',
    );
    expect(jsonDecode(await res.readAsString()), {
      'message': 'Terjadi kesalahan di server.',
    });
  });

  test('migrasi kpi_assignments menerima semua jenis indikator KPI', () {
    final sql = File('migrations/034_kpi_assignment_kinds.sql')
        .readAsStringSync();
    for (final kind in [
      'project',
      'client',
      'percent_admin',
      'note',
      'daily_task',
      'monthly_target',
    ]) {
      expect(sql, contains("'$kind'"));
    }
    expect(sql, contains('kpi_assignments_kind_check'));
  });
}
