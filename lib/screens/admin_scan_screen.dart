import 'dart:async';

import 'package:flutter/material.dart';
import 'package:mobile_scanner/mobile_scanner.dart';
import 'package:permission_handler/permission_handler.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import '../utils/toast.dart';

class AdminScanScreen extends StatefulWidget {
  const AdminScanScreen({super.key});

  @override
  State<AdminScanScreen> createState() => _AdminScanScreenState();
}

class _AdminScanScreenState extends State<AdminScanScreen>
    with WidgetsBindingObserver {
  late MobileScannerController controller;
  StreamSubscription<BarcodeCapture>? _barcodeSubscription;
  bool _isProcessing = false;
  bool _hasPermission = false;
  bool _isStartingCamera = false;
  int _scannerGeneration = 0;

  static MobileScannerController _createScannerController() =>
      MobileScannerController(
        autoStart: false,
        formats: const [BarcodeFormat.qrCode],
      );

  @override
  void initState() {
    super.initState();
    controller = _createScannerController();
    _listenForBarcodes();
    WidgetsBinding.instance.addObserver(this);
    _checkPermission();
  }

  void _listenForBarcodes() {
    _barcodeSubscription = controller.barcodes.listen(_onDetect);
  }

  Future<void> _checkPermission() async {
    final status = await Permission.camera.request();
    if (!mounted) return;
    setState(() => _hasPermission = status.isGranted);
    if (status.isGranted) _startScannerAfterBuild();
  }

  void _startScannerAfterBuild() {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted &&
          _hasPermission &&
          WidgetsBinding.instance.lifecycleState == AppLifecycleState.resumed) {
        _startScanner();
      }
    });
  }

  Future<void> _startScanner() async {
    if (!mounted ||
        !_hasPermission ||
        _isStartingCamera ||
        controller.value.isRunning) {
      return;
    }

    _isStartingCamera = true;
    try {
      await controller.start();
      final error = controller.value.error;
      if (error != null) debugPrint('Could not start QR scanner: $error');
    } catch (error, stackTrace) {
      debugPrint('Could not start QR scanner: $error\n$stackTrace');
    } finally {
      _isStartingCamera = false;
    }
  }

  Future<void> _restartScanner() async {
    if (!_hasPermission || !mounted) return;

    final previousController = controller;
    await _barcodeSubscription?.cancel();
    if (!mounted) return;

    setState(() {
      controller = _createScannerController();
      _scannerGeneration++;
      _isStartingCamera = false;
    });
    _listenForBarcodes();

    WidgetsBinding.instance.addPostFrameCallback((_) async {
      await previousController.dispose();
      if (mounted) await _startScanner();
    });
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (!_hasPermission) return;
    if (state == AppLifecycleState.resumed) {
      _startScanner();
    } else if (state == AppLifecycleState.inactive ||
        state == AppLifecycleState.hidden ||
        state == AppLifecycleState.paused) {
      controller.stop();
    }
  }

  void _onDetect(BarcodeCapture capture) async {
    if (_isProcessing) return;
    final List<Barcode> barcodes = capture.barcodes;
    if (barcodes.isNotEmpty) {
      final String code = barcodes.first.rawValue ?? '';
      if (code.isNotEmpty) {
        setState(() => _isProcessing = true);
        controller.stop();

        try {
          final normalized = code.startsWith('CLAIM:')
              ? code.substring(6)
              : code;
          final parsedId = int.tryParse(normalized);

          if (parsedId != null) {
            final claim = await Supabase.instance.client
                .from('claims')
                .select('*, reports(*)')
                .eq('report_id', parsedId)
                .eq('status', 'pending')
                .maybeSingle();
            if (claim == null) {
              _showError('No pending claim found for this item.');
            } else if (mounted) {
              await _showClaim(claim);
            }
          } else {
            final res = await Supabase.instance.client
                .from('profiles')
                .select('*')
                .eq('id', code)
                .maybeSingle();
            if (res != null) {
              if (mounted) {
                showTopToast(
                  context,
                  'Scanned User: ${res['full_name'] ?? res['email']}',
                );
                Future.delayed(const Duration(seconds: 2), () {
                  if (mounted) {
                    setState(() => _isProcessing = false);
                    _startScanner();
                  }
                });
              }
            } else {
              _showError('Invalid QR Code.');
            }
          }
        } catch (e) {
          _showError('Error reading QR Code.');
        }
      }
    }
  }

  Future<void> _showClaim(Map<String, dynamic> claim) async {
    final report = Map<String, dynamic>.from(claim['reports'] as Map? ?? {});
    final userId = claim['claimer_id']?.toString() ?? '';
    final profile = userId.isEmpty
        ? null
        : await Supabase.instance.client
              .from('profiles')
              .select('full_name,email')
              .eq('id', userId)
              .maybeSingle();
    String? proofUrl;
    final proofPath = claim['proof_image_url']?.toString();
    if (proofPath != null && proofPath.isNotEmpty) {
      try {
        proofUrl = await Supabase.instance.client.storage
            .from('claim_proofs')
            .createSignedUrl(proofPath, 900);
      } catch (_) {}
    }
    if (!mounted) return;
    await showDialog<void>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        backgroundColor: Theme.of(context).colorScheme.surface,
        title: Text(
          'Claim validation - ${report['item_name'] ?? 'Item'}',
          style: TextStyle(
            color: (Theme.of(context).brightness == Brightness.dark
                ? Colors.white
                : Theme.of(context).colorScheme.onSurface),
          ),
        ),
        content: SingleChildScrollView(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            mainAxisSize: MainAxisSize.min,
            children: [
              Text(
                'Claimant: ${profile?['full_name'] ?? profile?['email'] ?? userId}',
                style: TextStyle(
                  color: (Theme.of(context).brightness == Brightness.dark
                      ? Colors.white70
                      : Theme.of(context).colorScheme.onSurfaceVariant),
                ),
              ),
              const SizedBox(height: 10),
              Text(
                'Security answer: ${claim['security_answer'] ?? '-'}',
                style: TextStyle(
                  color: (Theme.of(context).brightness == Brightness.dark
                      ? Colors.white70
                      : Theme.of(context).colorScheme.onSurfaceVariant),
                ),
              ),
              if (proofUrl != null) ...[
                const SizedBox(height: 14),
                ClipRRect(
                  borderRadius: BorderRadius.circular(10),
                  child: Image.network(
                    proofUrl,
                    height: 220,
                    fit: BoxFit.contain,
                    errorBuilder: (_, __, ___) => Text(
                      'Could not load proof image',
                      style: TextStyle(
                        color: (Theme.of(context).brightness == Brightness.dark
                            ? Colors.white70
                            : Theme.of(context).colorScheme.onSurfaceVariant),
                      ),
                    ),
                  ),
                ),
              ],
            ],
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(dialogContext),
            child: const Text('Close'),
          ),
        ],
      ),
    );
    if (mounted) {
      setState(() => _isProcessing = false);
      await _startScanner();
    }
  }

  void _showError(String msg) {
    if (mounted) {
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(SnackBar(content: Text(msg), backgroundColor: Colors.red));
      Future.delayed(const Duration(seconds: 2), () {
        if (mounted) {
          setState(() => _isProcessing = false);
          _startScanner();
        }
      });
    }
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    unawaited(_barcodeSubscription?.cancel());
    controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    if (!_hasPermission) {
      return Scaffold(
        backgroundColor: Colors.black,
        appBar: AppBar(title: const Text('Scan to Claim')),
        body: Center(
          child: Column(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              Icon(
                Icons.camera_alt_outlined,
                size: 64,
                color: Theme.of(context).colorScheme.onSurfaceVariant,
              ),
              const SizedBox(height: 16),
              Text(
                'Camera permission is required',
                style: TextStyle(
                  color: (Theme.of(context).brightness == Brightness.dark
                      ? Colors.white
                      : Theme.of(context).colorScheme.onSurface),
                ),
              ),
              const SizedBox(height: 16),
              ElevatedButton(
                onPressed: () async {
                  if (await Permission.camera.isPermanentlyDenied) {
                    await openAppSettings();
                  }
                  await _checkPermission();
                },
                child: const Text('Enable Camera'),
              ),
            ],
          ),
        ),
      );
    }

    return Scaffold(
      backgroundColor: Colors.black,
      appBar: AppBar(
        title: const Text('Scan to Claim'),
        automaticallyImplyLeading: false,
      ),
      body: Stack(
        children: [
          MobileScanner(
            key: ValueKey(_scannerGeneration),
            controller: controller,
            errorBuilder: (context, error, child) => Container(
              color: Colors.black,
              padding: const EdgeInsets.all(24),
              child: Center(
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    const Icon(
                      Icons.camera_alt_outlined,
                      color: Color(0xFF0FE0B0),
                      size: 48,
                    ),
                    const SizedBox(height: 16),
                    Text(
                      'Camera preview unavailable',
                      textAlign: TextAlign.center,
                      style: TextStyle(
                        color: (Theme.of(context).brightness == Brightness.dark
                            ? Colors.white
                            : Theme.of(context).colorScheme.onSurface),
                        fontSize: 18,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                    const SizedBox(height: 8),
                    Text(
                      error.errorCode == MobileScannerErrorCode.permissionDenied
                          ? 'Allow camera access for CommNEUcate, then try again.'
                          : 'Close other apps using the camera, then try again.',
                      textAlign: TextAlign.center,
                      style: TextStyle(
                        color: (Theme.of(context).brightness == Brightness.dark
                            ? Colors.white70
                            : Theme.of(context).colorScheme.onSurfaceVariant),
                      ),
                    ),
                    const SizedBox(height: 16),
                    ElevatedButton.icon(
                      onPressed: _restartScanner,
                      icon: const Icon(Icons.refresh),
                      label: const Text('Try again'),
                    ),
                  ],
                ),
              ),
            ),
          ),
          if (_isProcessing)
            const Center(
              child: CircularProgressIndicator(color: Color(0xFF0FE0B0)),
            ),
          ValueListenableBuilder<MobileScannerState>(
            valueListenable: controller,
            builder: (context, state, _) {
              if (state.error != null) return const SizedBox.shrink();
              return Center(
                child: Container(
                  width: 250,
                  height: 250,
                  decoration: BoxDecoration(
                    border: Border.all(
                      color: const Color(0xFF0FE0B0),
                      width: 3,
                    ),
                    borderRadius: BorderRadius.circular(16),
                  ),
                ),
              );
            },
          ),
          ValueListenableBuilder<MobileScannerState>(
            valueListenable: controller,
            builder: (context, state, _) {
              if (state.error != null) return const SizedBox.shrink();
              return Positioned(
                bottom: 40,
                left: 0,
                right: 0,
                child: Center(
                  child: Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 20,
                      vertical: 10,
                    ),
                    decoration: BoxDecoration(
                      color: Colors.black54,
                      borderRadius: BorderRadius.circular(20),
                    ),
                    child: Text(
                      'Point camera at QR Code',
                      style: TextStyle(
                        color: (Theme.of(context).brightness == Brightness.dark
                            ? Colors.white
                            : Theme.of(context).colorScheme.onSurface),
                      ),
                    ),
                  ),
                ),
              );
            },
          ),
        ],
      ),
    );
  }
}
