import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';

// 광고 배너 이미지(1600×400) — 올린 사진을 가로로 맞춰 자르거나 글자로 만든다(웹 src/lib/adImage.js와 같은 모양)
const _w = 1600.0, _h = 400.0;
const adColors = [('남색', Color(0xFF1F3A5F)), ('초록', Color(0xFF1E5B45)), ('갈색', Color(0xFF6B4226)), ('검정', Color(0xFF191F28))];

Future<Uint8List> _png(void Function(Canvas) paint) async {
  final rec = ui.PictureRecorder();
  paint(Canvas(rec));
  final pic = rec.endRecording();
  final img = await pic.toImage(_w.toInt(), _h.toInt());
  final data = await img.toByteData(format: ui.ImageByteFormat.png);
  pic.dispose();
  img.dispose();
  return data!.buffer.asUint8List();
}

// ponytail: 가운데만 자른다. 위치를 옮기고 싶다는 사장님이 나오면 그때 끌어서 맞추기
Future<Uint8List> adPhotoBanner(Uint8List bytes) async {
  final codec = await ui.instantiateImageCodec(bytes);
  final img = (await codec.getNextFrame()).image;
  final iw = img.width.toDouble(), ih = img.height.toDouble();
  final sw = iw / ih > _w / _h ? ih * _w / _h : iw, sh = sw * _h / _w;
  final out = await _png((c) {
    c.drawColor(Colors.white, BlendMode.src); // 투명 PNG가 검게 나오지 않게
    c.drawImageRect(
      img,
      Rect.fromCenter(center: Offset(iw / 2, ih / 2), width: sw, height: sh),
      const Rect.fromLTWH(0, 0, _w, _h),
      Paint()..filterQuality = FilterQuality.high,
    );
  });
  img.dispose();
  codec.dispose();
  return out;
}

Future<Uint8List> adTextBanner(String title, String sub, Color color) => _png((c) {
  c.drawColor(color, BlendMode.src);
  void line(String text, double size, FontWeight weight, double y) {
    late TextPainter p;
    for (var px = size; ; px -= 4) {
      p = TextPainter(
        text: TextSpan(
          text: text,
          style: TextStyle(fontFamily: 'NotoSansKR', fontSize: px, fontWeight: weight, color: Colors.white),
        ),
        textDirection: TextDirection.ltr,
        maxLines: 1,
      )..layout();
      if (px <= 30 || p.width <= _w - 180) break;
    }
    p.paint(c, Offset(90, y - p.height / 2));
    p.dispose();
  }

  final t = title.trim(), s = sub.trim();
  line(t, 104, FontWeight.w800, s.isEmpty ? _h / 2 : 165);
  if (s.isNotEmpty) line(s, 66, FontWeight.w500, 275);
});
