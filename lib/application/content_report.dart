import 'dart:convert';
import 'dart:math';

enum ContentReportReason {
  harassment,
  hate,
  threats,
  sexual,
  spam,
  personalData,
  other;

  String get wire => this == personalData ? 'personal_data' : name;
}

/// An explicit, immutable selection. Retrying must reuse this same instance.
class ContentReport {
  ContentReport({
    required this.senderNodeId,
    required this.reason,
    this.reasonText = '',
    this.messageText,
    this.receivedAt,
    String? requestId,
  }) : requestId = requestId ?? _newId() {
    if (!RegExp(r'^[a-f0-9]{16}$').hasMatch(senderNodeId) ||
        !RegExp(r'^[a-f0-9]{32}$').hasMatch(this.requestId)) {
      throw const FormatException('Invalid report identifier');
    }
    if (utf8.encode(reasonText).length > 1000 ||
        (reason == ContentReportReason.other && reasonText.trim().isEmpty)) {
      throw const FormatException('Invalid report reason');
    }
    if ((messageText == null) != (receivedAt == null) ||
        (messageText != null &&
            (messageText!.isEmpty ||
                messageText!.trim().isEmpty ||
                utf8.encode(messageText!).length > 2048)) ||
        (receivedAt != null &&
            (receivedAt! < 0 || receivedAt! > 253402300799999))) {
      throw const FormatException('Invalid selected report message');
    }
  }

  final String requestId;
  final String senderNodeId;
  final ContentReportReason reason;
  final String reasonText;
  final String? messageText;
  final int? receivedAt;

  static String _newId() {
    final random = Random.secure();
    return List.generate(
      16,
      (_) => random.nextInt(256).toRadixString(16).padLeft(2, '0'),
    ).join();
  }

  Map<String, Object> toJson() => {
    'schema_version': 1,
    'client_request_id': requestId,
    'subject': messageText == null ? 'node' : 'message',
    'sender_node_id': senderNodeId,
    if (messageText != null)
      'message': {'text': messageText!, 'received_at': receivedAt!},
    'reason_code': reason.wire,
    if (reasonText.isNotEmpty) 'reason_text': reasonText,
  };
}
