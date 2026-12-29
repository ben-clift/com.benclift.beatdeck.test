/// What song a file is, ignoring the ways two copies of it are named
/// differently: track numbers, key and tempo tags, "(Original Mix)", website
/// tags, spacing and punctuation. Edits and remixes stay different songs.
String songKey(String fileName) {
  var s = fileName.toLowerCase();
  s = s.replaceFirst(RegExp(r'\.(flac|mp3|m4a|aac|wav|ogg|opus|aiff?)$'), '');
  s = s.replaceFirst(RegExp(r'^\s*\d{1,3}\s*[.\-_)]\s*'), ''); // "04. ", "09-"
  s = s.replaceAll(RegExp(r'www\.[a-z0-9\-]+\.[a-z]{2,4}'), ' ');
  s = s.replaceAll(RegExp(r'[(\[]\s*(original mix|original|intro clean|clean|dirty)\s*[)\]]'), ' ');
  // Tags at the end: "- 8A - 123.0", " 133", "(128 bpm)".
  final tail = RegExp(r'[\s\-_(\[]+(\d{1,2}[ab]|\d{2,3}(\.\d+)?(\s*bpm)?)[)\]]?\s*$');
  while (tail.hasMatch(s)) {
    s = s.replaceFirst(tail, '');
  }
  final key = s.replaceAll(RegExp(r'[^a-z0-9\u00c0-\u024f\u3040-\u30ff\u4e00-\u9fff]+'), '');
  return key.isEmpty ? fileName.toLowerCase() : key;
}
