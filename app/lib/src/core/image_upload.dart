import 'dart:convert';
import 'dart:typed_data';

import 'package:image_picker/image_picker.dart';
import 'package:material_ui/material_ui.dart' hide Text;

import 'api.dart';
import 'i18n.dart';
import 'widgets.dart';

/// How big a picture may be after shrinking. The phone resizes and re-compresses it as JPEG before upload,
/// so a 5 MB camera photo goes up as a few hundred KB.
class ImageSize {
  const ImageSize(this.maxWidth, this.maxHeight, this.quality);
  final double maxWidth;
  final double maxHeight;
  final int quality;

  /// Passport-size photo (35 x 45 mm at about 300 dpi): usually 30-80 KB.
  static const ImageSize passport = ImageSize(420, 540, 70);

  /// Signature on white paper: usually 10-40 KB.
  static const ImageSize signature = ImageSize(600, 240, 75);

  /// A document page or a vehicle photo, still readable when zoomed: usually 150-400 KB.
  static const ImageSize document = ImageSize(1600, 1600, 72);
}

/// Asks camera or gallery, then returns the shrunk JPEG as base64 (null when cancelled).
Future<String?> pickImageBase64(BuildContext context, ImageSize size, {String title = 'Add a photo'}) async {
  final ImageSource? source = await showModalBottomSheet<ImageSource>(
    context: context,
    showDragHandle: true,
    backgroundColor: Colors.white,
    builder: (BuildContext sheet) => SafeArea(
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: <Widget>[
          Padding(
            padding: const EdgeInsets.only(bottom: 8),
            child: Text(title, style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w800)),
          ),
          ListTile(
            leading: const Icon(Icons.photo_camera_outlined),
            title: const Text('Take a photo'),
            onTap: () => Navigator.of(sheet).pop(ImageSource.camera),
          ),
          ListTile(
            leading: const Icon(Icons.photo_library_outlined),
            title: const Text('Choose from gallery'),
            onTap: () => Navigator.of(sheet).pop(ImageSource.gallery),
          ),
        ],
      ),
    ),
  );
  if (source == null) return null;
  try {
    final XFile? file = await ImagePicker().pickImage(
      source: source,
      maxWidth: size.maxWidth,
      maxHeight: size.maxHeight,
      imageQuality: size.quality,
      requestFullMetadata: false,
    );
    if (file == null) return null;
    final Uint8List bytes = await file.readAsBytes();
    return base64Encode(bytes);
  } catch (_) {
    if (context.mounted) showMessage(context, 'Could not open the camera or gallery. Check the app permissions.');
    return null;
  }
}

/// An image served by the JMR API (needs the sign-in, so it is fetched with the session).
class ApiImage extends StatefulWidget {
  const ApiImage(this.path, {super.key, this.width, this.height, this.fit = BoxFit.cover});
  final String path;
  final double? width;
  final double? height;
  final BoxFit fit;

  @override
  State<ApiImage> createState() => _ApiImageState();
}

class _ApiImageState extends State<ApiImage> {
  late Future<Uint8List> _bytes = ApiClient.instance.getBytes(widget.path);

  @override
  void didUpdateWidget(ApiImage old) {
    super.didUpdateWidget(old);
    if (old.path != widget.path) _bytes = ApiClient.instance.getBytes(widget.path);
  }

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      width: widget.width,
      height: widget.height,
      child: FutureBuilder<Uint8List>(
        future: _bytes,
        builder: (BuildContext context, AsyncSnapshot<Uint8List> snap) {
          if (snap.hasData) return Image.memory(snap.data!, fit: widget.fit, gaplessPlayback: true);
          if (snap.hasError) return const Center(child: Icon(Icons.broken_image_outlined, color: Color(0xFF98A2B3)));
          return const Center(child: SizedBox(width: 18, height: 18, child: CircularProgressIndicator(strokeWidth: 2)));
        },
      ),
    );
  }
}

/// Full-screen view of an API image, for checking a C-book or photo closely.
Future<void> showApiImage(BuildContext context, String path, String title) => Navigator.of(context).push(
  MaterialPageRoute<void>(
    builder: (_) => Scaffold(
      appBar: AppBar(title: Text(title)),
      backgroundColor: Colors.black,
      body: InteractiveViewer(maxScale: 6, child: Center(child: ApiImage(path, fit: BoxFit.contain))),
    ),
  ),
);
