import 'package:material_ui/material_ui.dart';

import 'api.dart';

/// The logo the admin uploaded (Settings → Business → App logo). Loaded once at start-up and
/// refreshed right after the admin changes it. Until it loads, or if the server has none, the bundled logo shows.
class BrandStore {
  BrandStore._();
  static final BrandStore instance = BrandStore._();

  /// Full URL of the current logo, or null for the bundled one.
  final ValueNotifier<String?> logoUrl = ValueNotifier<String?>(null);
  bool _loading = false;

  Future<void> refresh() async {
    if (_loading) return;
    _loading = true;
    try {
      final Json data = await ApiClient.instance.getMap('/api/public/branding');
      final String path = '${data['logo_url'] ?? ''}';
      logoUrl.value = path.isEmpty ? null : ApiClient.instance.uri(path).toString();
    } catch (_) {
      // Keep whatever logo is showing; the bundled logo is the fallback.
    } finally {
      _loading = false;
    }
  }

  /// Used by the admin settings page so the new logo shows everywhere straight away.
  void setPath(String? path) => logoUrl.value = (path == null || path.isEmpty) ? null : ApiClient.instance.uri(path).toString();
}

/// JMR logo: the admin's uploaded logo when there is one, else the bundled asset.
class BrandLogo extends StatelessWidget {
  const BrandLogo({super.key, required this.height, this.alignment = Alignment.center});
  final double height;
  final AlignmentGeometry alignment;

  static const String _semantic = 'JMR Transport Services';

  Widget _asset() => Image.asset('assets/jmr-logo.png', height: height, alignment: alignment, semanticLabel: _semantic);

  @override
  Widget build(BuildContext context) {
    return ValueListenableBuilder<String?>(
      valueListenable: BrandStore.instance.logoUrl,
      builder: (BuildContext context, String? url, Widget? _) {
        if (url == null) return _asset();
        return Image.network(
          url,
          key: ValueKey<String>(url),
          height: height,
          alignment: alignment,
          fit: BoxFit.contain,
          semanticLabel: _semantic,
          gaplessPlayback: true,
          errorBuilder: (_, _, _) => _asset(),
        );
      },
    );
  }
}
