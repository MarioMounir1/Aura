part of 'meals_dashboard_screen.dart';

/// Full-screen-ish camera overlay that reads barcodes via mobile_scanner.
/// Pops immediately on first detection, returning the scanned barcode string.
class _BarcodeScannerOverlay extends StatefulWidget {
  final void Function(String barcode) onDetected;
  final VoidCallback onCancel;

  const _BarcodeScannerOverlay({
    required this.onDetected,
    required this.onCancel,
  });

  @override
  State<_BarcodeScannerOverlay> createState() => _BarcodeScannerOverlayState();
}

class _BarcodeScannerOverlayState extends State<_BarcodeScannerOverlay>
    with WidgetsBindingObserver, TickerProviderStateMixin {
  late final MobileScannerController _controller;
  late final AnimationController _laserController;
  late final AnimationController _pulseController;
  late final Animation<double> _pulseAnim;
  bool _detected = false;
  bool _permissionDenied = false;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _controller = MobileScannerController(
      detectionSpeed: DetectionSpeed.noDuplicates,
      facing: CameraFacing.back,
      returnImage: false,
    );
    _laserController = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 2200),
    )..repeat(reverse: true);
    _pulseController = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 1000),
    )..repeat(reverse: true);
    _pulseAnim = Tween<double>(begin: 0.5, end: 1.0).animate(
      CurvedAnimation(parent: _pulseController, curve: Curves.easeInOut),
    );
    _checkInitialPermission();
  }

  Future<void> _checkInitialPermission() async {
    final status = await Permission.camera.status;
    if (status.isPermanentlyDenied) {
      if (mounted) {
        setState(() => _permissionDenied = true);
      }
    }
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) {
      Permission.camera.status.then((status) {
        if (status.isGranted && mounted) {
          setState(() => _permissionDenied = false);
          _controller.start();
        }
      });
    } else if (state == AppLifecycleState.inactive ||
        state == AppLifecycleState.paused) {
      _controller.stop();
    }
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _laserController.dispose();
    _pulseController.dispose();
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final theme = context.auraTheme;

    return Container(
      height: MediaQuery.of(context).size.height * 0.80,
      decoration: BoxDecoration(
        color: theme.card,
        borderRadius: const BorderRadius.vertical(top: Radius.circular(28)),
        boxShadow: [
          BoxShadow(
            color: Colors.black.withValues(alpha: 0.08),
            blurRadius: 24,
            offset: const Offset(0, -4),
          ),
        ],
      ),
      child: Column(
        children: [
          // Handle bar
          const SizedBox(height: 12),
          Container(
            width: 40,
            height: 4,
            decoration: BoxDecoration(
              color: theme.borderMid,
              borderRadius: BorderRadius.circular(2),
            ),
          ),
          const SizedBox(height: 14),
          // Header
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 18),
            child: Row(
              children: [
                Container(
                  padding: const EdgeInsets.all(10),
                  decoration: BoxDecoration(
                    color: theme.primary.withValues(alpha: 0.12),
                    borderRadius: BorderRadius.circular(12),
                  ),
                  child: Icon(
                    Icons.qr_code_scanner_rounded,
                    color: theme.primary,
                    size: 20,
                  ),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        'Scan Barcode',
                        style: GoogleFonts.sora(
                          fontSize: 18,
                          fontWeight: FontWeight.bold,
                          color: theme.textPrimary,
                        ),
                      ),
                      Text(
                        'Point camera at product barcode',
                        style: GoogleFonts.inter(
                          fontSize: 12,
                          color: theme.textSecondary,
                        ),
                      ),
                    ],
                  ),
                ),
                IconButton(
                  tooltip: 'Flashlight',
                  icon: Icon(Icons.flash_on_rounded,
                      color: theme.primary, size: 20),
                  onPressed: () => _controller.toggleTorch(),
                ),
                IconButton(
                  tooltip: 'Switch Camera',
                  icon: Icon(Icons.cameraswitch_outlined,
                      color: theme.textSecondary, size: 20),
                  onPressed: () => _controller.switchCamera(),
                ),
                IconButton(
                  icon: Icon(Icons.close_rounded, color: theme.textSecondary),
                  onPressed: widget.onCancel,
                ),
              ],
            ),
          ),
          const SizedBox(height: 12),
          // Camera view
          Expanded(
            child: Padding(
              padding: const EdgeInsets.fromLTRB(18, 0, 18, 20),
              child: ClipRRect(
                borderRadius: BorderRadius.circular(24),
                child: Container(
                  decoration: BoxDecoration(
                    borderRadius: BorderRadius.circular(24),
                    border: Border.all(color: theme.borderMid, width: 1),
                  ),
                  child: _permissionDenied
                      ? Container(
                          color: theme.surface,
                          child: Center(
                            child: Padding(
                              padding: const EdgeInsets.all(24),
                              child: Column(
                                mainAxisSize: MainAxisSize.min,
                                children: [
                                  Icon(Icons.camera_alt_outlined,
                                      color: theme.primary, size: 48),
                                  const SizedBox(height: 14),
                                  Text(
                                    'Camera Access Needed',
                                    style: GoogleFonts.sora(
                                      fontSize: 16,
                                      fontWeight: FontWeight.bold,
                                      color: theme.textPrimary,
                                    ),
                                  ),
                                  const SizedBox(height: 6),
                                  Text(
                                    'Please enable camera permission in app settings to scan barcodes.',
                                    textAlign: TextAlign.center,
                                    style: GoogleFonts.inter(
                                        fontSize: 12,
                                        color: theme.textSecondary),
                                  ),
                                  const SizedBox(height: 16),
                                  PressScale(
                                      scale: 0.97,
                                      child: ElevatedButton.icon(
                                        onPressed: openAppSettings,
                                        icon: const Icon(Icons.settings,
                                            size: 18),
                                        label: const Text('Open App Settings'),
                                        style: ElevatedButton.styleFrom(
                                          backgroundColor: theme.primary,
                                          foregroundColor: context.auraTheme.onPrimary,
                                          shape: RoundedRectangleBorder(
                                              borderRadius:
                                                  BorderRadius.circular(12)),
                                        ),
                                      )),
                                ],
                              ),
                            ),
                          ),
                        )
                      : Stack(
                          children: [
                            MobileScanner(
                              controller: _controller,
                              errorBuilder: (context, error) {
                                final isPerm = error.errorCode ==
                                    MobileScannerErrorCode.permissionDenied;
                                return Container(
                                  color: theme.surface,
                                  child: Center(
                                    child: Padding(
                                      padding: const EdgeInsets.all(24),
                                      child: Column(
                                        mainAxisSize: MainAxisSize.min,
                                        children: [
                                          Icon(
                                            isPerm
                                                ? Icons.camera_alt_outlined
                                                : Icons.videocam_outlined,
                                            color: theme.primary,
                                            size: 48,
                                          ),
                                          const SizedBox(height: 14),
                                          Text(
                                            isPerm
                                                ? 'Camera Access Needed'
                                                : 'Camera Ready',
                                            style: GoogleFonts.sora(
                                              fontSize: 16,
                                              fontWeight: FontWeight.bold,
                                              color: theme.textPrimary,
                                            ),
                                          ),
                                          const SizedBox(height: 6),
                                          Text(
                                            isPerm
                                                ? 'Please enable camera permission in settings to scan barcodes.'
                                                : 'Tap restart to initialize the camera preview.',
                                            textAlign: TextAlign.center,
                                            style: GoogleFonts.inter(
                                                fontSize: 12,
                                                color: theme.textSecondary),
                                          ),
                                          const SizedBox(height: 16),
                                          PressScale(
                                              scale: 0.97,
                                              child: ElevatedButton.icon(
                                                onPressed: () async {
                                                  if (isPerm) {
                                                    await openAppSettings();
                                                  } else {
                                                    await _controller.start();
                                                  }
                                                },
                                                icon: Icon(
                                                    isPerm
                                                        ? Icons.settings
                                                        : Icons.refresh_rounded,
                                                    size: 18),
                                                label: Text(isPerm
                                                    ? 'Open App Settings'
                                                    : 'Restart Camera'),
                                                style: ElevatedButton.styleFrom(
                                                  backgroundColor:
                                                      theme.primary,
                                                  foregroundColor: Colors.white,
                                                  shape: RoundedRectangleBorder(
                                                      borderRadius:
                                                          BorderRadius.circular(
                                                              12)),
                                                ),
                                              )),
                                        ],
                                      ),
                                    ),
                                  ),
                                );
                              },
                              onDetect: (capture) {
                                if (_detected) return;
                                for (final barcode in capture.barcodes) {
                                  final rawValue =
                                      barcode.rawValue ?? barcode.displayValue;
                                  if (rawValue != null &&
                                      rawValue.trim().isNotEmpty) {
                                    _detected = true;
                                    widget.onDetected(rawValue.trim());
                                    break;
                                  }
                                }
                              },
                            ),

                            // Viewfinder Corner Brackets (matching Camera Scanner)
                            Positioned.fill(
                              child: CustomPaint(
                                painter: _ScannerReticlePainter(
                                  color: Colors.white.withValues(alpha: 0.8),
                                  cornerLength: 20,
                                  strokeWidth: 2.5,
                                ),
                              ),
                            ),

                            // Floating Scanner Chip (Top-Left, matching AI Camera Scanner)
                            Positioned(
                              top: 16,
                              left: 16,
                              child: Container(
                                padding: const EdgeInsets.symmetric(
                                    horizontal: 10, vertical: 5),
                                decoration: BoxDecoration(
                                  color: Colors.black.withValues(alpha: 0.65),
                                  borderRadius: BorderRadius.circular(20),
                                  border: Border.all(
                                    color: Colors.white.withValues(alpha: 0.2),
                                  ),
                                ),
                                child: Row(
                                  mainAxisSize: MainAxisSize.min,
                                  children: [
                                    AnimatedBuilder(
                                      animation: _pulseAnim,
                                      builder: (_, __) => Container(
                                        width: 8,
                                        height: 8,
                                        decoration: BoxDecoration(
                                          color: const Color(0xFF10B981),
                                          shape: BoxShape.circle,
                                          boxShadow: [
                                            BoxShadow(
                                              color: const Color(0xFF10B981)
                                                  .withValues(
                                                      alpha: _pulseAnim.value),
                                              blurRadius: 6,
                                              spreadRadius: 2,
                                            ),
                                          ],
                                        ),
                                      ),
                                    ),
                                    const SizedBox(width: 6),
                                    Text(
                                      'BARCODE SCANNER',
                                      style: GoogleFonts.sora(
                                        fontSize: 11,
                                        fontWeight: FontWeight.w700,
                                        letterSpacing: 0.8,
                                        color: Colors.white,
                                      ),
                                    ),
                                  ],
                                ),
                              ),
                            ),

                            // Aiming reticle overlay with animated green laser scanline
                            Center(
                              child: SizedBox(
                                width: 250,
                                height: 140,
                                child: Stack(
                                  children: [
                                    Container(
                                      decoration: BoxDecoration(
                                        border: Border.all(
                                          color: const Color(0xFF10B981)
                                              .withValues(alpha: 0.85),
                                          width: 2,
                                        ),
                                        borderRadius: BorderRadius.circular(16),
                                        color: Colors.black
                                            .withValues(alpha: 0.12),
                                      ),
                                    ),
                                    AnimatedBuilder(
                                      animation: _laserController,
                                      builder: (context, _) {
                                        final scanY = 12.0 +
                                            (116.0 * _laserController.value);
                                        return Positioned(
                                          top: scanY,
                                          left: 10,
                                          right: 10,
                                          child: Container(
                                            height: 2.5,
                                            decoration: BoxDecoration(
                                              gradient: const LinearGradient(
                                                colors: [
                                                  Colors.transparent,
                                                  Color(0xFF10B981),
                                                  Colors.white,
                                                  Color(0xFF10B981),
                                                  Colors.transparent,
                                                ],
                                                stops: [
                                                  0.0,
                                                  0.25,
                                                  0.5,
                                                  0.75,
                                                  1.0
                                                ],
                                              ),
                                              boxShadow: [
                                                BoxShadow(
                                                  color: const Color(0xFF10B981)
                                                      .withValues(alpha: 0.85),
                                                  blurRadius: 8,
                                                  spreadRadius: 2,
                                                ),
                                              ],
                                            ),
                                          ),
                                        );
                                      },
                                    ),
                                  ],
                                ),
                              ),
                            ),

                            // Bottom hint
                            Positioned(
                              bottom: 20,
                              left: 0,
                              right: 0,
                              child: Center(
                                child: Container(
                                  padding: const EdgeInsets.symmetric(
                                      horizontal: 14, vertical: 8),
                                  decoration: BoxDecoration(
                                    color: Colors.black.withValues(alpha: 0.68),
                                    borderRadius: BorderRadius.circular(20),
                                    border: Border.all(
                                      color:
                                          Colors.white.withValues(alpha: 0.18),
                                    ),
                                  ),
                                  child: Row(
                                    mainAxisSize: MainAxisSize.min,
                                    children: [
                                      const Icon(
                                        Icons.center_focus_strong_rounded,
                                        size: 14,
                                        color: Color(0xFF10B981),
                                      ),
                                      const SizedBox(width: 6),
                                      Text(
                                        'Align barcode inside the frame',
                                        style: GoogleFonts.inter(
                                          fontSize: 12,
                                          color: Colors.white,
                                          fontWeight: FontWeight.w600,
                                        ),
                                      ),
                                    ],
                                  ),
                                ),
                              ),
                            ),
                          ],
                        ),
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }
}

// ——— Extracted: Daily Performance Rings —————————————————————————

// â”€â”€ Senior Flutter: Cal AI Smart Scanner Hero â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€

class _SmartScannerSection extends StatelessWidget {
  final AiUsageQuota? quota;
  final VoidCallback onCamera;
  final VoidCallback onGallery;
  final VoidCallback onBarcode;

  const _SmartScannerSection({
    super.key,
    this.quota,
    required this.onCamera,
    required this.onGallery,
    required this.onBarcode,
  });

  @override
  Widget build(BuildContext context) {
    final theme = context.auraTheme;
    final bool isPremium = quota?.isPremium ?? false;
    final int cameraUsage = quota?.cameraUsage ?? 0;
    final int cameraLimit = quota?.cameraLimit ?? 2;
    final int galleryUsage = quota?.galleryUsage ?? 0;
    final int galleryLimit = quota?.galleryLimit ?? 2;
    final int barcodeUsage = quota?.barcodeUsage ?? 0;
    final int barcodeLimit = quota?.barcodeLimit ?? 2;

    final cameraSubtitle = isPremium
        ? 'Camera · Unlimited'
        : 'Camera · $cameraUsage/$cameraLimit today';
    final gallerySubtitle = isPremium
        ? 'Gallery · Unlimited'
        : 'Gallery · $galleryUsage/$galleryLimit today';
    final barcodeSubtitle = isPremium
        ? 'Instant nutrition · Unlimited'
        : 'Barcode · $barcodeUsage/$barcodeLimit today';

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        // 1. Two square/equal-sized gradient tiles side by side
        Row(
          children: [
            // Snap Meal Tile
            Expanded(
              child: Material(
                color: Colors.transparent,
                child: InkWell(
                  onTap: onCamera,
                  borderRadius: BorderRadius.circular(16),
                  child: Container(
                    height: 96,
                    padding: const EdgeInsets.all(12),
                    decoration: BoxDecoration(
                      gradient: theme.snapMealGradient,
                      borderRadius: BorderRadius.circular(16),
                      border: Border.all(
                          color: context.auraTheme.accentCyan.withValues(alpha: 0.15)),
                    ),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Container(
                          width: 34,
                          height: 34,
                          decoration: BoxDecoration(
                            color:
                                context.auraTheme.card.withValues(alpha: 0.18),
                            borderRadius: BorderRadius.circular(10),
                          ),
                          child: Icon(Icons.camera_alt_rounded,
                              color: context.auraTheme.onPrimary, size: 18),
                        ),
                        const Spacer(),
                        Text(
                          'Snap meal',
                          style: GoogleFonts.sora(
                            fontSize: 13,
                            fontWeight: FontWeight.w600,
                            color: context.auraTheme.onPrimary,
                          ),
                        ),
                        const SizedBox(height: 2),
                        Text(
                          cameraSubtitle,
                          style: GoogleFonts.inter(
                            fontSize: 10.5,
                            color: context.auraTheme.onPrimary.withValues(alpha: 0.75),
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              ),
            ),
            const SizedBox(width: 10),
            // Upload Screenshot Tile
            Expanded(
              child: Material(
                color: Colors.transparent,
                child: InkWell(
                  onTap: onGallery,
                  borderRadius: BorderRadius.circular(16),
                  child: Container(
                    height: 96,
                    padding: const EdgeInsets.all(12),
                    decoration: BoxDecoration(
                      gradient: theme.uploadScreenshotGradient,
                      borderRadius: BorderRadius.circular(16),
                      border: Border.all(
                          color:
                              context.auraTheme.card.withValues(alpha: 0.15)),
                    ),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Container(
                          width: 34,
                          height: 34,
                          decoration: BoxDecoration(
                            color:
                                context.auraTheme.card.withValues(alpha: 0.18),
                            borderRadius: BorderRadius.circular(10),
                          ),
                          child: Icon(Icons.photo_library_outlined,
                              color: context.auraTheme.onPrimary, size: 18),
                        ),
                        const Spacer(),
                        Text(
                          'Upload screenshot',
                          style: GoogleFonts.sora(
                            fontSize: 13,
                            fontWeight: FontWeight.w600,
                            color: context.auraTheme.onPrimary,
                          ),
                        ),
                        const SizedBox(height: 2),
                        Text(
                          gallerySubtitle,
                          style: GoogleFonts.inter(
                            fontSize: 10.5,
                            color: context.auraTheme.onPrimary.withValues(alpha: 0.75),
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              ),
            ),
          ],
        ),
        const SizedBox(height: 8),

        // 2. Scan Barcode Gradient Row
        Material(
          color: Colors.transparent,
          child: InkWell(
            onTap: onBarcode,
            borderRadius: BorderRadius.circular(18),
            child: Container(
              width: double.infinity,
              padding: const EdgeInsets.all(12),
              decoration: BoxDecoration(
                gradient: theme.scanBarcodeGradient,
                borderRadius: BorderRadius.circular(18),
                border: Border.all(
                    color: context.auraTheme.card.withValues(alpha: 0.15)),
              ),
              child: Row(
                children: [
                  Container(
                    width: 38,
                    height: 38,
                    decoration: BoxDecoration(
                      color: context.auraTheme.card.withValues(alpha: 0.18),
                      borderRadius: BorderRadius.circular(12),
                    ),
                    child: const Icon(Icons.qr_code_scanner_rounded,
                        color: Colors.white, size: 19),
                  ),
                  const SizedBox(width: 16),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          'Scan barcode',
                          style: GoogleFonts.sora(
                            fontSize: 15,
                            fontWeight: FontWeight.w600,
                            color: Colors.white,
                          ),
                        ),
                        const SizedBox(height: 2),
                        Text(
                          barcodeSubtitle,
                          style: GoogleFonts.inter(
                            fontSize: 12,
                            color: Colors.white.withValues(alpha: 0.75),
                          ),
                        ),
                      ],
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      ],
    );
  }
}

// â”€â”€ Senior Flutter: MyFitnessPal Categorized Food Diary â”€â”€â”€â”€â”€â”€

// â”€â”€ Extracted: Single Meal Log Card â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€

// â”€â”€ Manual Meal Service (Dio POST/PUT/DELETE to /meals & /food-logs) â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€
