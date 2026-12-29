/// Persistent offline teleprompter script entity.
final class TeleprompterScript {
  const TeleprompterScript({
    required this.id,
    required this.title,
    required this.body,
    required this.createdAt,
    required this.updatedAt,
    this.scrollSpeed = 40.0,
    this.fontSize = 22.0,
    this.opacity = 0.65,
    this.mirrored = false,
  });

  final String id;
  final String title;
  final String body;
  final DateTime createdAt;
  final DateTime updatedAt;
  final double scrollSpeed;
  final double fontSize;
  final double opacity;
  final bool mirrored;

  TeleprompterScript copyWith({
    String? title,
    String? body,
    DateTime? updatedAt,
    double? scrollSpeed,
    double? fontSize,
    double? opacity,
    bool? mirrored,
  }) =>
      TeleprompterScript(
        id: id,
        title: title ?? this.title,
        body: body ?? this.body,
        createdAt: createdAt,
        updatedAt: updatedAt ?? this.updatedAt,
        scrollSpeed: scrollSpeed ?? this.scrollSpeed,
        fontSize: fontSize ?? this.fontSize,
        opacity: opacity ?? this.opacity,
        mirrored: mirrored ?? this.mirrored,
      );

  Map<String, Object?> toJson() => {
        'id': id,
        'title': title,
        'body': body,
        'createdAt': createdAt.toUtc().toIso8601String(),
        'updatedAt': updatedAt.toUtc().toIso8601String(),
        'scrollSpeed': scrollSpeed,
        'fontSize': fontSize,
        'opacity': opacity,
        'mirrored': mirrored,
      };

  static TeleprompterScript fromJson(Map<String, Object?> json) =>
      TeleprompterScript(
        id: json['id']! as String,
        title: json['title']! as String,
        body: json['body']! as String,
        createdAt: DateTime.parse(json['createdAt']! as String).toUtc(),
        updatedAt: DateTime.parse(json['updatedAt']! as String).toUtc(),
        scrollSpeed: (json['scrollSpeed'] as num?)?.toDouble() ?? 40.0,
        fontSize: (json['fontSize'] as num?)?.toDouble() ?? 22.0,
        opacity: (json['opacity'] as num?)?.toDouble() ?? 0.65,
        mirrored: json['mirrored'] as bool? ?? false,
      );
}
