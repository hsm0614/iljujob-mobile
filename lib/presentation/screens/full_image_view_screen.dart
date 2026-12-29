import 'package:flutter/material.dart';

class FullImageGalleryScreen extends StatefulWidget {
  final List<String> urls;
  final int initialIndex;

  const FullImageGalleryScreen({
    super.key,
    required this.urls,
    this.initialIndex = 0,
  });

  @override
  State<FullImageGalleryScreen> createState() => _FullImageGalleryScreenState();
}

class _FullImageGalleryScreenState extends State<FullImageGalleryScreen> {
  late final PageController _controller;
  late int _index;

  /// 확대한 동안엔 옆 그림으로 넘기지 않는다 — 글을 따라 옆으로 밀면 다음 장으로 넘어갔다
  bool _zoomed = false;

  @override
  void initState() {
    super.initState();
    _index = widget.initialIndex;
    _controller = PageController(initialPage: _index);
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final urls = widget.urls;
    return Scaffold(
      backgroundColor: Colors.black,
      appBar: AppBar(
        backgroundColor: Colors.black,
        // 앱 기본 글자·아이콘 색(검정)이 이겨 뒤로 버튼이 안 보였다
        iconTheme: const IconThemeData(color: Colors.white),
        titleTextStyle: const TextStyle(fontFamily: 'NotoSansKR', color: Colors.white, fontSize: 17, fontWeight: FontWeight.w600),
        title: Text('${_index + 1}/${urls.length}'),
      ),
      body: Column(
        children: [
          Expanded(
            child: PageView.builder(
              controller: _controller,
              physics: _zoomed ? const NeverScrollableScrollPhysics() : null,
              onPageChanged: (i) => setState(() => _index = i),
              itemCount: urls.length,
              itemBuilder: (_, i) => _ZoomImage(
                key: ValueKey(urls[i]),
                url: urls[i],
                onZoom: (z) {
                  if (z != _zoomed) setState(() => _zoomed = z);
                },
              ),
            ),
          ),
          const SafeArea(
            top: false,
            child: Padding(
              padding: EdgeInsets.symmetric(vertical: 10),
              child: Text('두 번 누르면 글씨가 커져요', style: TextStyle(color: Colors.white70, fontSize: 13)),
            ),
          ),
        ],
      ),
    );
  }
}

class _ZoomImage extends StatefulWidget {
  final String url;
  final ValueChanged<bool> onZoom;
  const _ZoomImage({super.key, required this.url, required this.onZoom});

  @override
  State<_ZoomImage> createState() => _ZoomImageState();
}

class _ZoomImageState extends State<_ZoomImage> {
  final _view = TransformationController();
  Offset _tap = Offset.zero;
  int _try = 0;

  bool get _isZoomed => _view.value.getMaxScaleOnAxis() > 1.05;

  @override
  void dispose() {
    _view.dispose();
    super.dispose();
  }

  void _toggle() {
    const scale = 2.5;
    // 누른 자리가 그대로 손가락 밑에 있게 키운다
    _view.value = _isZoomed
        ? Matrix4.identity()
        : (Matrix4.identity()
          ..translateByDouble(-_tap.dx * (scale - 1), -_tap.dy * (scale - 1), 0, 1)
          ..scaleByDouble(scale, scale, 1, 1));
    widget.onZoom(_isZoomed);
  }

  Future<void> _retry() async {
    await NetworkImage(widget.url).evict();
    if (mounted) setState(() => _try++);
  }

  @override
  Widget build(BuildContext context) => GestureDetector(
    onDoubleTapDown: (d) => _tap = d.localPosition,
    onDoubleTap: _toggle,
    // 화면 전체를 쓰게 둬야 세로로 긴 전단이 확대 뒤 좁은 폭에 갇히지 않는다
    child: InteractiveViewer(
      transformationController: _view,
      maxScale: 5,
      onInteractionEnd: (_) => widget.onZoom(_isZoomed),
      child: SizedBox.expand(
        child: Image.network(
          widget.url,
          key: ValueKey(_try),
          fit: BoxFit.contain,
          loadingBuilder: (_, child, p) =>
              p == null ? child : const Center(child: CircularProgressIndicator(color: Colors.white)),
          errorBuilder: (_, __, ___) => Center(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                const Text('그림을 불러오지 못했어요', style: TextStyle(color: Colors.white, fontSize: 15)),
                TextButton(
                  style: TextButton.styleFrom(foregroundColor: Colors.white, minimumSize: const Size(0, 48)),
                  onPressed: _retry,
                  child: const Text('다시 불러오기'),
                ),
              ],
            ),
          ),
        ),
      ),
    ),
  );
}
