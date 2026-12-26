class PlayEvent {
  final String videoId;
  final String title;
  final String artist;
  final String thumbnailUrl;
  final String? channelId;
  final DateTime startedAt;
  final int listenedMs;
  final String? mainArtist;

  const PlayEvent({
    required this.videoId,
    required this.title,
    required this.artist,
    required this.thumbnailUrl,
    this.channelId,
    required this.startedAt,
    required this.listenedMs,
    this.mainArtist,
  });

  String get countedArtist => mainArtist ?? artist;

  PlayEvent withNames({
    required String title,
    required String artist,
    required String mainArtist,
  }) => PlayEvent(
    videoId: videoId,
    title: title,
    artist: artist,
    thumbnailUrl: thumbnailUrl,
    channelId: channelId,
    startedAt: startedAt,
    listenedMs: listenedMs,
    mainArtist: mainArtist,
  );

  Duration get listened => Duration(milliseconds: listenedMs);

  String get docId {
    final safeId = videoId.replaceAll(RegExp(r'[^A-Za-z0-9_-]'), '_');
    final trimmed = safeId.length > 80
        ? safeId.substring(safeId.length - 80)
        : safeId;
    return '${startedAt.millisecondsSinceEpoch}_$trimmed';
  }

  Map<String, dynamic> toJson() => {
    'v': videoId,
    't': title,
    'a': artist,
    'th': thumbnailUrl,
    'c': channelId,
    's': startedAt.millisecondsSinceEpoch,
    'l': listenedMs,
  };

  static PlayEvent? fromJson(Map<String, dynamic> json) {
    final videoId = json['v'];
    final startedAtMs = json['s'];
    if (videoId is! String || startedAtMs is! int) return null;
    return PlayEvent(
      videoId: videoId,
      title: json['t'] is String ? json['t'] as String : '',
      artist: json['a'] is String ? json['a'] as String : '',
      thumbnailUrl: json['th'] is String ? json['th'] as String : '',
      channelId: json['c'] is String ? json['c'] as String : null,
      startedAt: DateTime.fromMillisecondsSinceEpoch(startedAtMs),
      listenedMs: json['l'] is int ? json['l'] as int : 0,
    );
  }
}
