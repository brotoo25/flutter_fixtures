import 'dart:convert';
import 'dart:typed_data';

/// Restores the wire bytes of a recorded HTTP [response] for either client.
///
/// Pass the [charset] and [mimeType] from the response headers. Legacy
/// unmarked lists are JSON arrays unless the media type signals raw bytes.
/// A missing body is empty, unlike an explicit JSON null.
Uint8List recordedHttpBodyBytes(
  Map response, {
  Encoding charset = utf8,
  String? mimeType,
}) {
  final body = response['body'];
  final kind = response['bodyEncoding'];
  if (body is Uint8List) return Uint8List.fromList(body);
  if (kind == 'bytes' ||
      (kind == null &&
          body is List &&
          mimeType == 'application/octet-stream')) {
    if (body is! List ||
        body.any((value) => value is! int || value < 0 || value > 255)) {
      throw const FormatException('Expected byte values from 0 to 255.');
    }
    return Uint8List.fromList(body.cast<int>());
  }
  if (body == null && kind != 'json') return Uint8List(0);
  // A saved empty response can acquire a body when the session is edited.
  final json = kind == 'json' ||
      body is! String ||
      (kind == 'empty' &&
          (mimeType?.endsWith('/json') == true ||
              mimeType?.endsWith('+json') == true));
  final raw = response['bodyBase64'];
  if (raw is String) {
    // Keep original formatting only if it still represents the editable body.
    try {
      final bytes = base64Decode(raw);
      final text = charset.decode(bytes);
      if (json
          ? jsonEncode(jsonDecode(text)) == jsonEncode(body)
          : text == body) {
        return bytes;
      }
    } on FormatException {
      // An edited charset or a damaged byte copy can invalidate the original.
    }
  }
  final text = json ? jsonEncode(body) : body;
  try {
    final bytes = charset.encode(text);
    return bytes is Uint8List ? bytes : Uint8List.fromList(bytes);
  } on ArgumentError {
    throw FormatException(
        'The recorded body cannot be encoded as ${charset.name}.');
  }
}
