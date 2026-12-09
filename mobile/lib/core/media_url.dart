import 'api_client.dart' show kBaseUrl;

/// Turns a photo address from the API into one the phone can load (SCRUM-17).
///
/// The hosted API stores photos in Supabase and returns full `https://...` URLs. A laptop backend with
/// `IMAGE_STORE=local` returns server-relative paths like `/media/posts/abc.jpg`, which only work with the
/// server's address in front. Returns null when there is no photo.
String? mediaUrl(String? url, {String base = kBaseUrl}) {
  if (url == null || url.trim().isEmpty) return null;
  final u = url.trim();
  if (u.startsWith('http://') || u.startsWith('https://')) return u;
  final root = base.endsWith('/') ? base.substring(0, base.length - 1) : base;
  return u.startsWith('/') ? '$root$u' : '$root/$u';
}
