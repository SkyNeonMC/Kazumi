import 'package:dio/dio.dart';

/// Why a source failed to return a search result.
///
/// [PluginSearchStatus.error] collapses every failure into one bucket, which
/// tells the user nothing actionable. Classifying the underlying exception lets
/// the source sheet explain whether the site is slow, refusing the client, or
/// simply changed its markup.
enum SourceFailureKind {
  /// The request did not answer before the client-side timeout.
  timeout,

  /// The site answered with an auth/throttle status (401/403/429/503).
  blocked,

  /// The site answered 404/410 for the search URL.
  notFound,

  /// The page loaded but no result survived the rule's selectors.
  parseEmpty,

  /// Socket-level failure: DNS, TLS, refused connection.
  network,

  /// Anything else.
  unknown,
}

extension SourceFailureKindLabel on SourceFailureKind {
  String get label => switch (this) {
        SourceFailureKind.timeout => '超时',
        SourceFailureKind.blocked => '被拒绝',
        SourceFailureKind.notFound => '页面不存在',
        SourceFailureKind.parseEmpty => '无匹配',
        SourceFailureKind.network => '网络错误',
        SourceFailureKind.unknown => '失败',
      };
}

/// Health of a single source for the current search.
class SourceSearchMetrics {
  const SourceSearchMetrics({
    required this.elapsedMs,
    this.failureKind,
  });

  /// Wall-clock time the search round trip took, in milliseconds.
  final int elapsedMs;

  /// Null when the source answered, set when it failed.
  final SourceFailureKind? failureKind;

  bool get isHealthy => failureKind == null;

  /// `238ms` or `1.4s`.
  String get latencyLabel => elapsedMs < 1000
      ? '${elapsedMs}ms'
      : '${(elapsedMs / 1000).toStringAsFixed(1)}s';
}

/// Maps a search exception to a [SourceFailureKind].
///
/// [SearchErrorException] carries the originating exception in its `cause`;
/// when it is missing the failure came from parsing, not from the transport.
SourceFailureKind classifySearchFailure(Object? cause) {
  if (cause == null) return SourceFailureKind.parseEmpty;
  if (cause is! DioException) return SourceFailureKind.unknown;
  switch (cause.type) {
    case DioExceptionType.connectionTimeout:
    case DioExceptionType.sendTimeout:
    case DioExceptionType.receiveTimeout:
      return SourceFailureKind.timeout;
    case DioExceptionType.badResponse:
      final status = cause.response?.statusCode ?? 0;
      if (status == 401 || status == 403 || status == 429 || status == 503) {
        return SourceFailureKind.blocked;
      }
      if (status == 404 || status == 410) {
        return SourceFailureKind.notFound;
      }
      return SourceFailureKind.unknown;
    case DioExceptionType.connectionError:
      return SourceFailureKind.network;
    default:
      return SourceFailureKind.unknown;
  }
}

/// Process-wide store for the latest metrics of every source.
///
/// Deliberately not a MobX store: [InfoController]'s generated mixin would have
/// to be regenerated for a new observable, while the source sheet already
/// rebuilds when [InfoController.pluginSearchStatus] changes. Metrics are
/// written just before the status flips, so a rebuild always observes them.
class SourceMetricsStore {
  SourceMetricsStore._();

  static final SourceMetricsStore instance = SourceMetricsStore._();

  final Map<String, SourceSearchMetrics> _metrics = {};

  SourceSearchMetrics? of(String pluginName) => _metrics[pluginName];

  void record(String pluginName, SourceSearchMetrics metrics) {
    _metrics[pluginName] = metrics;
  }

  void remove(String pluginName) {
    _metrics.remove(pluginName);
  }

  void clear() {
    _metrics.clear();
  }
}