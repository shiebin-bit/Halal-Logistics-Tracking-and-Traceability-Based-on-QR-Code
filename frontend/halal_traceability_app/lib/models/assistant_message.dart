class AssistantSource {
  const AssistantSource({
    required this.type,
    required this.label,
    this.entityId,
  });

  final String type;
  final String label;
  final String? entityId;

  factory AssistantSource.fromJson(Map<String, dynamic> json) {
    return AssistantSource(
      type: (json['type'] ?? 'context').toString(),
      label: (json['label'] ?? 'Operational data').toString(),
      entityId: json['entity_id']?.toString(),
    );
  }
}

class AssistantMessage {
  const AssistantMessage({
    required this.role,
    required this.content,
    required this.createdAt,
    this.sources = const <AssistantSource>[],
    this.refreshedAt,
  });

  final String role;
  final String content;
  final DateTime createdAt;
  final List<AssistantSource> sources;
  final DateTime? refreshedAt;

  factory AssistantMessage.user(String content) {
    return AssistantMessage(
      role: 'user',
      content: content,
      createdAt: DateTime.now(),
    );
  }

  factory AssistantMessage.assistant(
    String content, {
    List<AssistantSource> sources = const <AssistantSource>[],
    DateTime? refreshedAt,
  }) {
    return AssistantMessage(
      role: 'assistant',
      content: content,
      createdAt: DateTime.now(),
      sources: sources,
      refreshedAt: refreshedAt,
    );
  }

  Map<String, dynamic> toRequestJson() {
    return {
      'role': role,
      'content': content,
    };
  }
}
