import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:iljujob/data/services/job_photos.dart';
import 'package:image/image.dart' as img;

void main() {
  late Directory dir;
  setUp(() async => dir = await Directory.systemTemp.createTemp('job-photos-'));
  tearDown(() async => dir.delete(recursive: true));

  Future<File> photo(String name, int bytes, {bool jpeg = true}) async {
    final f = File('${dir.path}/$name');
    if (jpeg) {
      await f.writeAsBytes(img.encodeJpg(img.Image(width: 48, height: 64)));
    }
    final writer = await f.open(mode: FileMode.append);
    await writer.truncate(bytes);
    await writer.close();
    return f;
  }

  test('12.6MB 사진을 원본과 순서를 지켜 압축하고 인증 재시도에도 다시 보낼 수 있다', () async {
    final first = await photo('first.jpg', 1000);
    final large = await photo('large.jpg', 12600000);
    final photos = (await prepareJobPhotos([first, large]))!;
    expect(photos.first.original.path, first.path);
    expect(photos.first.compressed, isNull);
    expect(photos.last.compressed!.length, lessThan(1024 * 1024));
    expect(await large.length(), 12600000);
    for (var i = 0; i < 2; i++) {
      final part = await photos.last.part();
      expect(part.field, 'images[]');
      expect(img.decodeJpg(await part.finalize().toBytes())!.height, 64);
    }
  });
  test('읽지 못한 형식은 허용 크기 안에서 그대로 두고 합계 초과 시 빈 사진으로 올리지 않는다', () async {
    final unknown = await photo('photo.heic', 11000000, jpeg: false);
    final other = await photo('another.heic', 7000000, jpeg: false);
    expect((await prepareJobPhotos([unknown]))!.single.compressed, isNull);
    expect(await prepareJobPhotos([unknown, other]), isNull);
    expect(await prepareJobPhotos([]), isEmpty);
  });
}
