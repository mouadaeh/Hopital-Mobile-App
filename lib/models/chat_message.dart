class ChatMessage {
  final String role; // 'user' | 'assistant'
  final String content;
  final DateTime createdAt;
  final bool isEmergency;

  const ChatMessage({
    required this.role,
    required this.content,
    required this.createdAt,
    this.isEmergency = false,
  });

  Map<String, dynamic> toApiJson() => {
        'role': role,
        'content': content,
      };
}
