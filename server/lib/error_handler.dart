import 'dart:convert';
import 'dart:io';

import 'package:shelf/shelf.dart';

/// Mengubah error tak tertangani menjadi respons JSON 500.
///
/// Dipasang DI DALAM `corsHeaders()`: kalau handler melempar exception,
/// `corsHeaders` tidak sempat menambahkan header CORS sehingga browser
/// menampilkan galat CORS (bukan galat server aslinya). Dengan middleware
/// ini respons 500 tetap membawa header CORS dan pesan JSON yang jelas.
Middleware catchServerErrors() {
  return (Handler inner) {
    return (Request req) async {
      try {
        return await inner(req);
      } catch (e, st) {
        stderr.writeln(
          'Unhandled error ${req.method} ${req.requestedUri}: $e\n$st',
        );
        return Response.internalServerError(
          body: jsonEncode({'message': 'Terjadi kesalahan di server.'}),
          headers: {'content-type': 'application/json'},
        );
      }
    };
  };
}
