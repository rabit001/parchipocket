import 'dart:convert';
import 'dart:io';

import 'package:firebase_app_check/firebase_app_check.dart';
import 'package:firebase_auth/firebase_auth.dart';

class SupportIssueResult {
  const SupportIssueResult({required this.issueNumber, required this.issueUrl});
  final int issueNumber;
  final String issueUrl;
}

class SupportIssueClient {
  SupportIssueClient({String? endpoint})
    : _endpoint =
          endpoint ??
          'https://us-central1-parchipocket.cloudfunctions.net/createSupportIssue';

  final String _endpoint;

  static String redactSensitive(String input) =>
      input
          .replaceAll(
            RegExp(r'Bearer\s+[A-Za-z0-9\-._~+/]+=*', caseSensitive: false),
            'Bearer [REDACTED]',
          )
          .replaceAll(
            RegExp(r'\beyJ[A-Za-z0-9\-_]+\.[A-Za-z0-9\-_]+\.[A-Za-z0-9\-_]+\b'),
            '[REDACTED_JWT]',
          )
          .replaceAll(
            RegExp(r'gh[pousr]_[A-Za-z0-9_]{20,}'),
            '[REDACTED_TOKEN]',
          )
          .replaceAll(
            RegExp(r'github_pat_[A-Za-z0-9_]{20,}'),
            '[REDACTED_TOKEN]',
          )
          .replaceAll(RegExp(r'AIza[0-9A-Za-z\-_]{30,}'), '[REDACTED_API_KEY]')
          .replaceAll(
            RegExp(r'[A-Za-z0-9._%+-]+@[A-Za-z0-9.-]+\.[A-Za-z]{2,}'),
            '[REDACTED_EMAIL]',
          )
          .replaceAll(
            RegExp(r'(?:\+91[\s-]?)?[6-9]\d{9}\b'),
            '[REDACTED_PHONE]',
          )
          .replaceAllMapped(
            RegExp(r'\b(password|otp|pin)\s*[:=]\s*\S+', caseSensitive: false),
            (m) => '${m.group(1)}=[REDACTED]',
          )
          .trim();

  Future<SupportIssueResult> submitIssue({
    required String title,
    required String category,
    required String description,
    required String appVersion,
    required String deviceInfo,
    String? contact,
  }) async {
    final user = FirebaseAuth.instance.currentUser;
    final idToken = await user?.getIdToken();
    if (idToken == null || idToken.isEmpty) {
      throw const HttpException('Sign in required to submit a support issue.');
    }

    final client =
        HttpClient()..connectionTimeout = const Duration(seconds: 15);
    try {
      final request = await client.postUrl(Uri.parse(_endpoint));
      request.headers.contentType = ContentType.json;
      request.headers.set(HttpHeaders.authorizationHeader, 'Bearer $idToken');
      try {
        final appCheckToken = await FirebaseAppCheck.instance.getToken();
        if (appCheckToken != null && appCheckToken.isNotEmpty) {
          request.headers.set('X-Firebase-AppCheck', appCheckToken);
        }
      } catch (_) {
        // Allow emulator/test environments without App Check initialized.
      }
      request.write(
        jsonEncode(<String, Object?>{
          'title': redactSensitive(title),
          'category': category,
          'description': redactSensitive(description),
          'appVersion': appVersion,
          'deviceInfo': redactSensitive(deviceInfo),
          if (contact != null && contact.trim().isNotEmpty)
            'contact': redactSensitive(contact),
        }),
      );
      final response = await request.close().timeout(
        const Duration(seconds: 20),
      );
      final body = await utf8.decodeStream(response);
      Map<String, dynamic>? decoded;
      try {
        final raw = jsonDecode(body);
        if (raw is Map<String, dynamic>) decoded = raw;
      } on FormatException {
        decoded = null;
      }
      if (response.statusCode == 201 && decoded != null) {
        return SupportIssueResult(
          issueNumber: (decoded['issueNumber'] as num).toInt(),
          issueUrl: (decoded['issueUrl'] as String?) ?? '',
        );
      }
      final err =
          (decoded?['error'] as String?) ??
          'Submission failed (${response.statusCode})';
      throw HttpException(err);
    } finally {
      client.close(force: true);
    }
  }
}
