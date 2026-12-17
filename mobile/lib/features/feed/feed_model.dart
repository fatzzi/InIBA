/// Models for `GET /feed` and `GET /posts/{postId}` (API doc 4.1, 4.4, data model "Post").
library;

import '../profile/profile_model.dart' show PagedList;

export '../profile/profile_model.dart' show PagedList;

/// Allowed reactions (API doc 1.2) and the emoji the app shows for each.
const kReactionEmoji = <String, String>{
  'heart': '❤️',
  'fire': '🔥',
  'laugh': '😂',
  'wow': '😮',
  'sad': '😢',
  'clap': '👏',
};

/// The caller's reaction state for one post, as returned by `POST/DELETE /posts/{postId}/reactions`
/// (API doc 5.1, 5.2).
class ReactionState {
  const ReactionState({
    required this.postId,
    required this.reactionCount,
    this.yourReaction,
  });

  final int postId;
  final int reactionCount;
  final String? yourReaction;

  factory ReactionState.fromJson(Map<String, dynamic> json) => ReactionState(
    postId: json['postId'] as int,
    reactionCount: json['reactionCount'] as int? ?? 0,
    yourReaction: json['yourReaction'] as String?,
  );
}

/// Posts and comments embed their author so the feed needs no extra profile calls.
class Author {
  const Author({
    required this.studentId,
    required this.name,
    this.profilePhoto,
  });

  final int studentId;
  final String name;
  final String? profilePhoto;

  factory Author.fromJson(Map<String, dynamic> json) => Author(
    studentId: json['studentId'] as int,
    name: (json['name'] as String?) ?? 'IBA student',
    profilePhoto: json['profilePhoto'] as String?,
  );
}

/// One comment on a post (API doc 5.3, 5.4).
class Comment {
  const Comment({
    required this.commentId,
    required this.postId,
    required this.author,
    required this.text,
    required this.timestamp,
  });

  final int commentId;
  final int postId;
  final Author author;
  final String text;
  final DateTime timestamp;

  factory Comment.fromJson(Map<String, dynamic> json) => Comment(
    commentId: json['commentId'] as int,
    postId: json['postId'] as int,
    author: Author.fromJson(json['author'] as Map<String, dynamic>),
    text: json['text'] as String,
    timestamp: DateTime.parse(json['timestamp'] as String).toUtc(),
  );

  static PagedList<Comment> pageFromJson(Map<String, dynamic> json) =>
      PagedList.fromJson(json, Comment.fromJson);
}

/// Longest comment the API accepts (API doc 5.3).
const kCommentMax = 300;

/// A preset campus zone (API doc 4.6).
class Zone {
  const Zone({required this.tagId, required this.zoneName});

  final int tagId;
  final String zoneName;

  factory Zone.fromJson(Map<String, dynamic> json) =>
      Zone(tagId: json['tagId'] as int, zoneName: json['zoneName'] as String);

  @override
  bool operator ==(Object other) => other is Zone && other.tagId == tagId;

  @override
  int get hashCode => tagId.hashCode;
}

class Post {
  const Post({
    required this.postId,
    required this.author,
    required this.timestamp,
    this.content,
    this.imageBack,
    this.imageFront,
    this.isMoment = false,
    this.locationTag,
    this.reactionCount = 0,
    this.commentCount = 0,
    this.commentsEnabled = true,
    this.yourReaction,
  });

  final int postId;
  final Author author;
  final DateTime timestamp;
  final String? content;
  final String? imageBack;
  final String? imageFront;
  final bool isMoment;
  final Zone? locationTag;
  final int reactionCount;
  final int commentCount;

  /// False when the author turned comments off (SCRUM-87): the thread can be read but not added to.
  final bool commentsEnabled;

  /// The caller's own reaction (one of [kReactionEmoji]'s keys), or null.
  final String? yourReaction;

  /// Text-only posts have no images (API doc 1.2).
  bool get hasPhoto => _set(imageBack) || _set(imageFront);

  static bool _set(String? s) => s != null && s.isNotEmpty;

  factory Post.fromJson(Map<String, dynamic> json) => Post(
    postId: json['postId'] as int,
    author: Author.fromJson(json['author'] as Map<String, dynamic>),
    timestamp: DateTime.parse(json['timestamp'] as String).toUtc(),
    content: json['content'] as String?,
    imageBack: json['imageBack'] as String?,
    imageFront: json['imageFront'] as String?,
    isMoment: json['isMoment'] as bool? ?? false,
    locationTag: json['locationTag'] is Map<String, dynamic>
        ? Zone.fromJson(json['locationTag'] as Map<String, dynamic>)
        : null,
    reactionCount: json['reactionCount'] as int? ?? 0,
    commentCount: json['commentCount'] as int? ?? 0,
    commentsEnabled: json['commentsEnabled'] as bool? ?? true,
    yourReaction: json['yourReaction'] as String?,
  );

  static PagedList<Post> pageFromJson(Map<String, dynamic> json) =>
      PagedList.fromJson(json, Post.fromJson);
}

/// "just now", "5 min ago", "3 h ago", "2 d ago", then the date ("5 Oct").
String timeAgo(DateTime timestamp, {DateTime? now}) {
  final diff = (now ?? DateTime.now()).toUtc().difference(timestamp.toUtc());
  if (diff.inMinutes < 1) return 'just now';
  if (diff.inMinutes < 60) return '${diff.inMinutes} min ago';
  if (diff.inHours < 24) return '${diff.inHours} h ago';
  if (diff.inDays < 7) return '${diff.inDays} d ago';
  const months = [
    'Jan',
    'Feb',
    'Mar',
    'Apr',
    'May',
    'Jun',
    'Jul',
    'Aug',
    'Sep',
    'Oct',
    'Nov',
    'Dec',
  ];
  final local = timestamp.toLocal();
  return '${local.day} ${months[local.month - 1]}';
}
