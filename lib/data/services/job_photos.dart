import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:http/http.dart' as http;
import 'package:image/image.dart' as img;

const _mib = 1024 * 1024;
const _limit = 15 * _mib;
const _target = 9 * _mib;

/// 인증 갱신 후 같은 사진을 다시 첨부할 수 있게 요청마다 스트림을 새로 만든다.
class JobPhoto {
  final File original;
  final Uint8List? compressed;
  const JobPhoto(this.original, [this.compressed]);

  Future<http.MultipartFile> part() async {
    final bytes = compressed;
    if (bytes == null) {
      return http.MultipartFile.fromPath('images[]', original.path);
    }
    return http.MultipartFile.fromBytes(
      'images[]',
      bytes,
      filename: 'photo.jpg',
    );
  }
}

// 픽커가 이미 줄인 사진은 그대로 쓴다. 큰 묶음에서만 한 장씩 별도 작업으로 처리한다.
// 애니메이션, 지원하지 않는 형식, 과도하게 큰 사진은 원본을 바꾸지 않는다.
Uint8List? _shrink(String path) {
  try {
    final bytes = File(path).readAsBytesSync();
    final decoder = img.findDecoderForData(bytes);
    if (decoder is! img.JpegDecoder && decoder is! img.PngDecoder) return null;
    final info = decoder!.startDecode(bytes);
    if (info == null ||
        info.numFrames > 1 ||
        info.width * info.height > 16000000) {
      return null;
    }
    final frame = decoder.decodeFrame(0);
    if (frame == null) return null;
    final oriented = img.bakeOrientation(frame);
    final longest =
        oriented.width > oriented.height ? oriented.width : oriented.height;
    final small =
        longest <= 1440
            ? oriented
            : img.copyResize(
              oriented,
              width: oriented.width >= oriented.height ? 1440 : null,
              height: oriented.height > oriented.width ? 1440 : null,
            );
    final jpg = img.encodeJpg(small, quality: 80);
    return jpg.length < bytes.length ? jpg : null;
  } on Exception {
    return null;
  }
}

/// null은 압축해도 한도를 넘은 경우. 사용자가 빼지 않은 사진을 임의로 누락하지 않는다.
Future<List<JobPhoto>?> prepareJobPhotos(List<File> files) async {
  final photos = files.map((file) => JobPhoto(file)).toList();
  final sizes = await Future.wait(photos.map((p) => p.original.length()));
  var total = sizes.fold<int>(0, (sum, n) => sum + n);
  if (total <= _target) return photos;
  final order = List.generate(photos.length, (i) => i)
    ..sort((a, b) => sizes[b].compareTo(sizes[a]));
  for (final i in order) {
    if (total <= _target || sizes[i] < 512 * 1024) break;
    if (sizes[i] > 32 * _mib) return null;
    final file = photos[i].original;
    final smaller = await compute(_shrink, file.path);
    if (smaller != null) {
      photos[i] = JobPhoto(file, smaller);
      total -= sizes[i] - smaller.length;
    }
  }
  return total > _limit ? null : photos;
}
