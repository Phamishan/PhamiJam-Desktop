class AppUpdateInfo {
  final String latestVersion;
  final String downloadUrl;
  final String? releaseNotes;
  final int? sizeBytes;
  final String? sha256;

  const AppUpdateInfo({
    required this.latestVersion,
    required this.downloadUrl,
    this.releaseNotes,
    this.sizeBytes,
    this.sha256,
  });
}
