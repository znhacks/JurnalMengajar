import 'dart:async';
import 'package:flutter/foundation.dart' show ValueListenable;
import 'package:flutter/material.dart';
import 'package:flutter_screenutil/flutter_screenutil.dart';
import 'package:google_fonts/google_fonts.dart';
import '../core/router/app_router.dart';
import '../core/services/connectivity_service.dart';
import '../core/services/sync_queue_service.dart';
import 'app_dialog_actions.dart';
import 'offline_outbox_modal.dart';

/// Pembungkus global yang memantau status koneksi internet,
/// menampilkan label/banner peringatan offline, serta dialog peringatan.
class OfflineIndicatorWrapper extends StatefulWidget {
  final Widget child;

  /// Sumber lokasi route aktif. Default mengikuti [AppRouter.currentLocation].
  /// Dialog "Koneksi Terputus" hanya ditampilkan pada route [journalFormRoute].
  final ValueListenable<String>? routeListenable;

  static const String journalFormRoute = '/guru/journal-form';

  const OfflineIndicatorWrapper({
    super.key,
    required this.child,
    this.routeListenable,
  });

  @visibleForTesting
  static void resetDialogCooldownForTest() {
    _OfflineIndicatorWrapperState._lastDialogShownAt = null;
    _OfflineIndicatorWrapperState._isDialogOpen = false;
  }

  @override
  State<OfflineIndicatorWrapper> createState() =>
      _OfflineIndicatorWrapperState();
}

class _OfflineIndicatorWrapperState extends State<OfflineIndicatorWrapper> {
  static const Duration _dialogDebounce = Duration(seconds: 6);
  static const Duration _dialogCooldown = Duration(minutes: 3);
  static bool _isDialogOpen = false;
  static DateTime? _lastDialogShownAt;
  final ConnectivityService _connectivity = ConnectivityService.instance;
  bool _dialogShownForCurrentOfflineSession = false;
  Timer? _offlineDialogTimer;

  ValueListenable<String> get _routeListenable =>
      widget.routeListenable ?? AppRouter.currentLocation;

  bool get _isOnJournalForm =>
      _routeListenable.value == OfflineIndicatorWrapper.journalFormRoute;

  @override
  void initState() {
    super.initState();
    _connectivity.addListener(_handleConnectivityChange);
    _routeListenable.addListener(_handleRouteChange);
    SyncQueueService.instance.addListener(_handleSyncQueueChange);
  }

  @override
  void dispose() {
    _offlineDialogTimer?.cancel();
    _connectivity.removeListener(_handleConnectivityChange);
    _routeListenable.removeListener(_handleRouteChange);
    SyncQueueService.instance.removeListener(_handleSyncQueueChange);
    super.dispose();
  }

  void _handleSyncQueueChange() {
    if (mounted) setState(() {});
  }

  void _handleRouteChange() {
    if (!mounted) return;
    if (_connectivity.isOffline) {
      _handleConnectivityChange();
    }
  }

  void _handleConnectivityChange() {
    if (!mounted) return;

    if (_connectivity.isOffline) {
      final inCooldown = _lastDialogShownAt != null &&
          DateTime.now().difference(_lastDialogShownAt!) < _dialogCooldown;
      if (!_dialogShownForCurrentOfflineSession &&
          !_isDialogOpen &&
          !inCooldown &&
          (_offlineDialogTimer == null || !_offlineDialogTimer!.isActive)) {
        _offlineDialogTimer = Timer(_dialogDebounce, () {
          if (!mounted || !_connectivity.isOffline || _isDialogOpen) return;
          if (!_isOnJournalForm) return;
          _dialogShownForCurrentOfflineSession = true;
          _lastDialogShownAt = DateTime.now();
          _showOfflineDialog();
        });
      }
    } else {
      _offlineDialogTimer?.cancel();
      _offlineDialogTimer = null;
      _dialogShownForCurrentOfflineSession = false;
      final repo = SyncQueueService.instance.registeredRepository;
      if (repo != null && SyncQueueService.instance.hasPendingItems) {
        SyncQueueService.instance.processQueue(repo);
      }
    }
  }

  void _showOfflineDialog() {
    if (!mounted || _isDialogOpen || !_isOnJournalForm) return;
    final dialogContext = AppRouter.rootNavigatorKey.currentContext ?? context;

    _isDialogOpen = true;
    showDialog<void>(
      context: dialogContext,
      barrierDismissible: true,
      builder: (ctx) {
        final isDark = Theme.of(ctx).brightness == Brightness.dark;
        return AlertDialog(
          constraints: const BoxConstraints(maxWidth: 400),
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(16.r),
          ),
          backgroundColor: isDark ? const Color(0xFF1E293B) : Colors.white,
          titlePadding: EdgeInsets.fromLTRB(20.w, 20.h, 20.w, 8.h),
          contentPadding: EdgeInsets.symmetric(horizontal: 20.w, vertical: 8.h),
          actionsPadding: EdgeInsets.zero,
          title: Row(
            children: [
              Container(
                padding: EdgeInsets.all(8.r),
                decoration: BoxDecoration(
                  color: const Color(0xFFD97706).withValues(alpha: 0.12),
                  shape: BoxShape.circle,
                ),
                child: const Icon(
                  Icons.wifi_off_rounded,
                  color: Color(0xFFD97706),
                  size: 20,
                ),
              ),
              SizedBox(width: 10.w),
              Expanded(
                child: Text(
                  'Koneksi Terputus',
                  style: GoogleFonts.hankenGrotesk(
                    fontSize: 16.sp,
                    fontWeight: FontWeight.w700,
                  ),
                ),
              ),
            ],
          ),
          content: Text(
            'Perangkat Anda saat ini tidak terhubung ke internet. Jurnal yang Anda isi tetap tersimpan di perangkat dan disinkronkan otomatis saat online kembali.',
            style: GoogleFonts.hankenGrotesk(
              fontSize: 13.sp,
              color: isDark ? const Color(0xFF94A3B8) : const Color(0xFF64748B),
              height: 1.4,
            ),
          ),
          actions: [
            AppDialogActions(
              isVertical: true,
              confirmText: 'Coba Lagi',
              cancelText: 'Mengerti',
              onCancel: () => Navigator.of(ctx).pop(),
              onConfirm: () async {
                Navigator.of(ctx).pop();
                final online = await _connectivity.checkConnectivity();
                if (online) {
                  final repo = SyncQueueService.instance.registeredRepository;
                  if (repo != null &&
                      SyncQueueService.instance.hasPendingItems) {
                    SyncQueueService.instance.processQueue(repo);
                  }
                } else if (mounted) {
                  ScaffoldMessenger.of(context).showSnackBar(
                    SnackBar(
                      content: Text(
                        'Belum terhubung ke internet. Silakan periksa koneksi Anda.',
                        style: GoogleFonts.hankenGrotesk(fontSize: 12.5.sp),
                      ),
                      duration: const Duration(seconds: 2),
                    ),
                  );
                }
              },
            ),
          ],
        );
      },
    ).whenComplete(() => _isDialogOpen = false);
  }

  @override
  Widget build(BuildContext context) {
    return AnimatedBuilder(
      animation: _connectivity,
      builder: (context, _) {
        final isOffline = _connectivity.isOffline;
        final justReconnected = _connectivity.justReconnected;
        final showBanner = isOffline || justReconnected;

        return Column(
          children: [
            if (showBanner) _buildBanner(isOffline: isOffline),
            Expanded(child: widget.child),
          ],
        );
      },
    );
  }

  void _openOutboxModal() {
    OfflineOutboxModal.show();
  }

  Widget _buildBanner({required bool isOffline}) {
    final isDark = Theme.of(context).brightness == Brightness.dark;

    final bgColor = isOffline
        ? (isDark ? const Color(0xFF451A03) : const Color(0xFFFFFBEB))
        : (isDark ? const Color(0xFF064E3B) : const Color(0xFFECFDF5));

    final borderColor = isOffline
        ? (isDark ? const Color(0xFF78350F) : const Color(0xFFFDE68A))
        : (isDark ? const Color(0xFF047857) : const Color(0xFFA7F3D0));

    final iconColor = isOffline
        ? const Color(0xFFD97706)
        : const Color(0xFF10B981);

    final textColor = isOffline
        ? (isDark ? const Color(0xFFFDE68A) : const Color(0xFF92400E))
        : (isDark ? const Color(0xFFA7F3D0) : const Color(0xFF065F46));

    final syncQueue = SyncQueueService.instance;
    final queueCount = syncQueue.queueCount;

    final text = isOffline
        ? (queueCount > 0
              ? 'Offline • $queueCount jurnal menunggu sinkronisasi'
              : 'Mode Offline • Aplikasi mungkin tidak berjalan optimal')
        : (syncQueue.isSyncing
              ? 'Menyinkronkan data...'
              : 'Koneksi Pulih • Anda kembali online');

    final icon = isOffline ? Icons.wifi_off_rounded : Icons.wifi_rounded;

    return Material(
      color: bgColor,
      child: Container(
        width: double.infinity,
        decoration: BoxDecoration(
          border: Border(bottom: BorderSide(color: borderColor, width: 1)),
        ),
        padding: EdgeInsets.symmetric(horizontal: 16.w, vertical: 6.h),
        child: SafeArea(
          bottom: false,
          child: Row(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              Icon(icon, size: 15.sp, color: iconColor),
              SizedBox(width: 8.w),
              Flexible(
                child: GestureDetector(
                  onTap: queueCount > 0 ? _openOutboxModal : null,
                  behavior: HitTestBehavior.opaque,
                  child: Text(
                    text,
                    style: GoogleFonts.hankenGrotesk(
                      fontSize: 12.sp,
                      fontWeight: FontWeight.w600,
                      color: textColor,
                    ),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                  ),
                ),
              ),
              if (queueCount > 0) ...[
                SizedBox(width: 8.w),
                InkWell(
                  onTap: _openOutboxModal,
                  borderRadius: BorderRadius.circular(6.r),
                  child: Container(
                    padding: EdgeInsets.symmetric(horizontal: 8.w, vertical: 3.h),
                    decoration: BoxDecoration(
                      color: textColor.withValues(alpha: 0.12),
                      borderRadius: BorderRadius.circular(6.r),
                    ),
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Icon(Icons.visibility_outlined, size: 12.sp, color: textColor),
                        SizedBox(width: 4.w),
                        Text(
                          'Lihat',
                          style: GoogleFonts.hankenGrotesk(
                            fontSize: 11.5.sp,
                            fontWeight: FontWeight.w700,
                            color: textColor,
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              ],
              if (isOffline) ...[
                SizedBox(width: 8.w),
                InkWell(
                  onTap: () async {
                    final online = await _connectivity.checkConnectivity();
                    if (online) {
                      final repo =
                          SyncQueueService.instance.registeredRepository;
                      if (repo != null &&
                          SyncQueueService.instance.hasPendingItems) {
                        SyncQueueService.instance.processQueue(repo);
                      }
                    }
                  },
                  borderRadius: BorderRadius.circular(6.r),
                  child: Container(
                    padding: EdgeInsets.symmetric(
                      horizontal: 8.w,
                      vertical: 3.h,
                    ),
                    decoration: BoxDecoration(
                      color: textColor.withValues(alpha: 0.12),
                      borderRadius: BorderRadius.circular(6.r),
                    ),
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Icon(
                          Icons.refresh_rounded,
                          size: 12.sp,
                          color: textColor,
                        ),
                        SizedBox(width: 4.w),
                        Text(
                          'Coba Lagi',
                          style: GoogleFonts.hankenGrotesk(
                            fontSize: 11.5.sp,
                            fontWeight: FontWeight.w700,
                            color: textColor,
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              ],
            ],
          ),
        ),
      ),
    );
  }
}
