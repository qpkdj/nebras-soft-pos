import 'dart:io';
import 'package:flutter/material.dart';
import 'package:mobile_scanner/mobile_scanner.dart';
import '../constants/app_constants.dart';
import 'permissions_service.dart';

class BarcodeScannerScreen extends StatefulWidget {
  final String title;

  const BarcodeScannerScreen({
    super.key,
    this.title = 'مسح الباركود',
  });

  @override
  State<BarcodeScannerScreen> createState() => _BarcodeScannerScreenState();
}

class _BarcodeScannerScreenState extends State<BarcodeScannerScreen> {
  final MobileScannerController _scannerController = MobileScannerController(
    detectionSpeed: DetectionSpeed.noDuplicates,
    facing: CameraFacing.back,
  );
  final TextEditingController _manualCtrl = TextEditingController();
  final FocusNode _manualFocus = FocusNode();

  bool _hasCameraPermission = false;
  bool _checkingPermission = true;
  bool _torchOn = false;
  bool _handled = false;

  bool get _supportsMobileCamera => Platform.isAndroid || Platform.isIOS;

  @override
  void initState() {
    super.initState();
    _initCamera();
  }

  Future<void> _initCamera() async {
    if (!_supportsMobileCamera) {
      setState(() {
        _hasCameraPermission = false;
        _checkingPermission = false;
      });
      WidgetsBinding.instance.addPostFrameCallback((_) {
        _manualFocus.requestFocus();
      });
      return;
    }

    final granted = await AppPermissionsService.ensureCameraPermission();
    if (!mounted) return;
    setState(() {
      _hasCameraPermission = granted;
      _checkingPermission = false;
    });
  }

  void _submitBarcode(String code) {
    final cleaned = code.trim();
    if (cleaned.isEmpty || _handled) return;
    _handled = true;
    Navigator.of(context).pop<String>(cleaned);
  }

  @override
  void dispose() {
    _scannerController.dispose();
    _manualCtrl.dispose();
    _manualFocus.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return Directionality(
      textDirection: TextDirection.rtl,
      child: Scaffold(
        appBar: AppBar(
          title: Text(widget.title),
          backgroundColor: AppConstants.primaryBlue,
          foregroundColor: Colors.white,
          actions: [
            if (_supportsMobileCamera && _hasCameraPermission) ...[
              IconButton(
                tooltip: 'تشغيل / إطفاء الفلاش',
                icon: Icon(_torchOn ? Icons.flash_on : Icons.flash_off),
                onPressed: () async {
                  await _scannerController.toggleTorch();
                  setState(() => _torchOn = !_torchOn);
                },
              ),
              IconButton(
                tooltip: 'تبديل الكاميرا',
                icon: const Icon(Icons.cameraswitch_outlined),
                onPressed: () => _scannerController.switchCamera(),
              ),
            ],
          ],
        ),
        body: _checkingPermission
            ? const Center(child: CircularProgressIndicator())
            : Column(
                children: [
                  if (_supportsMobileCamera && _hasCameraPermission)
                    Expanded(
                      flex: 3,
                      child: Stack(
                        alignment: Alignment.center,
                        children: [
                          MobileScanner(
                            controller: _scannerController,
                            onDetect: (capture) {
                              for (final barcode in capture.barcodes) {
                                final raw = barcode.rawValue;
                                if (raw != null && raw.trim().isNotEmpty) {
                                  _submitBarcode(raw);
                                  break;
                                }
                              }
                            },
                          ),
                          Container(
                            width: 260,
                            height: 150,
                            decoration: BoxDecoration(
                              border: Border.all(
                                color: AppConstants.accentTeal,
                                width: 3,
                              ),
                              borderRadius: BorderRadius.circular(16),
                            ),
                          ),
                          Positioned(
                            bottom: 16,
                            child: Container(
                              padding: const EdgeInsets.symmetric(
                                horizontal: 14,
                                vertical: 6,
                              ),
                              decoration: BoxDecoration(
                                color: Colors.black54,
                                borderRadius: BorderRadius.circular(20),
                              ),
                              child: const Text(
                                'وجّه الكاميرا نحو الباركود ليتم التقاطه تلقائياً',
                                style: TextStyle(
                                  color: Colors.white,
                                  fontSize: 12.5,
                                ),
                              ),
                            ),
                          ),
                        ],
                      ),
                    ),
                  Expanded(
                    flex: (_supportsMobileCamera && _hasCameraPermission) ? 2 : 1,
                    child: Container(
                      width: double.infinity,
                      padding: const EdgeInsets.all(20),
                      color: AppConstants.surfaceBg,
                      child: Column(
                        mainAxisAlignment: MainAxisAlignment.center,
                        children: [
                          Icon(
                            _supportsMobileCamera
                                ? Icons.qr_code_scanner
                                : Icons.barcode_reader,
                            size: 46,
                            color: AppConstants.primaryBlue,
                          ),
                          const SizedBox(height: 10),
                          Text(
                            _supportsMobileCamera
                                ? 'أو أدخل رقم الباركود يدوياً:'
                                : 'امسح بقارئ الباركود USB أو اكتب الرقم واضغط Enter:',
                            style: const TextStyle(
                              fontWeight: FontWeight.bold,
                              fontSize: 14,
                            ),
                          ),
                          const SizedBox(height: 12),
                          ConstrainedBox(
                            constraints: const BoxConstraints(maxWidth: 420),
                            child: TextField(
                              controller: _manualCtrl,
                              focusNode: _manualFocus,
                              textInputAction: TextInputAction.done,
                              onSubmitted: _submitBarcode,
                              decoration: InputDecoration(
                                hintText: 'رقم الباركود...',
                                filled: true,
                                fillColor: Colors.white,
                                border: OutlineInputBorder(
                                  borderRadius: BorderRadius.circular(12),
                                ),
                                suffixIcon: IconButton(
                                  icon: const Icon(
                                    Icons.check_circle,
                                    color: AppConstants.primaryBlue,
                                  ),
                                  onPressed: () =>
                                      _submitBarcode(_manualCtrl.text),
                                ),
                              ),
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                ],
              ),
      ),
    );
  }
}
