import 'package:booru_clients/gelbooru.dart';
import 'package:booru_clients/src/gelbooru_v2/parsers/rb_parsers.dart';
import 'package:dio/dio.dart';
import 'package:test/test.dart';

const _md5 = 'dcb5c0ce9ec0bf74a6930608985f4719';

void main() {
  Response<dynamic> page(String html) =>
      Response(requestOptions: RequestOptions(), data: html);

  PostV2Dto? parse(String media) => parseRbPostHtml(
    page('''
<html><head><meta name="rating" content="adult"></head><body>
<div class="container">$media</div>
<form><textarea name="tags">tag_a tag_b</textarea>
<input type="hidden" name="id" value="42"></form></body></html>'''),
    const {'baseUrl': 'https://realbooru.com'},
  );

  test('gets the real file from the page of a post', () {
    const image = 'https://realbooru.com//images/dc/b5/$_md5.jpeg';
    final listed = parseRbPostsHtml(
      page(
        '<div class="thumb"><a id="p42" href="#"><img '
        'src="https://realbooru.com/thumbnails/dc/b5/thumbnail_$_md5.jpg" '
        'title="tag_a tag_b"></a></div>',
      ),
      const {},
    ).posts.single;
    // The listing can't tell what kind of file it is.
    expect(listed.fileUrl, endsWith('.jpg'));

    final full = parse('<img id="image" src="$image">');
    expect(full?.id, listed.id);
    expect(full?.hash, listed.hash);
    expect(full?.fileUrl, image);
    expect(full?.tags, 'tag_a tag_b');
  });

  test('gets videos too', () {
    const video = 'https://realbooru.com//images/dc/b5/$_md5.mp4';
    final full = parse(
      '<video id="gelcomVideoPlayer"><source src="$video"></video>',
    );
    expect(full?.fileUrl, video);
  });
}
