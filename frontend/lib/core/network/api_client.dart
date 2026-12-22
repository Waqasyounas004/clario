import 'dart:async';
import 'dart:convert';

import 'package:http/http.dart' as http;

import '../config/env_config.dart';
import '../errors/error_mapper.dart';

/// Thin wrapper around `package:http`.
/// - Adds JSON + Bearer token headers
/// - Unwraps the backend envelope `{ success, message, data }` and returns `data`
/// - Converts every failure into an [AppError] through [ErrorMapper]
///
/// Deliberately avoids `dart:io` so it works on Flutter Web.
class ApiClient {
  ApiClient({required String? Function() tokenProvider, http.Client? client})
      : _tokenProvider = tokenProvider,
        _client = client ?? http.Client();

  /// Returns the current access token (from Supabase), or null if logged out.
  final String? Function() _tokenProvider;
  final http.Client _client;

  Future<dynamic> get(String path, {Map<String, String>? query, bool auth = false}) =>
      _send('GET', path, query: query, auth: auth);

  Future<dynamic> post(String path, {Object? body, bool auth = false}) => _send('POST', path, body: body, auth: auth);

  Future<dynamic> put(String path, {Object? body, bool auth = false}) => _send('PUT', path, body: body, auth: auth);

  Future<dynamic> delete(String path, {bool auth = false}) => _send('DELETE', path, auth: auth);

  Future<dynamic> _send(
    String method,
    String path, {
    Map<String, String>? query,
    Object? body,
    bool auth = false,
  }) async {
    final uri = Uri.parse('${EnvConfig.apiBaseUrl}$path').replace(
      queryParameters: (query == null || query.isEmpty) ? null : query,
    );

    final request = http.Request(method, uri)..headers.addAll(await _headers(auth));
    if (body != null) request.body = jsonEncode(body);

    try {
      final streamed = await _client.send(request).timeout(EnvConfig.apiTimeout);
      final response = await http.Response.fromStream(streamed);
      return _handle(response);
    } on TimeoutException catch (e, st) {
      throw ErrorMapper.map(e, st);
    } on http.ClientException catch (e, st) {
      throw ErrorMapper.map(e, st);
    }
  }

  Future<Map<String, String>> _headers(bool auth) async {
    final headers = <String, String>{
      'Content-Type': 'application/json',
      'Accept': 'application/json',
    };
    if (auth) {
      final token = _tokenProvider();
      if (token != null) headers['Authorization'] = 'Bearer $token';
    }
    return headers;
  }

  dynamic _handle(http.Response response) {
    dynamic json;
    if (response.bodyBytes.isNotEmpty) {
      try {
        // Decode bytes as UTF-8 so news titles with ' " é etc. show correctly.
        json = jsonDecode(utf8.decode(response.bodyBytes));
      } on FormatException {
        json = null;
      }
    }

    if (response.statusCode >= 200 && response.statusCode < 300) {
      // Old envelope style { success, message, data } -> data.
      // FastAPI returns the object itself -> return it as is.
      if (json is Map<String, dynamic> && json.containsKey('success') && json.containsKey('data')) {
        return json['data'];
      }
      return json;
    }

    // FastAPI {detail} / old API {message}: the mapper only keeps a plain, human text.
    throw ErrorMapper.fromHttp(response.statusCode, json);
  }
}
