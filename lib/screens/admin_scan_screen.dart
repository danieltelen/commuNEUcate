import 'dart:async';

import 'package:flutter/material.dart';
import 'package:image_picker/image_picker.dart';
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
  final MobileScannerController _controller = MobileScannerController(
    autoStart: false,
    facing: CameraFacing.back,
    detectionSpeed: DetectionSpeed.noDuplicates,
    formats: const [BarcodeFormat.qrCode],
    useNewCameraSelector: true,
  );
  StreamSubscription<BarcodeCapture>? _barcodeSubscription;
  final ImagePicker _imagePicker = ImagePicker();
  CameraFacing _facing = CameraFacing.back;
  bool _isProcessing = false;
  bool _isStarting = false;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _barcodeSubscription = _controller.barcodes.listen(_onDetect);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) unawaited(_startWithFallback());
    });
  }

  Future<void> _startWithFallback({bool allowFallback = true}) async {
    if (!mounted || _isStarting) return;
    _isStarting = true;
    try {
      await _controller.start(cameraDirection: _facing);
      final error = _controller.value.error;
      if (error != null &&
          allowFallback &&
          error.errorCode != MobileScannerErrorCode.permissionDenied) {
        final nextFacing = _facing == CameraFacing.back
            ? CameraFacing.front
            : CameraFacing.back;
        await _controller.stop();
        _facing = nextFacing;
        await _controller.start(cameraDirection: _facing);
      }
    } catch (error) {
      debugPrint('Could not start QR scanner: $error');
    } finally {
      _isStarting = false;
    }
  }

  Future<void> _restartScanner() async {
    if (!mounted) return;
    setState(() => _isProcessing = false);
    await _controller.stop();
    await _startWithFallback();
  }

  Future<void> _switchCamera() async {
    if (!mounted || _isStarting) return;
    _facing = _facing == CameraFacing.back
        ? CameraFacing.front
        : CameraFacing.back;
    await _restartScanner();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (!_controller.value.isInitialized) return;
    switch (state) {
      case AppLifecycleState.detached:
      case AppLifecycleState.hidden:
      case AppLifecycleState.paused:
        return;
      case AppLifecycleState.resumed:
        _barcodeSubscription ??= _controller.barcodes.listen(_onDetect);
        if (!_isProcessing) unawaited(_startWithFallback(allowFallback: false));
      case AppLifecycleState.inactive:
        unawaited(_barcodeSubscription?.cancel());
        _barcodeSubscription = null;
        unawaited(_controller.stop());
    }
  }

  Future<void> _scanFromGallery() async {
    if (_isProcessing) return;
    final picked = await _imagePicker.pickImage(source: ImageSource.gallery);
    if (picked == null || !mounted) return;

    try {
      final capture = await _controller.analyzeImage(picked.path);
      if (capture == null || capture.barcodes.isEmpty) {
        _showError('No QR code found in the selected image.');
        return;
      }
      await _handleRawCode(capture.barcodes.first.rawValue ?? '');
    } catch (_) {
      _showError('Could not read QR code from that image.');
    }
  }

  Future<void> _enterCodeManually() async {
    if (_isProcessing) return;
    final textController = TextEditingController();
    final entered = await showDialog<String>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        backgroundColor: Theme.of(context).colorScheme.surface,
        title: const Text('Enter Claim QR / Report ID'),
        content: TextField(
          controller: textController,
          autofocus: true,
          decoration: const InputDecoration(
            hintText: 'e.g. CLAIM:12 or 12',
          ),
          onSubmitted: (value) => Navigator.pop(dialogContext, value),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(dialogContext),
            child: const Text('Cancel'),
          ),
          ElevatedButton(
            onPressed: () => Navigator.pop(dialogContext, textController.text),
            child: const Text('Look up'),
          ),
        ],
      ),
    );
    textController.dispose();
    if (entered != null && entered.trim().isNotEmpty && mounted) {
      await _handleRawCode(entered.trim());
    }
  }

  void _onDetect(BarcodeCapture capture) {
    if (_isProcessing || capture.barcodes.isEmpty) return;
    final code = (capture.barcodes.first.rawValue ?? '').trim();
    if (code.isEmpty) return;
    _handleRawCode(code);
  }

  Future<void> _handleRawCode(String rawCode) async {
    final code = rawCode.trim();
    if (_isProcessing || code.isEmpty) return;
    setState(() => _isProcessing = true);
    await _controller.stop();

    try {
      final normalized = code.toUpperCase().startsWith('CLAIM:')
          ? code.substring(6).trim()
          : code;
      final parsedId = int.tryParse(normalized);

      if (parsedId != null) {
        final claim = await Supabase.instance.client
            .from('claims')
            .select('*, reports(*)')
            .eq('report_id', parsedId)
            .eq('status', 'pending')
            .order('created_at', ascending: false)
            .limit(1)
            .maybeSingle();

        if (claim == null) {
          final report = await Supabase.instance.client
              .from('reports')
              .select('status, item_name')
              .eq('id', parsedId)
              .maybeSingle();
          if (report != null && report['status'] == 'claimed') {
            _showError('${report['item_name'] ?? 'This item'} has already been claimed.');
          } else {
            _showError('No pending claim found for report #$parsedId.');
          }
        } else if (mounted) {
          await _showClaim(claim);
        }
      } else {
        final res = await Supabase.instance.client
            .from('profiles')
            .select('id, full_name, email')
            .eq('id', code)
            .maybeSingle();
        if (res != null && mounted) {
          showTopToast(
            context,
            'Scanned User: ${res['full_name'] ?? res['email']}',
          );
          Future.delayed(const Duration(seconds: 2), () {
            if (mounted) {
              setState(() => _isProcessing = false);
              _startWithFallback(allowFallback: false);
            }
          });
        } else {
          _showError('Invalid QR Code.');
        }
      }
    } catch (e) {
      debugPrint('QR scan lookup error: $e');
      _showError('Error reading QR Code.');
    }
  }

  Future<void> _showClaim(Map<String, dynamic> claim) async {
    final report = Map<String, dynamic>.from(claim['reports'] as Map? ?? {});
    final reportId = report['id'] ?? claim['report_id'];
    final claimId = claim['id'];
    final userId = claim['claimer_id']?.toString() ?? '';

    final profile = userId.isEmpty
        ? null
        : await Supabase.instance.client
            .from('profiles')
            .select('full_name,email')
            .eq('id', userId)
            .maybeSingle();

    String expectedAnswer = '';
    if (reportId != null) {
      try {
        final secret = await Supabase.instance.client
            .from('report_secrets')
            .select('expected_answer')
            .eq('report_id', reportId)
            .maybeSingle();
        expectedAnswer = secret?['expected_answer']?.toString() ?? '';
      } catch (_) {}
    }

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
      barrierDismissible: false,
      builder: (dialogContext) {
        bool submitting = false;
        return StatefulBuilder(
          builder: (context, setDialogState) {
            final onSurface = Theme.of(context).colorScheme.onSurface;
            final onVariant = Theme.of(context).colorScheme.onSurfaceVariant;
            return AlertDialog(
              backgroundColor: Theme.of(context).colorScheme.surface,
              title: Text(
                'Claim Validation — ${report['item_name'] ?? 'Item'}',
                style: TextStyle(color: onSurface, fontWeight: FontWeight.bold),
              ),
              content: SingleChildScrollView(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Text(
                      'Claimant: ${profile?['full_name'] ?? profile?['email'] ?? userId}',
                      style: TextStyle(color: onVariant),
                    ),
                    if ((profile?['email'] ?? '').toString().isNotEmpty)
                      Text(
                        'Email: ${profile!['email']}',
                        style: TextStyle(color: onVariant, fontSize: 12),
                      ),
                    const SizedBox(height: 12),
                    if ((report['security_question'] ?? '').toString().isNotEmpty)
                      Text(
                        'Question: ${report['security_question']}',
                        style: TextStyle(color: onSurface, fontWeight: FontWeight.w600),
                      ),
                    const SizedBox(height: 6),
                    Text(
                      'Expected answer: ${expectedAnswer.isEmpty ? '-' : expectedAnswer}',
                      style: TextStyle(color: onVariant),
                    ),
                    const SizedBox(height: 4),
                    Text(
                      'Claimer answer: ${claim['security_answer'] ?? '-'}',
                      style: TextStyle(color: onSurface, fontWeight: FontWeight.w600),
                    ),
                    if (proofUrl != null) ...[
                      const SizedBox(height: 14),
                      ClipRRect(
                        borderRadius: BorderRadius.circular(10),
                        child: Image.network(
                          proofUrl,
                          height: 220,
                          fit: BoxFit.contain,
                          errorBuilder: (_, _, _) => Text(
                            'Could not load proof image',
                            style: TextStyle(color: onVariant),
                          ),
                        ),
                      ),
                    ],
                  ],
                ),
              ),
              actions: [
                TextButton(
                  onPressed: submitting ? null : () => Navigator.pop(dialogContext),
                  child: const Text('Close'),
                ),
                TextButton(
                  onPressed: submitting
                      ? null
                      : () async {
                          setDialogState(() => submitting = true);
                          try {
                            await Supabase.instance.client
                                .from('reports')
                                .update({'status': 'unclaimed'})
                                .eq('id', reportId);
                            await Supabase.instance.client
                                .from('claims')
                                .update({'status': 'rejected'})
                                .eq('id', claimId);
                            if (dialogContext.mounted) Navigator.pop(dialogContext);
                            if (mounted) {
                              showTopToast(context, 'Claim rejected. Item returned to unclaimed.');
                            }
                          } catch (e) {
                            setDialogState(() => submitting = false);
                            if (mounted) showTopToast(context, 'Error rejecting claim: $e');
                          }
                        },
                  child: const Text('Reject', style: TextStyle(color: Colors.redAccent)),
                ),
                ElevatedButton(
                  style: ElevatedButton.styleFrom(
                    backgroundColor: const Color(0xFF0FE0B0),
                    foregroundColor: Colors.black,
                  ),
                  onPressed: submitting
                      ? null
                      : () async {
                          setDialogState(() => submitting = true);
                          try {
                            await Supabase.instance.client.from('reports').update({
                              'status': 'claimed',
                              'review_note': null,
                              'reviewed_at': DateTime.now().toUtc().toIso8601String(),
                              'reviewed_by': Supabase.instance.client.auth.currentUser?.id,
                            }).eq('id', reportId);
                            await Supabase.instance.client
                                .from('claims')
                                .update({'status': 'approved'})
                                .eq('id', claimId);
                            if (dialogContext.mounted) Navigator.pop(dialogContext);
                            if (mounted) {
                              showTopToast(context, 'Claim approved! Item marked as claimed.');
                            }
                          } catch (e) {
                            setDialogState(() => submitting = false);
                            if (mounted) showTopToast(context, 'Error approving claim: $e');
                          }
                        },
                  child: submitting
                      ? const SizedBox(
                          width: 16,
                          height: 16,
                          child: CircularProgressIndicator(strokeWidth: 2),
                        )
                      : const Text('Approve & Claim'),
                ),
              ],
            );
          },
        );
      },
    );

    if (mounted) {
      setState(() => _isProcessing = false);
      await _startWithFallback(allowFallback: false);
    }
  }

  void _showError(String msg) {
    if (mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(msg), backgroundColor: Colors.red),
      );
      Future.delayed(const Duration(seconds: 2), () {
        if (mounted) {
          setState(() => _isProcessing = false);
          _startWithFallback(allowFallback: false);
        }
      });
    }
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    unawaited(_barcodeSubscription?.cancel());
    _barcodeSubscription = null;
    super.dispose();
    unawaited(_controller.dispose());
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: Colors.black,
      appBar: AppBar(
        title: const Text('Scan to Claim'),
        automaticallyImplyLeading: false,
        actions: [
          IconButton(
            tooltip: 'Enter Claim ID',
            icon: const Icon(Icons.keyboard_outlined),
            onPressed: _enterCodeManually,
          ),
          IconButton(
            tooltip: 'Scan QR from gallery',
            icon: const Icon(Icons.photo_library_outlined),
            onPressed: _scanFromGallery,
          ),
          IconButton(
            tooltip: 'Switch camera',
            icon: const Icon(Icons.cameraswitch_outlined),
            onPressed: _switchCamera,
          ),
          IconButton(
            tooltip: 'Toggle flash',
            icon: const Icon(Icons.flash_on_outlined),
            onPressed: () => _controller.toggleTorch(),
          ),
        ],
      ),
      body: Stack(
        children: [
          MobileScanner(
            controller: _controller,
            placeholderBuilder: (context, child) => const Center(
              child: CircularProgressIndicator(color: Color(0xFF0FE0B0)),
            ),
            errorBuilder: (context, error, child) {
              final details = error.errorDetails?.message;
              final errorText = details != null && details.isNotEmpty
                  ? '${error.errorCode.name}: $details'
                  : error.errorCode.name;
              return Container(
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
                      const Text(
                        'Camera preview unavailable',
                        textAlign: TextAlign.center,
                        style: TextStyle(
                          color: Colors.white,
                          fontSize: 18,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                      const SizedBox(height: 8),
                      Text(
                        error.errorCode == MobileScannerErrorCode.permissionDenied
                            ? 'Allow camera access for CommNEUcate, then try again.'
                            : 'Close other apps using the camera, switch camera, or pick a QR image.\n($errorText)',
                        textAlign: TextAlign.center,
                        style: const TextStyle(color: Colors.white70, fontSize: 13),
                      ),
                      const SizedBox(height: 18),
                      Wrap(
                        spacing: 10,
                        runSpacing: 10,
                        alignment: WrapAlignment.center,
                        children: [
                          if (error.errorCode == MobileScannerErrorCode.permissionDenied)
                            ElevatedButton.icon(
                              onPressed: () async {
                                await openAppSettings();
                                await _restartScanner();
                              },
                              icon: const Icon(Icons.settings),
                              label: const Text('App Settings'),
                            ),
                          ElevatedButton.icon(
                            onPressed: _restartScanner,
                            icon: const Icon(Icons.refresh),
                            label: const Text('Try again'),
                          ),
                          OutlinedButton.icon(
                            onPressed: _switchCamera,
                            icon: const Icon(Icons.cameraswitch_outlined),
                            label: const Text('Switch camera'),
                          ),
                          OutlinedButton.icon(
                            onPressed: _scanFromGallery,
                            icon: const Icon(Icons.photo_library_outlined),
                            label: const Text('Pick QR Image'),
                          ),
                          OutlinedButton.icon(
                            onPressed: _enterCodeManually,
                            icon: const Icon(Icons.keyboard_outlined),
                            label: const Text('Enter ID'),
                          ),
                        ],
                      ),
                    ],
                  ),
                ),
              );
            },
          ),
          if (_isProcessing)
            const Center(
              child: CircularProgressIndicator(color: Color(0xFF0FE0B0)),
            ),
          ValueListenableBuilder<MobileScannerState>(
            valueListenable: _controller,
            builder: (context, state, _) {
              if (state.error != null || !state.isRunning) {
                return const SizedBox.shrink();
              }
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
            valueListenable: _controller,
            builder: (context, state, _) {
              if (state.error != null || !state.isRunning) {
                return const SizedBox.shrink();
              }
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
                    child: const Text(
                      'Point camera at Claim QR Code',
                      style: TextStyle(color: Colors.white),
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
