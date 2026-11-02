import 'dart:async';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:image/image.dart' as img;
import 'package:image_picker/image_picker.dart';
import 'package:qr_code_scanner/qr_code_scanner.dart';
import 'package:zxing2/qrcode.dart';

import '../../common.dart';
import '../../models/platform_model.dart';
import '../widgets/dialog.dart';

class ScanPage extends StatefulWidget {
  @override
  State<ScanPage> createState() => _ScanPageState();
}

class _ScanPageState extends State<ScanPage> {
  QRViewController? controller;
  final GlobalKey qrKey = GlobalKey(debugLabel: 'QR');
  StreamSubscription? scanSubscription;

  @override
  void reassemble() {
    super.reassemble();
    if (isAndroid && controller != null) {
      controller!.pauseCamera();
    } else if (controller != null) {
      controller!.resumeCamera();
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: const Text('Scan QR'),
        actions: [
          // On HarmonyOS there is no live preview to point at a code (see _buildQrView), so the two
          // ways in are: take a photo here, or pick one from the gallery. Both go through
          // image_picker, whose ohos backend implements both sources -- camera capture is
          // ImagePickerDelegate.ets calling the system cameraPicker with PickerMediaType.PHOTO.
          if (isOhos) _buildCaptureButton(),
          _buildImagePickerButton(),
          // Flash and lens-switch drive the QRView controller, which is never created on HarmonyOS.
          if (!isOhos) _buildFlashToggleButton(),
          if (!isOhos) _buildCameraSwitchButton(),
        ],
      ),
      body: _buildQrView(context),
    );
  }

  Widget _buildQrView(BuildContext context) {
    // qr_code_scanner's only ohos fork is tagged 0.7.0-ohos while this app is on 1.0.x, and the
    // widget API changed between them, so the camera preview is not portable as-is. QRView's
    // onQRViewCreated is what opens the plugin's channel, so the whole widget is skipped on
    // HarmonyOS rather than built and left to throw -- the gallery button in the app bar still
    // works: it decodes through zxing2 in pure Dart over a file from the adapted image_picker.
    if (isOhos) {
      return Center(
        child: Padding(
          padding: const EdgeInsets.all(24),
          child: Text(
            'No camera preview on HarmonyOS.\nUse the camera icon to scan a code directly, or the image icon to read one from a screenshot.',
            textAlign: TextAlign.center,
          ),
        ),
      );
    }
    var scanArea = MediaQuery.of(context).size.width < 400 ||
            MediaQuery.of(context).size.height < 400
        ? 150.0
        : 300.0;
    return QRView(
      key: qrKey,
      onQRViewCreated: _onQRViewCreated,
      overlay: QrScannerOverlayShape(
        borderColor: Colors.red,
        borderRadius: 10,
        borderLength: 30,
        borderWidth: 10,
        cutOutSize: scanArea,
      ),
      onPermissionSet: (ctrl, p) => _onPermissionSet(context, ctrl, p),
    );
  }

  void _onQRViewCreated(QRViewController controller) {
    setState(() {
      this.controller = controller;
    });
    scanSubscription = controller.scannedDataStream.listen((scanData) {
      if (scanData.code != null) {
        showServerSettingFromQr(scanData.code!);
      }
    });
  }

  void _onPermissionSet(BuildContext context, QRViewController ctrl, bool p) {
    if (!p) {
      showToast('No permission');
    }
  }

  // imageSource, not source: the body already binds `source` to the zxing2 luminance source, and
  // shadowing it here would read as a bug even though Dart allows it.
  Future<void> _pickAndDecode(ImageSource imageSource) async {
    final ImagePicker picker = ImagePicker();
    final XFile? file = await picker.pickImage(source: imageSource);
    if (file != null) {
      try {
        var image = img.decodeImage(await File(file.path).readAsBytes())!;
        LuminanceSource source = RGBLuminanceSource(
          image.width,
          image.height,
          image.getBytes(order: img.ChannelOrder.abgr).buffer.asInt32List(),
        );
        var bitmap = BinaryBitmap(HybridBinarizer(source));

        var reader = QRCodeReader();
        var result = reader.decode(bitmap);
        if (result.text.startsWith(bind.mainUriPrefixSync())) {
          handleUriLink(uriString: result.text);
        } else {
          showServerSettingFromQr(result.text);
        }
      } catch (e) {
        showToast('No QR code found');
      }
    }
  }

  Widget _buildImagePickerButton() {
    return IconButton(
      color: Colors.white,
      icon: Icon(Icons.image_search),
      iconSize: 32.0,
      onPressed: () => _pickAndDecode(ImageSource.gallery),
    );
  }

  /// Take a photo and decode it, for the platforms with no live preview (see _buildQrView).
  ///
  /// This is not a stand-in for a scanner: image_picker's ohos backend hands the shot to the system
  /// camera, so the app never opens a camera itself and needs no ohos.permission.CAMERA for it.
  Widget _buildCaptureButton() {
    return IconButton(
      color: Colors.white,
      icon: Icon(Icons.photo_camera),
      iconSize: 32.0,
      onPressed: () => _pickAndDecode(ImageSource.camera),
    );
  }

  Widget _buildFlashToggleButton() {
    return IconButton(
      color: Colors.yellow,
      icon: Icon(Icons.flash_on),
      iconSize: 32.0,
      onPressed: () async {
        await controller?.toggleFlash();
      },
    );
  }

  Widget _buildCameraSwitchButton() {
    return IconButton(
      color: Colors.white,
      icon: Icon(Icons.switch_camera),
      iconSize: 32.0,
      onPressed: () async {
        await controller?.flipCamera();
      },
    );
  }

  @override
  void dispose() {
    scanSubscription?.cancel();
    controller?.dispose();
    super.dispose();
  }

  void showServerSettingFromQr(String data) async {
    closeConnection();
    await controller?.pauseCamera();
    if (!data.startsWith('config=')) {
      showToast('Invalid QR code');
      return;
    }
    try {
      final sc = ServerConfig.decode(data.substring(7));
      Timer(Duration(milliseconds: 60), () {
        showServerSettingsWithValue(sc, gFFI.dialogManager, null);
      });
    } catch (e) {
      showToast('Invalid QR code');
    }
  }
}
