import 'dart:async';

import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:material_ui/material_ui.dart';
import 'package:video_player/video_player.dart';

import 'api.dart';
import 'downloads.dart';
import 'format.dart';

/// Shows the admin's floating ad and full-screen ad (Admin → Ads) over [child].
///
/// - Floating ad: a small card in the bottom corner. The close button hides it until the app is opened again.
/// - Full-screen ad: an image or video over the whole screen with a close/skip button that appears after the
///   delay the admin chose. How often it shows (once per app launch, once a day, or every time) is also set by the admin.
///
/// Wrap a shell's `body` with it (the public site and the customer app use it).
class AdLayer extends StatefulWidget {
  const AdLayer({super.key, required this.child});
  final Widget child;

  @override
  State<AdLayer> createState() => _AdLayerState();
}

/// Shared across shells so signing in does not show the same ad again in the same launch.
final Set<String> _closedFloating = <String>{};
final Set<String> _shownFullScreen = <String>{};
final String _visitor = 'v${DateTime.now().microsecondsSinceEpoch.toRadixString(36)}';
const FlutterSecureStorage _storage = FlutterSecureStorage();

void _track(Json ad, String event) {
  ApiClient.instance
      .post('/api/public/promotions/${ad['id']}/event', <String, dynamic>{'event': event, 'visitor_token': _visitor})
      .catchError((Object _) => null);
}

Future<void> _openAd(BuildContext context, Json ad) async {
  _track(ad, 'click');
  final String url = '${ad['target_url'] ?? ''}'.trim();
  if (url.isEmpty) return;
  await openExternal(context, url.startsWith('/') ? ApiClient.instance.uri(url) : Uri.parse(url));
}

String _mediaUrl(Json ad) => ApiClient.instance.uri('${ad['media_url'] ?? ad['image_url']}').toString();

class _AdLayerState extends State<AdLayer> {
  Json? _floating;

  @override
  void initState() {
    super.initState();
    _loadFloating();
    _loadFullScreen();
  }

  Future<void> _loadFloating() async {
    try {
      final List<Json> items = await ApiClient.instance.items('/api/public/promotions', query: <String, String>{'placement': 'floating'});
      if (!mounted || items.isEmpty) return;
      final Json ad = items.first;
      if (_closedFloating.contains('${ad['id']}')) return;
      setState(() => _floating = ad);
      _track(ad, 'impression');
    } catch (_) {
      // Ads are optional.
    }
  }

  void _closeFloating() {
    final Json? ad = _floating;
    if (ad == null) return;
    _closedFloating.add('${ad['id']}');
    _track(ad, 'close');
    setState(() => _floating = null);
  }

  Future<bool> _due(Json ad) async {
    final String id = '${ad['id']}';
    switch ('${ad['frequency'] ?? 'session'}') {
      case 'always':
        return true;
      case 'daily':
        final String today = isoDate(DateTime.now());
        try {
          if (await _storage.read(key: 'ljmr_ad_seen_$id') == today) return false;
          await _storage.write(key: 'ljmr_ad_seen_$id', value: today);
        } catch (_) {
          // Without storage, fall back to once per launch.
          return !_shownFullScreen.contains(id);
        }
        return true;
      default:
        return !_shownFullScreen.contains(id);
    }
  }

  Future<void> _loadFullScreen() async {
    try {
      final List<Json> items = await ApiClient.instance.items('/api/public/promotions', query: <String, String>{'placement': 'fullscreen'});
      if (items.isEmpty) return;
      final Json ad = items.first;
      if (!await _due(ad)) return;
      _shownFullScreen.add('${ad['id']}');
      // Let the screen underneath settle first.
      await Future<void>.delayed(const Duration(milliseconds: 700));
      if (!mounted) return;
      _track(ad, 'impression');
      await showGeneralDialog<void>(
        context: context,
        barrierDismissible: false,
        barrierLabel: 'Advertisement',
        barrierColor: Colors.black.withValues(alpha: 0.88),
        transitionDuration: const Duration(milliseconds: 220),
        pageBuilder: (BuildContext context, Animation<double> _, Animation<double> _) => FullScreenAd(ad: ad),
        transitionBuilder: (BuildContext context, Animation<double> animation, Animation<double> _, Widget child) => FadeTransition(
          opacity: animation,
          child: ScaleTransition(scale: Tween<double>(begin: 0.96, end: 1).animate(animation), child: child),
        ),
      );
    } catch (_) {
      // Ads are optional.
    }
  }

  @override
  Widget build(BuildContext context) {
    final Json? ad = _floating;
    return Stack(
      children: <Widget>[
        Positioned.fill(child: widget.child),
        if (ad != null)
          Positioned(
            right: 16,
            bottom: 16,
            child: SafeArea(
              child: _FloatingAd(ad: ad, onClose: _closeFloating),
            ),
          ),
      ],
    );
  }
}

class _FloatingAd extends StatelessWidget {
  const _FloatingAd({required this.ad, required this.onClose});
  final Json ad;
  final VoidCallback onClose;

  @override
  Widget build(BuildContext context) {
    final double width = (MediaQuery.sizeOf(context).width - 32).clamp(200, 320).toDouble();
    return TweenAnimationBuilder<double>(
      tween: Tween<double>(begin: 0, end: 1),
      duration: const Duration(milliseconds: 320),
      curve: Curves.easeOutCubic,
      builder: (BuildContext context, double t, Widget? child) => Opacity(
        opacity: t,
        child: Transform.translate(offset: Offset(0, 24 * (1 - t)), child: child),
      ),
      child: Material(
        elevation: 10,
        shadowColor: Colors.black38,
        borderRadius: BorderRadius.circular(14),
        clipBehavior: Clip.antiAlias,
        color: Colors.white,
        child: SizedBox(
          width: width,
          child: Stack(
            children: <Widget>[
              InkWell(
                onTap: () => _openAd(context, ad),
                child: AspectRatio(
                  aspectRatio: 16 / 9,
                  child: Image.network(
                    _mediaUrl(ad),
                    fit: BoxFit.cover,
                    semanticLabel: text(ad['title']),
                    errorBuilder: (_, _, _) => Container(
                      color: const Color(0xFFF2F4F7),
                      alignment: Alignment.center,
                      padding: const EdgeInsets.all(12),
                      child: Text(
                        text(ad['title']),
                        textAlign: TextAlign.center,
                        style: const TextStyle(fontWeight: FontWeight.w700),
                      ),
                    ),
                  ),
                ),
              ),
              Positioned(
                left: 8,
                top: 8,
                child: Container(
                  padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                  decoration: BoxDecoration(color: Colors.black54, borderRadius: BorderRadius.circular(4)),
                  child: const Text(
                    'Ad',
                    style: TextStyle(color: Colors.white, fontSize: 11, fontWeight: FontWeight.w700),
                  ),
                ),
              ),
              Positioned(
                right: 4,
                top: 4,
                child: _CloseButton(onPressed: onClose, tooltip: 'Close ad'),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _CloseButton extends StatelessWidget {
  const _CloseButton({required this.onPressed, required this.tooltip});
  final VoidCallback onPressed;
  final String tooltip;

  @override
  Widget build(BuildContext context) {
    return Material(
      color: Colors.black54,
      shape: const CircleBorder(),
      child: IconButton(
        tooltip: tooltip,
        visualDensity: VisualDensity.compact,
        iconSize: 18,
        color: Colors.white,
        onPressed: onPressed,
        icon: const Icon(Icons.close),
      ),
    );
  }
}

/// Full-screen image or video ad with a delayed close button. Also used by the admin preview.
class FullScreenAd extends StatefulWidget {
  const FullScreenAd({super.key, required this.ad, this.preview = false, this.mediaUrl});
  final Json ad;

  /// Admin preview: no tracking, close available at once.
  final bool preview;

  /// Overrides the media address (the admin preview uses the admin-only media URL).
  final String? mediaUrl;

  @override
  State<FullScreenAd> createState() => _FullScreenAdState();
}

class _FullScreenAdState extends State<FullScreenAd> {
  late int _wait = widget.preview ? 0 : (int.tryParse('${widget.ad['close_delay_seconds']}') ?? 3).clamp(0, 15).toInt();
  Timer? _timer;
  VideoPlayerController? _video;
  bool _videoFailed = false;
  bool _muted = true;

  bool get _isVideo => '${widget.ad['media_type']}' == 'video';
  String get _url => widget.mediaUrl ?? _mediaUrl(widget.ad);

  @override
  void initState() {
    super.initState();
    if (_wait > 0) {
      _timer = Timer.periodic(const Duration(seconds: 1), (Timer t) {
        if (!mounted) return;
        setState(() => _wait--);
        if (_wait <= 0) t.cancel();
      });
    }
    if (_isVideo) _startVideo();
  }

  Future<void> _startVideo() async {
    final VideoPlayerController controller = VideoPlayerController.networkUrl(Uri.parse(_url));
    _video = controller;
    try {
      await controller.initialize();
      // Start muted: browsers only autoplay muted video, and it is kinder to people in public places.
      await controller.setVolume(0);
      await controller.setLooping(true);
      await controller.play();
      if (mounted) setState(() {});
    } catch (_) {
      if (mounted) setState(() => _videoFailed = true);
    }
  }

  @override
  void dispose() {
    _timer?.cancel();
    _video?.dispose();
    super.dispose();
  }

  void _close() {
    if (!widget.preview) _track(widget.ad, 'close');
    Navigator.of(context).pop();
  }

  Future<void> _learnMore() async {
    if (widget.preview) return;
    await _openAd(context, widget.ad);
    if (mounted) Navigator.of(context).pop();
  }

  Widget _fallback() => Padding(
    padding: const EdgeInsets.all(24),
    child: Text(
      text(widget.ad['title']),
      textAlign: TextAlign.center,
      style: const TextStyle(color: Colors.white, fontSize: 22, fontWeight: FontWeight.w700),
    ),
  );

  Widget _media() {
    if (!_isVideo) {
      return Image.network(_url, fit: BoxFit.contain, semanticLabel: text(widget.ad['title']), errorBuilder: (_, _, _) => _fallback());
    }
    final VideoPlayerController? controller = _video;
    if (_videoFailed) return _fallback();
    if (controller == null || !controller.value.isInitialized) return const CircularProgressIndicator(color: Colors.white);
    return AspectRatio(aspectRatio: controller.value.aspectRatio, child: VideoPlayer(controller));
  }

  @override
  Widget build(BuildContext context) {
    final bool hasLink = '${widget.ad['target_url'] ?? ''}'.trim().isNotEmpty;
    final VideoPlayerController? controller = _video;
    return PopScope(
      canPop: _wait <= 0,
      child: Material(
        type: MaterialType.transparency,
        child: SafeArea(
          child: Stack(
            children: <Widget>[
              Positioned.fill(
                child: GestureDetector(
                  onTap: hasLink ? _learnMore : null,
                  child: Center(
                    child: Padding(padding: const EdgeInsets.fromLTRB(12, 56, 12, 80), child: _media()),
                  ),
                ),
              ),
              Positioned(
                left: 16,
                top: 16,
                child: Container(
                  padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                  decoration: BoxDecoration(color: Colors.white24, borderRadius: BorderRadius.circular(4)),
                  child: const Text(
                    'Ad',
                    style: TextStyle(color: Colors.white, fontSize: 12, fontWeight: FontWeight.w700),
                  ),
                ),
              ),
              Positioned(
                right: 12,
                top: 8,
                child: _wait > 0
                    ? Container(
                        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
                        decoration: BoxDecoration(color: Colors.white24, borderRadius: BorderRadius.circular(20)),
                        child: Text(
                          'Skip in $_wait',
                          style: const TextStyle(color: Colors.white, fontWeight: FontWeight.w600),
                        ),
                      )
                    : _CloseButton(onPressed: _close, tooltip: 'Close ad'),
              ),
              if (controller != null && controller.value.isInitialized)
                Positioned(
                  left: 12,
                  bottom: 16,
                  child: IconButton(
                    tooltip: _muted ? 'Turn sound on' : 'Mute',
                    color: Colors.white,
                    onPressed: () async {
                      await controller.setVolume(_muted ? 1 : 0);
                      if (mounted) setState(() => _muted = !_muted);
                    },
                    icon: Icon(_muted ? Icons.volume_off : Icons.volume_up),
                  ),
                ),
              if (hasLink)
                Positioned(
                  right: 16,
                  bottom: 16,
                  child: FilledButton.icon(onPressed: _learnMore, icon: const Icon(Icons.open_in_new), label: const Text('Learn more')),
                ),
            ],
          ),
        ),
      ),
    );
  }
}
