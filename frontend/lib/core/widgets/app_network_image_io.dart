import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:ui' as ui;

import 'package:crypto/crypto.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/painting.dart';
import 'package:path_provider/path_provider.dart';

/// The provider for a remote image on Android, iOS and desktop: [DiskCachedNetworkImage] for
/// http(s) addresses, a plain [NetworkImage] otherwise or when the disk cache is off.
ImageProvider<Object> appNetworkImage(String url) {
  final uri = Uri.tryParse(url);
  if (!AppImageDiskCache.instance.enabled ||
      uri == null ||
      (uri.scheme != 'https' && uri.scheme != 'http')) {
    return NetworkImage(url);
  }
  return DiskCachedNetworkImage(url);
}

/// A small file cache for remote images (APP-04).
///
/// Media addresses never change their content (every upload gets a new, random name, see
/// `docs/IMAGE_STORAGE.md`), so a cached file is used without asking the server again. Files live
/// in the app's temporary directory, which the system may clear; the cache keeps itself under
/// [maxBytes] by deleting the oldest files.
class AppImageDiskCache {
  AppImageDiskCache({
    required Future<Directory> Function() baseDirectory,
    this.enabled = true,
    this.maxBytes = 100 * 1024 * 1024,
    this.trimToBytes = 80 * 1024 * 1024,
  }) : _baseDirectory = baseDirectory;

  static AppImageDiskCache _instance = AppImageDiskCache(
    baseDirectory: getTemporaryDirectory,
    // Widget tests cannot wait for real file and platform-channel work, so they keep the
    // plain network image (and its error path) unless a test installs its own cache.
    enabled: !Platform.environment.containsKey('FLUTTER_TEST'),
  );

  static AppImageDiskCache get instance => _instance;

  @visibleForTesting
  static set instance(AppImageDiskCache value) => _instance = value;

  final Future<Directory> Function() _baseDirectory;
  final bool enabled;
  final int maxBytes;
  final int trimToBytes;

  Future<Directory?>? _directory;
  int _writtenSinceTrim = 0;

  Future<Directory?> _open() async {
    try {
      final base = await _baseDirectory();
      final directory =
          Directory('${base.path}${Platform.pathSeparator}app_images');
      await directory.create(recursive: true);
      unawaited(trim());
      return directory;
    } catch (_) {
      // No usable directory: images still load from the network.
      return null;
    }
  }

  Future<Directory?> get directory => _directory ??= _open();

  /// The cache file for [url], or null when there is no cache directory.
  Future<File?> fileFor(String url) async {
    final dir = await directory;
    if (dir == null) return null;
    final name = sha1.convert(utf8.encode(url)).toString();
    return File('${dir.path}${Platform.pathSeparator}$name');
  }

  /// The cached bytes for [url], or null.
  Future<Uint8List?> read(String url) async {
    final file = await fileFor(url);
    if (file == null) return null;
    try {
      final bytes = await file.readAsBytes();
      return bytes.isEmpty ? null : bytes;
    } on FileSystemException {
      return null;
    }
  }

  /// Saves [bytes] for [url]. Writes a temporary file first, so a reader never sees half a file.
  Future<void> write(String url, Uint8List bytes) async {
    final file = await fileFor(url);
    if (file == null) return;
    try {
      final partial = File('${file.path}.part');
      await partial.writeAsBytes(bytes, flush: true);
      await partial.rename(file.path);
      _writtenSinceTrim += bytes.length;
      if (_writtenSinceTrim > maxBytes - trimToBytes) {
        _writtenSinceTrim = 0;
        unawaited(trim());
      }
    } on FileSystemException {
      // A full or read-only disk only costs the cache.
    }
  }

  /// Forgets [url], for example after its file could not be decoded.
  Future<void> remove(String url) async {
    final file = await fileFor(url);
    if (file == null) return;
    try {
      await file.delete();
    } on FileSystemException {
      // Already gone.
    }
  }

  Future<void> _trimming = Future<void>.value();

  /// Deletes the oldest files once the cache is over [maxBytes], down to [trimToBytes]. Calls
  /// run one after another, so two passes never count the same file twice.
  Future<void> trim() => _trimming = _trimming.then((_) => _trimOnce());

  Future<void> _trimOnce() async {
    final dir = await directory;
    if (dir == null) return;
    try {
      final files = <(File, FileStat)>[];
      var total = 0;
      await for (final entity in dir.list(followLinks: false)) {
        if (entity is! File) continue;
        final stat = await entity.stat();
        files.add((entity, stat));
        total += stat.size;
      }
      if (total <= maxBytes) return;
      files.sort((a, b) => a.$2.modified.compareTo(b.$2.modified));
      for (final (file, stat) in files) {
        if (total <= trimToBytes) break;
        try {
          await file.delete();
          total -= stat.size;
        } on FileSystemException {
          // In use or already gone; try the next one.
        }
      }
    } on FileSystemException {
      // The directory went away (the system cleared it); nothing to trim.
    }
  }
}

/// A [NetworkImage] that keeps the downloaded bytes in [AppImageDiskCache], so a cold start does
/// not download the Feed and Forum images again.
@immutable
class DiskCachedNetworkImage extends ImageProvider<DiskCachedNetworkImage> {
  const DiskCachedNetworkImage(this.url, {this.scale = 1.0});

  final String url;
  final double scale;

  static final HttpClient _sharedHttpClient = HttpClient()
    ..autoUncompress = false;

  static HttpClient get _httpClient {
    HttpClient? client;
    assert(() {
      if (debugNetworkImageHttpClientProvider != null) {
        client = debugNetworkImageHttpClientProvider!();
      }
      return true;
    }());
    return client ?? _sharedHttpClient;
  }

  @override
  Future<DiskCachedNetworkImage> obtainKey(ImageConfiguration configuration) {
    return SynchronousFuture<DiskCachedNetworkImage>(this);
  }

  @override
  ImageStreamCompleter loadImage(
    DiskCachedNetworkImage key,
    ImageDecoderCallback decode,
  ) {
    final chunkEvents = StreamController<ImageChunkEvent>();
    return MultiFrameImageStreamCompleter(
      codec: _load(key, decode, chunkEvents),
      chunkEvents: chunkEvents.stream,
      scale: key.scale,
      debugLabel: key.url,
      informationCollector: () => <DiagnosticsNode>[
        DiagnosticsProperty<ImageProvider>('Image provider', this),
        DiagnosticsProperty<DiskCachedNetworkImage>('Image key', key),
      ],
    );
  }

  Future<ui.Codec> _load(
    DiskCachedNetworkImage key,
    ImageDecoderCallback decode,
    StreamController<ImageChunkEvent> chunkEvents,
  ) async {
    final cache = AppImageDiskCache.instance;
    try {
      final cached = await cache.read(key.url);
      if (cached != null) {
        try {
          return await decode(await ui.ImmutableBuffer.fromUint8List(cached));
        } catch (_) {
          // A damaged file: forget it and download again.
          await cache.remove(key.url);
        }
      }
      final bytes = await _download(key.url, chunkEvents);
      final codec = await decode(await ui.ImmutableBuffer.fromUint8List(bytes));
      unawaited(cache.write(key.url, bytes));
      return codec;
    } catch (_) {
      // Like NetworkImage: a failed load is not kept, so the next build can try again.
      scheduleMicrotask(() {
        PaintingBinding.instance.imageCache.evict(key);
      });
      rethrow;
    } finally {
      unawaited(chunkEvents.close());
    }
  }

  static Future<Uint8List> _download(
    String url,
    StreamController<ImageChunkEvent> chunkEvents,
  ) async {
    final uri = Uri.base.resolve(url);
    final request = await _httpClient.getUrl(uri);
    final response = await request.close();
    if (response.statusCode != HttpStatus.ok) {
      await response.drain<List<int>>(<int>[]);
      throw NetworkImageLoadException(
        statusCode: response.statusCode,
        uri: uri,
      );
    }
    final bytes = await consolidateHttpClientResponseBytes(
      response,
      onBytesReceived: (cumulative, total) {
        chunkEvents.add(ImageChunkEvent(
          cumulativeBytesLoaded: cumulative,
          expectedTotalBytes: total,
        ));
      },
    );
    if (bytes.lengthInBytes == 0) {
      throw Exception('The image at $uri is empty.');
    }
    return bytes;
  }

  @override
  bool operator ==(Object other) {
    if (other.runtimeType != runtimeType) return false;
    return other is DiskCachedNetworkImage &&
        other.url == url &&
        other.scale == scale;
  }

  @override
  int get hashCode => Object.hash(url, scale);

  @override
  String toString() =>
      '${objectRuntimeType(this, 'DiskCachedNetworkImage')}("$url", scale: ${scale.toStringAsFixed(1)})';
}
