import 'dart:async';
import 'dart:convert';

import 'package:http/http.dart' as http;

class ApiException implements Exception {
  const ApiException(this.message);
  final String message;

  @override
  String toString() => message;
}

/// A public HTTPS origin is the only server address bundled with the app.
class FrigoApi {
  FrigoApi(this._origin, this._installId, this._client);

  final Uri _origin;
  final String _installId;
  final http.Client _client;

  static Uri? parseOrigin(String value) {
    final uri = Uri.tryParse(value.trim());
    if (uri == null ||
        uri.scheme != 'https' ||
        uri.host.isEmpty ||
        uri.userInfo.isNotEmpty ||
        uri.hasQuery ||
        uri.hasFragment ||
        (uri.path.isNotEmpty && uri.path != '/')) {
      return null;
    }
    return uri;
  }

  Future<Map<String, dynamic>> post(
    String path,
    Map<String, Object> data, {
    required Duration timeout,
  }) async {
    final request = http.Request('POST', _origin.replace(path: path))
      ..followRedirects = false
      ..headers.addAll({
        'Content-Type': 'application/json',
        'X-Frigo-Install': _installId,
      })
      ..bodyBytes = utf8.encode(jsonEncode(data));
    try {
      final response = await _client
          .send(request)
          .then(http.Response.fromStream)
          .timeout(timeout);
      if (response.statusCode != 200) {
        throw ApiException('HTTP ${response.statusCode}');
      }
      final result = jsonDecode(utf8.decode(response.bodyBytes));
      if (result is Map<String, dynamic>) return result;
      throw const ApiException('Unexpected response.');
    } on TimeoutException {
      throw const ApiException('TimeoutException');
    } on http.ClientException {
      throw const ApiException('No connection.');
    } on FormatException {
      throw const ApiException('Unexpected response.');
    }
  }
}
