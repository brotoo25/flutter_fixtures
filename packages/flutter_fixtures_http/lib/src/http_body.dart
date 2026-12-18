import 'dart:convert';
import 'dart:typed_data';

import 'package:flutter/foundation.dart' show listEquals;
import 'package:flutter_fixtures_core/flutter_fixtures_core.dart';
import 'package:http/http.dart' as http;

/// Render a fixture or a decoded Dio body. Ordinary lists are JSON arrays,
/// including arrays of numbers. Uint8List is the unambiguous binary form.
List<int> encodeHttpBody(Object? body, Map<String, String> headers) {
  if (body == null) return const [];
  if (body is Uint8List) {
    headers.putIfAbsent('content-type', () => 'application/octet-stream');
    return Uint8List.fromList(body);
  }
  final type = _mediaType(headers);
  if (type?.mimeType == 'application/octet-stream' && body is List) {
    return _bytes(body);
  }
  final text = body is String && !_isJson(type) ? body : jsonEncode(body);
  final mime = body is String ? 'text/plain' : 'application/json';
  headers['content-type'] ??= '$mime; charset=utf-8';
  _declareCharset(headers, type);
  final charset = _encoding(type);
  try {
    return charset.encode(text);
  } on ArgumentError {
    throw FormatException(
        'The HTTP body cannot be encoded as ${charset.name}.');
  }
}

/// The request payload is informational. Never subscribe to an upload to
/// describe it: only ordinary Request bodies are already available.
Object? requestPayload(http.BaseRequest request) {
  if (request is! http.Request || request.bodyBytes.isEmpty) return null;
  final payload = captureBody(request.bodyBytes, request.headers,
      preserveBytes: false)['body'];
  return payload is Uint8List ? Uint8List.fromList(payload) : payload;
}

/// Keep Dio's decoded body for shared sessions. Preserve the wire bytes
/// too when decoding loses information (e.g. JSON indentation or a BOM).
Map<String, Object?> captureBody(
  Uint8List bytes,
  Map<String, String> headers, {
  bool preserveBytes = true,
}) {
  final type = _mediaType(headers);
  final json = _isJson(type);
  final binary = {'body': bytes, 'bodyEncoding': 'bytes'};
  if (!json && type != null && !_isText(type)) {
    return binary;
  }
  // Distinguish an empty stream from a body Dio skipped on an error.
  if (bytes.isEmpty) return {'body': null, 'bodyEncoding': 'empty'};

  try {
    final encoding = _encoding(type);
    final text = encoding.decode(bytes);
    final body = json ? jsonDecode(text) : text;
    // Re-encoding also detects non-finite numbers that cannot be saved.
    final rendered = json ? jsonEncode(body) : text;
    return {
      'body': body,
      'bodyEncoding': json ? 'json' : 'text',
      if (preserveBytes &&
          (rendered != text || !listEquals(encoding.encode(text), bytes)))
        'bodyBase64': base64Encode(bytes),
    };
  } on FormatException {
    return binary;
  } on JsonUnsupportedObjectError {
    return binary;
  }
}

List<int> replayBody(Map captured, Map<String, String> headers) {
  final type = _mediaType(headers);
  final kind = captured['bodyEncoding'];
  if (kind == null || kind == 'empty') {
    final body = captured['body'];
    // Older Dio recordings predate the byte marker. A binary content type
    // distinguishes a download from an ordinary array of JSON numbers.
    if (body is List && type != null && !_isJson(type) && !_isText(type)) {
      return _bytes(body);
    }
    // Decoded Dio responses may also need inferred content headers.
    return encodeHttpBody(body, headers);
  }
  // Infer a charset only for decoded Dio data. Raw bytes from either
  // client keep the original charset, including its absence.
  if (captured['dioResponseType'] != null && kind != 'bytes') {
    if (kind == 'json') {
      headers.putIfAbsent('content-type', () => 'application/json');
    }
    if (kind == 'json' || _isJson(type)) _declareCharset(headers, type);
  }
  return recordedHttpBodyBytes(captured, charset: _encoding(type));
}

// package:http assumes UTF-8 only for application/json. Other JSON media
// types, including application/problem+json, otherwise default to Latin-1.
void _declareCharset(Map<String, String> headers, http.MediaType? type) {
  if (type != null &&
      !type.parameters.containsKey('charset') &&
      type.mimeType != 'application/json') {
    headers['content-type'] = '$type; charset=utf-8';
  }
}

http.MediaType? _mediaType(Map<String, String> headers) {
  final value = headers['content-type'];
  if (value == null) return null;
  try {
    return http.MediaType.parse(value);
  } on FormatException {
    return null;
  }
}

Encoding _encoding(http.MediaType? type) =>
    Encoding.getByName(type?.parameters['charset']) ?? utf8;

bool _isJson(http.MediaType? type) =>
    type?.subtype == 'json' || type?.subtype.endsWith('+json') == true;

bool _isText(http.MediaType type) =>
    type.type == 'text' ||
    type.subtype.endsWith('+xml') ||
    const {'xml', 'javascript', 'yaml', 'x-yaml', 'x-www-form-urlencoded'}
        .contains(type.subtype) ||
    (type.parameters.containsKey('charset') &&
        type.mimeType != 'application/octet-stream');

List<int> _bytes(List values) {
  if (values.any((value) => value is! int || value < 0 || value > 255)) {
    throw const FormatException('Expected byte values from 0 to 255.');
  }
  return List<int>.from(values);
}
