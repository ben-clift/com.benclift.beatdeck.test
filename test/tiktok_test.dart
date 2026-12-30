import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:sidedeck/suggest/tiktok.dart';

String page(Map music) => '<html><script id="__UNIVERSAL_DATA_FOR_REHYDRATION__" type="application/json">'
    '${jsonEncode({
          '__DEFAULT_SCOPE__': {
            'webapp.video-detail': {
              'itemInfo': {
                'itemStruct': {'desc': 'what a tune', 'music': music}
              }
            }
          }
        })}</script></html>';

void main() {
  test('reads the song from a post', () {
    final t = TikTok.parse(page({'title': 'Strobe', 'authorName': 'deadmau5', 'original': false}))!;
    expect((t.artist, t.title, t.original), ('deadmau5', 'Strobe', false));
  });

  test("knows the poster's own sound has no song name", () {
    expect(TikTok.parse(page({'title': 'original sound', 'authorName': 'tiff'}))!.original, isTrue);
    expect(TikTok.parse('<html></html>'), isNull);
  });

  test('makes a tag page from a genre', () {
    expect(TikTok.tagPage('Drum & bass'), 'https://www.tiktok.com/tag/drumandbass');
    expect(TikTok.tagPage(''), 'https://www.tiktok.com/tag/newmusic');
  });
}
