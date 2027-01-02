/// A track name as you would want to read it: no file ending, track number,
/// underscores or key-and-tempo tail. For the screen only; files keep their
/// names.
String tidyName(String name, {String artist = ''}) {
  var t = name.trim().replaceFirst(RegExp(r'\.(flac|mp3|m4a|wav|ogg|opus|aiff?)$', caseSensitive: false), '');
  final underscored = t.contains('_') && !t.contains(' ');
  // "01-", "08. ", "3) " or "06 "; a band like "311 - " or "99 Luftballons" stays.
  t = t.replaceFirst(RegExp(r'^(0\d{1,2}\s*([.\-_)]\s*|\s+)|\d{1,3}([.)_]\s*|-(?=\D)))'), '');
  t = t.replaceFirst(RegExp(r'\s*-\s*\d{1,2}[AB]\s*-\s*\d{2,3}$'), '');
  if (underscored) t = t.replaceAll('-', ' - ');
  t = t.replaceAll('_', ' ').replaceAll(RegExp(r'\s+'), ' ').trim();
  final by = artist.trim().toLowerCase();
  if (by.isNotEmpty && t.toLowerCase().startsWith('$by - ')) t = t.substring(by.length + 3);
  if (t == t.toLowerCase()) {
    t = t.replaceAllMapped(RegExp(r'(^|[\s(\[])([a-z])'), (m) => '${m[1]}${m[2]!.toUpperCase()}');
  }
  return t.isEmpty ? name : t;
}
