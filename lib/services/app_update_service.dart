import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'package:crypto/crypto.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:http/http.dart' as http;
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';
import 'package:shared_preferences/shared_preferences.dart';
import '../data/local/app_database.dart';

/// Current compiled fallback version metadata (overridden at runtime on Android
/// by `PackageManager` via `com.woodquill/app_updater`).
const String kFallbackAppVersionName = '1.5.1';
const int kFallbackAppBuildNumber = 7;

const List<String> kUpdateManifestUrls = [
  'https://raw.githubusercontent.com/tonyso0428/WoodQuill/main/releases/latest.json',
  'https://cdn.jsdelivr.net/gh/tonyso0428/WoodQuill@main/releases/latest.json',
  'https://ghfast.top/https://raw.githubusercontent.com/tonyso0428/WoodQuill/main/releases/latest.json',
];

@immutable
class InstalledAppVersion {
  const InstalledAppVersion({
    required this.versionName,
    required this.versionCode,
    required this.supportedAbis,
  });

  final String versionName;
  final int versionCode;
  final List<String> supportedAbis;

  String get preferredAbi {
    if (supportedAbis.contains('arm64-v8a')) return 'arm64-v8a';
    if (supportedAbis.contains('armeabi-v7a')) return 'armeabi-v7a';
    if (supportedAbis.contains('x86_64')) return 'x86_64';
    return 'arm64-v8a';
  }
}

@immutable
class ApkAssetInfo {
  const ApkAssetInfo({
    required this.abi,
    required this.fileName,
    required this.sizeBytes,
    required this.sha256,
    required this.urls,
  });

  final String abi;
  final String fileName;
  final int sizeBytes;
  final String sha256;
  final List<String> urls;

  factory ApkAssetInfo.fromJson(String abi, Map<String, dynamic> json) {
    final rawUrls = json['urls'];
    final urls = rawUrls is List
        ? rawUrls.whereType<String>().where((u) => u.trim().isNotEmpty).toList()
        : const <String>[];
    return ApkAssetInfo(
      abi: abi,
      fileName: json['fileName'] as String? ?? 'WoodQuill-$abi.apk',
      sizeBytes: (json['sizeBytes'] as num?)?.toInt() ?? 0,
      sha256: (json['sha256'] as String? ?? '').trim().toLowerCase(),
      urls: urls,
    );
  }
}

@immutable
class AppReleaseManifest {
  const AppReleaseManifest({
    required this.versionName,
    required this.buildNumber,
    required this.releaseDate,
    required this.changelog,
    required this.apks,
  });

  final String versionName;
  final int buildNumber;
  final String releaseDate;
  final List<String> changelog;
  final Map<String, ApkAssetInfo> apks;

  ApkAssetInfo? pickAssetForAbis(List<String> supportedAbis) {
    for (final abi in supportedAbis) {
      if (apks.containsKey(abi)) return apks[abi];
    }
    return apks['arm64-v8a'] ?? (apks.values.isNotEmpty ? apks.values.first : null);
  }

  factory AppReleaseManifest.fromJson(Map<String, dynamic> json) {
    final rawNotes = json['changelog'];
    final notes = rawNotes is List
        ? rawNotes.whereType<String>().toList()
        : const <String>[];
    final apksMap = <String, ApkAssetInfo>{};
    final rawApks = json['apks'];
    if (rawApks is Map<String, dynamic>) {
      for (final entry in rawApks.entries) {
        if (entry.value is Map<String, dynamic>) {
          apksMap[entry.key] = ApkAssetInfo.fromJson(
            entry.key,
            entry.value as Map<String, dynamic>,
          );
        }
      }
    }
    return AppReleaseManifest(
      versionName: (json['versionName'] as String? ?? '').trim(),
      buildNumber: (json['buildNumber'] as num?)?.toInt() ?? 0,
      releaseDate: json['releaseDate'] as String? ?? '',
      changelog: notes,
      apks: apksMap,
    );
  }
}

enum UpdatePhase {
  idle,
  checking,
  upToDate,
  available,
  downloading,
  verifying,
  readyToInstall,
  permissionRequired,
  error,
}

@immutable
class AppUpdateState {
  const AppUpdateState({
    this.phase = UpdatePhase.idle,
    this.installedVersion = const InstalledAppVersion(
      versionName: kFallbackAppVersionName,
      versionCode: kFallbackAppBuildNumber,
      supportedAbis: ['arm64-v8a'],
    ),
    this.manifest,
    this.receivedBytes = 0,
    this.totalBytes = 0,
    this.speedBytesPerSec = 0,
    this.activeSourceIndex = 0,
    this.downloadedApkPath,
    this.errorMessage,
    this.runInBackground = false,
  });

  final UpdatePhase phase;
  final InstalledAppVersion installedVersion;
  final AppReleaseManifest? manifest;
  final int receivedBytes;
  final int totalBytes;
  final double speedBytesPerSec;
  final int activeSourceIndex;
  final String? downloadedApkPath;
  final String? errorMessage;
  final bool runInBackground;

  double get progress {
    if (totalBytes <= 0) return 0;
    return (receivedBytes / totalBytes).clamp(0.0, 1.0);
  }

  bool get hasUpdateAvailable =>
      manifest != null &&
      (phase == UpdatePhase.available ||
          phase == UpdatePhase.downloading ||
          phase == UpdatePhase.verifying ||
          phase == UpdatePhase.readyToInstall ||
          phase == UpdatePhase.permissionRequired);

  AppUpdateState copyWith({
    UpdatePhase? phase,
    InstalledAppVersion? installedVersion,
    AppReleaseManifest? manifest,
    bool clearManifest = false,
    int? receivedBytes,
    int? totalBytes,
    double? speedBytesPerSec,
    int? activeSourceIndex,
    String? downloadedApkPath,
    bool clearDownloadedPath = false,
    String? errorMessage,
    bool clearError = false,
    bool? runInBackground,
  }) {
    return AppUpdateState(
      phase: phase ?? this.phase,
      installedVersion: installedVersion ?? this.installedVersion,
      manifest: clearManifest ? null : (manifest ?? this.manifest),
      receivedBytes: receivedBytes ?? this.receivedBytes,
      totalBytes: totalBytes ?? this.totalBytes,
      speedBytesPerSec: speedBytesPerSec ?? this.speedBytesPerSec,
      activeSourceIndex: activeSourceIndex ?? this.activeSourceIndex,
      downloadedApkPath: clearDownloadedPath
          ? null
          : (downloadedApkPath ?? this.downloadedApkPath),
      errorMessage: clearError ? null : (errorMessage ?? this.errorMessage),
      runInBackground: runInBackground ?? this.runInBackground,
    );
  }
}

class AppUpdateService {
  static const MethodChannel _channel = MethodChannel('com.woodquill/app_updater');
  static const String _prefLastAutoCheckMs = 'woodquill_update_last_auto_check_ms';
  static const String _prefSkippedVersion = 'woodquill_update_skipped_version';

  /// Compares semantic versions (`major.minor.patch`) and optional build numbers.
  /// Returns true iff [remoteVersionName]/[remoteBuild] is strictly newer than
  /// [localVersionName]/[localVersionCode]. Safely strips Flutter split-per-abi
  /// `1000 * abiIndex` prefixes from `localVersionCode`.
  static bool isNewerVersion({
    required String localVersionName,
    required int localVersionCode,
    required String remoteVersionName,
    int remoteBuildNumber = 0,
  }) {
    final localParts = _parseSemver(localVersionName);
    final remoteParts = _parseSemver(remoteVersionName);
    for (var i = 0; i < 3; i++) {
      if (remoteParts[i] != localParts[i]) {
        return remoteParts[i] > localParts[i];
      }
    }
    if (remoteBuildNumber > 0) {
      final localBaseBuild =
          localVersionCode >= 1000 ? (localVersionCode % 1000) : localVersionCode;
      return remoteBuildNumber > localBaseBuild;
    }
    return false;
  }

  static List<int> _parseSemver(String raw) {
    final cleaned = raw.trim().replaceFirst(RegExp(r'^[vV]'), '').split('+').first;
    final segments = cleaned.split('.');
    return List<int>.generate(
      3,
      (i) => i < segments.length ? (int.tryParse(segments[i]) ?? 0) : 0,
    );
  }

  static Future<InstalledAppVersion> getInstalledVersion() async {
    if (!Platform.isAndroid) {
      return const InstalledAppVersion(
        versionName: kFallbackAppVersionName,
        versionCode: kFallbackAppBuildNumber,
        supportedAbis: ['arm64-v8a'],
      );
    }
    try {
      final res = await _channel.invokeMapMethod<String, dynamic>('getAppVersionInfo');
      if (res != null) {
        final rawAbis = res['supportedAbis'];
        final abis = rawAbis is List
            ? rawAbis.whereType<String>().toList()
            : const ['arm64-v8a'];
        return InstalledAppVersion(
          versionName: res['versionName'] as String? ?? kFallbackAppVersionName,
          versionCode: (res['versionCode'] as num?)?.toInt() ?? kFallbackAppBuildNumber,
          supportedAbis: abis.isEmpty ? const ['arm64-v8a'] : abis,
        );
      }
    } catch (_) {
      // Fallback safely on non-Android or test environments
    }
    return const InstalledAppVersion(
      versionName: kFallbackAppVersionName,
      versionCode: kFallbackAppBuildNumber,
      supportedAbis: ['arm64-v8a'],
    );
  }

  static Future<bool> canInstallPackages() async {
    if (!Platform.isAndroid) return true;
    try {
      return (await _channel.invokeMethod<bool>('canInstallPackages')) ?? true;
    } catch (_) {
      return true;
    }
  }

  static Future<void> openInstallPermissionSettings() async {
    if (!Platform.isAndroid) return;
    await _channel.invokeMethod<bool>('openInstallPermissionSettings');
  }

  static Future<bool> triggerNativeApkInstall(String apkPath) async {
    if (!Platform.isAndroid) return false;
    await AppDatabase.instance.flushWalCheckpoint();
    final ok = await _channel.invokeMethod<bool>('installApk', {'path': apkPath});
    return ok == true;
  }

  /// Fetches `releases/latest.json` across primary & mirror endpoints with fast failover.
  static Future<AppReleaseManifest> fetchLatestManifest({
    http.Client? client,
  }) async {
    final httpClient = client ?? http.Client();
    Object? lastError;
    try {
      for (final rawUrl in kUpdateManifestUrls) {
        try {
          final bustUrl = '$rawUrl?t=${DateTime.now().millisecondsSinceEpoch}';
          final resp = await httpClient
              .get(Uri.parse(bustUrl))
              .timeout(const Duration(seconds: 7));
          if (resp.statusCode == 200) {
            final decoded = jsonDecode(utf8.decode(resp.bodyBytes));
            if (decoded is Map<String, dynamic>) {
              final manifest = AppReleaseManifest.fromJson(decoded);
              if (manifest.versionName.isNotEmpty) {
                return manifest;
              }
            }
          }
          lastError = 'HTTP ${resp.statusCode}';
        } catch (e) {
          lastError = e;
        }
      }
    } finally {
      if (client == null) httpClient.close();
    }
    throw Exception('无法获取更新信息（$lastError）');
  }

  static Future<Directory> getUpdateCacheDir() async {
    final cache = await getTemporaryDirectory();
    final dir = Directory(p.join(cache.path, 'updates'));
    if (!await dir.exists()) {
      await dir.create(recursive: true);
    }
    return dir;
  }

  /// Removes stale cached APKs / `.part` files after an upgrade succeeds.
  static Future<void> cleanupOldApks(String currentVersionName) async {
    try {
      final dir = await getUpdateCacheDir();
      if (!await dir.exists()) return;
      await for (final entity in dir.list()) {
        if (entity is! File) continue;
        final name = p.basename(entity.path);
        if (name.endsWith('.part')) {
          await entity.delete();
          continue;
        }
        if (name.endsWith('.apk')) {
          final match = RegExp(r'v(\d+\.\d+\.\d+)').firstMatch(name);
          if (match != null) {
            final fileVer = match.group(1)!;
            if (!isNewerVersion(
              localVersionName: currentVersionName,
              localVersionCode: 0,
              remoteVersionName: fileVer,
            )) {
              await entity.delete();
            }
          }
        }
      }
    } catch (_) {
      // Ignore cleanup errors
    }
  }

  static Future<bool> shouldRunDailyAutoCheck() async {
    final prefs = await SharedPreferences.getInstance();
    final lastMs = prefs.getInt(_prefLastAutoCheckMs) ?? 0;
    final elapsed = DateTime.now().millisecondsSinceEpoch - lastMs;
    return elapsed >= const Duration(hours: 20).inMilliseconds;
  }

  static Future<void> markAutoCheckedNow() async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setInt(
      _prefLastAutoCheckMs,
      DateTime.now().millisecondsSinceEpoch,
    );
  }

  static Future<String?> getSkippedVersion() async {
    final prefs = await SharedPreferences.getInstance();
    return prefs.getString(_prefSkippedVersion);
  }

  static Future<void> setSkippedVersion(String? versionName) async {
    final prefs = await SharedPreferences.getInstance();
    if (versionName == null || versionName.isEmpty) {
      await prefs.remove(_prefSkippedVersion);
    } else {
      await prefs.setString(_prefSkippedVersion, versionName);
    }
  }

  static Future<String> computeFileSha256(File file) async {
    final digest = await sha256.bind(file.openRead()).first;
    return digest.toString().toLowerCase();
  }

  static String formatBytes(int bytes) {
    if (bytes <= 0) return '0 MB';
    final mb = bytes / (1024 * 1024);
    if (mb >= 1) return '${mb.toStringAsFixed(1)} MB';
    return '${(bytes / 1024).toStringAsFixed(0)} KB';
  }
}

class AppUpdateNotifier extends StateNotifier<AppUpdateState> {
  AppUpdateNotifier() : super(const AppUpdateState()) {
    _init();
  }

  http.Client? _activeDownloadClient;
  bool _cancelRequested = false;

  Future<void> _init() async {
    final installed = await AppUpdateService.getInstalledVersion();
    if (!mounted) return;
    state = state.copyWith(installedVersion: installed);
    await AppUpdateService.cleanupOldApks(installed.versionName);
  }

  /// Checks for updates. When [silent] is true (daily auto-check on bookshelf),
  /// respects the 24h throttle and skipped version and stays quiet on network errors.
  /// Returns true if a newer update is available to prompt the user.
  Future<bool> checkForUpdates({bool silent = false}) async {
    if (state.phase == UpdatePhase.checking ||
        state.phase == UpdatePhase.downloading) {
      return false;
    }

    final installed = await AppUpdateService.getInstalledVersion();
    if (!mounted) return false;
    state = state.copyWith(installedVersion: installed, clearError: true);

    if (silent) {
      final shouldCheck = await AppUpdateService.shouldRunDailyAutoCheck();
      if (!shouldCheck) return false;
    } else {
      state = state.copyWith(phase: UpdatePhase.checking);
    }

    try {
      final manifest = await AppUpdateService.fetchLatestManifest();
      if (silent) {
        await AppUpdateService.markAutoCheckedNow();
      }
      if (!mounted) return false;

      final isNewer = AppUpdateService.isNewerVersion(
        localVersionName: installed.versionName,
        localVersionCode: installed.versionCode,
        remoteVersionName: manifest.versionName,
        remoteBuildNumber: manifest.buildNumber,
      );

      if (!isNewer) {
        state = state.copyWith(
          phase: silent ? UpdatePhase.idle : UpdatePhase.upToDate,
          manifest: manifest,
        );
        return false;
      }

      if (silent) {
        final skipped = await AppUpdateService.getSkippedVersion();
        if (skipped == manifest.versionName) {
          state = state.copyWith(phase: UpdatePhase.idle, manifest: manifest);
          return false;
        }
      }

      // Check if this exact APK is already downloaded & valid in cache
      final asset = manifest.pickAssetForAbis(installed.supportedAbis);
      if (asset != null) {
        final dir = await AppUpdateService.getUpdateCacheDir();
        final cached = File(p.join(dir.path, asset.fileName));
        if (await cached.exists()) {
          final valid = asset.sha256.isEmpty ||
              await AppUpdateService.computeFileSha256(cached) == asset.sha256;
          if (valid) {
            state = state.copyWith(
              phase: UpdatePhase.readyToInstall,
              manifest: manifest,
              downloadedApkPath: cached.path,
              receivedBytes: asset.sizeBytes,
              totalBytes: asset.sizeBytes,
            );
            return true;
          }
        }
      }

      state = state.copyWith(
        phase: UpdatePhase.available,
        manifest: manifest,
        clearDownloadedPath: true,
      );
      return true;
    } catch (e) {
      if (!mounted) return false;
      if (silent) {
        state = state.copyWith(phase: UpdatePhase.idle);
      } else {
        state = state.copyWith(
          phase: UpdatePhase.error,
          errorMessage: e.toString().replaceFirst('Exception: ', ''),
        );
      }
      return false;
    }
  }

  Future<void> skipCurrentUpdate() async {
    final ver = state.manifest?.versionName;
    if (ver != null) {
      await AppUpdateService.setSkippedVersion(ver);
    }
    state = state.copyWith(phase: UpdatePhase.idle, runInBackground: false);
  }

  void setRunInBackground(bool bg) {
    state = state.copyWith(runInBackground: bg);
  }

  void cancelDownload() {
    _cancelRequested = true;
    _activeDownloadClient?.close();
    _activeDownloadClient = null;
    if (state.phase == UpdatePhase.downloading) {
      state = state.copyWith(
        phase: UpdatePhase.available,
        receivedBytes: 0,
        speedBytesPerSec: 0,
        runInBackground: false,
      );
    }
  }

  /// Streams the APK from primary/mirror URLs into app cache, validates SHA-256,
  /// and automatically launches the Android overwrite installer.
  Future<void> startDownload({int startSourceIndex = 0}) async {
    final manifest = state.manifest;
    if (manifest == null) return;
    final asset = manifest.pickAssetForAbis(state.installedVersion.supportedAbis);
    if (asset == null || asset.urls.isEmpty) {
      state = state.copyWith(
        phase: UpdatePhase.error,
        errorMessage: '未找到适配当前设备的安装包',
      );
      return;
    }

    _cancelRequested = false;
    _activeDownloadClient?.close();

    final dir = await AppUpdateService.getUpdateCacheDir();
    final finalFile = File(p.join(dir.path, asset.fileName));
    final partFile = File('${finalFile.path}.part');

    Object? lastError;
    final urlCount = asset.urls.length;
    for (var attempt = 0; attempt < urlCount; attempt++) {
      if (_cancelRequested) return;
      final sourceIdx = (startSourceIndex + attempt) % urlCount;
      final url = asset.urls[sourceIdx];

      state = state.copyWith(
        phase: UpdatePhase.downloading,
        activeSourceIndex: sourceIdx,
        receivedBytes: 0,
        totalBytes: asset.sizeBytes,
        speedBytesPerSec: 0,
        clearError: true,
      );

      final client = http.Client();
      _activeDownloadClient = client;
      IOSink? sink;
      try {
        if (await partFile.exists()) await partFile.delete();
        final req = http.Request('GET', Uri.parse(url));
        final resp = await client.send(req).timeout(const Duration(seconds: 12));
        if (resp.statusCode != 200) {
          throw Exception('HTTP ${resp.statusCode}');
        }

        final contentLength = (resp.contentLength != null && resp.contentLength! > 0)
            ? resp.contentLength!
            : asset.sizeBytes;
        sink = partFile.openWrite();

        var received = 0;
        var lastTickBytes = 0;
        var lastTickMs = DateTime.now().millisecondsSinceEpoch;

        await for (final chunk in resp.stream.timeout(const Duration(seconds: 20))) {
          if (_cancelRequested) {
            await sink.close();
            if (await partFile.exists()) await partFile.delete();
            return;
          }
          sink.add(chunk);
          received += chunk.length;

          final nowMs = DateTime.now().millisecondsSinceEpoch;
          if (nowMs - lastTickMs >= 260 || received == contentLength) {
            final dtSec = ((nowMs - lastTickMs) / 1000.0).clamp(0.05, 60.0);
            final speed = (received - lastTickBytes) / dtSec;
            lastTickMs = nowMs;
            lastTickBytes = received;
            if (mounted) {
              state = state.copyWith(
                receivedBytes: received,
                totalBytes: contentLength,
                speedBytesPerSec: speed,
              );
            }
          }
        }

        await sink.flush();
        await sink.close();
        sink = null;
        client.close();
        _activeDownloadClient = null;

        if (!mounted || _cancelRequested) return;

        // Verify SHA-256 integrity
        state = state.copyWith(phase: UpdatePhase.verifying);
        if (asset.sha256.isNotEmpty) {
          final actualHash = await AppUpdateService.computeFileSha256(partFile);
          if (actualHash != asset.sha256) {
            await partFile.delete();
            throw Exception('安装包校验不通过，已切换线路重试');
          }
        }

        if (await finalFile.exists()) await finalFile.delete();
        await partFile.rename(finalFile.path);

        if (!mounted) return;
        state = state.copyWith(
          phase: UpdatePhase.readyToInstall,
          downloadedApkPath: finalFile.path,
          receivedBytes: contentLength,
          totalBytes: contentLength,
        );

        await installDownloadedApk();
        return;
      } catch (e) {
        try {
          await sink?.close();
        } catch (_) {}
        client.close();
        _activeDownloadClient = null;
        lastError = e;
        if (_cancelRequested) return;
      }
    }

    if (mounted) {
      state = state.copyWith(
        phase: UpdatePhase.error,
        errorMessage: '下载失败：$lastError',
      );
    }
  }

  /// Checks Android unknown-source install permission and launches native APK installer.
  Future<void> installDownloadedApk() async {
    final path = state.downloadedApkPath;
    if (path == null || !File(path).existsSync()) {
      state = state.copyWith(
        phase: UpdatePhase.available,
        errorMessage: '安装包文件不存在，请重新下载',
      );
      return;
    }

    final allowed = await AppUpdateService.canInstallPackages();
    if (!allowed) {
      state = state.copyWith(phase: UpdatePhase.permissionRequired);
      return;
    }

    try {
      await AppUpdateService.triggerNativeApkInstall(path);
      if (mounted) {
        state = state.copyWith(phase: UpdatePhase.readyToInstall);
      }
    } catch (e) {
      if (mounted) {
        state = state.copyWith(
          phase: UpdatePhase.error,
          errorMessage: '拉起安装器失败：$e',
        );
      }
    }
  }

  /// Called when the app returns to foreground after visiting Android install permission settings.
  Future<void> resumeAfterPermissionSettings() async {
    if (state.phase != UpdatePhase.permissionRequired) return;
    final allowed = await AppUpdateService.canInstallPackages();
    if (allowed) {
      await installDownloadedApk();
    }
  }
}

final appUpdateProvider =
    StateNotifierProvider<AppUpdateNotifier, AppUpdateState>((ref) {
  return AppUpdateNotifier();
});
