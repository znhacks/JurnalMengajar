import 'dart:async';
import 'dart:io';
import 'package:flutter/foundation.dart';
import '../services/connectivity_service.dart';

/// Helper utilitas untuk memastikan request jaringan tidak menggantung tanpa batas
/// saat sinyal internet lemah atau terputus-putus.
class NetworkResilience {
  /// Default timeout untuk request query Supabase agar tidak membuat UI loading selamanya (7 detik agar toleran terhadap sinyal lambat)
  static const Duration defaultQueryTimeout = Duration(seconds: 7);

  /// Default timeout untuk request write/mutasi (insert, update, delete)
  static const Duration defaultMutationTimeout = Duration(seconds: 18);

  /// Pesan ramah saat server / database sedang down (5xx / Bad Gateway)
  static const String serverDownMessage =
      'Server sedang down atau dalam perbaikan. Silakan coba lagi beberapa saat lagi.';

  /// Mendeteksi error akibat server backend/proxy sedang down (502, 503, 504, dll.)
  static bool isServerDownError(Object e) {
    final errStr = e.toString().toLowerCase();
    return errStr.contains('502') ||
        errStr.contains('503') ||
        errStr.contains('504') ||
        errStr.contains('520') ||
        errStr.contains('521') ||
        errStr.contains('522') ||
        errStr.contains('523') ||
        errStr.contains('524') ||
        errStr.contains('bad gateway') ||
        errStr.contains('service unavailable') ||
        errStr.contains('gateway timeout') ||
        errStr.contains('internal server error') ||
        errStr.contains('<!doctype html') ||
        errStr.contains('<html');
  }

  /// Eksekusi [networkTask] dengan batasan [timeout].
  /// Jika terjadi Timeout atau SocketException (sinyal sangat lemah/hilang),
  /// panggil [fallback] jika tersedia alih-alih melempar exception yang merusak UI.
  static Future<T> execute<T>({
    required Future<T> Function() networkTask,
    FutureOr<T> Function()? fallback,
    Duration timeout = defaultQueryTimeout,
    String operationName = 'NetworkOperation',
  }) async {
    if (ConnectivityService.instance.isOffline && fallback != null) {
      try {
        return await fallback();
      } catch (fallbackError) {
        debugPrint('[NetworkResilience] Fallback error while offline in $operationName: $fallbackError');
      }
    }

    try {
      final result = await networkTask().timeout(
        timeout,
        onTimeout: () {
          debugPrint('[NetworkResilience] TIMEOUT ($timeout) reached for $operationName (Weak Internet Signal)');
          throw TimeoutException('Koneksi internet sangat lambat atau tidak stabil.', timeout);
        },
      );
      ConnectivityService.instance.reportOnline();
      return result;
    } catch (e) {
      final errStr = e.toString().toLowerCase();
      final isSlowTimeout = e is TimeoutException ||
          errStr.contains('timeoutexception') ||
          errStr.contains('timed out') ||
          errStr.contains('koneksi internet sangat lambat');

      final isHardNetworkIssue = e is SocketException ||
          errStr.contains('socketexception') ||
          errStr.contains('failed to connect') ||
          errStr.contains('connection refused') ||
          errStr.contains('network is unreachable') ||
          errStr.contains('clientexception') ||
          errStr.contains('failed host lookup') ||
          errStr.contains('handshake') ||
          errStr.contains('connection reset') ||
          errStr.contains('connection closed') ||
          isServerDownError(e);

      if (isHardNetworkIssue) {
        // Kegagalan koneksi keras (putus jaringan / DNS gagal / server down)
        ConnectivityService.instance.reportOffline();
        debugPrint('[NetworkResilience] Hard network / offline detected in $operationName: $e');
      } else if (isSlowTimeout) {
        // Timeout tunggal menandakan sinyal lambat, jangan langsung flip status ke offline
        // agar UI tidak berkedip Mode Offline <-> Koneksi Pulih; biarkan fallback cache berjalan.
        debugPrint('[NetworkResilience] Slow connection timeout in $operationName: $e');
      }

      if (isHardNetworkIssue || isSlowTimeout) {
        if (fallback != null) {
          debugPrint('[NetworkResilience] Using local cached fallback for $operationName');
          try {
            return await fallback();
          } catch (fallbackError) {
            debugPrint('[NetworkResilience] Fallback also encountered error: $fallbackError');
          }
        }
      }

      // Jika bukan issue jaringan atau fallback tidak tersedia, teruskan exception
      rethrow;
    }
  }
}
