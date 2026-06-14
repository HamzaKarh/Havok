import 'package:flutter/painting.dart';
import 'package:matrix/matrix.dart';

final _cache = <String, NetworkImage>{};

/// First character of [displayName] uppercased, or `?` when empty. Used as the
/// fallback inside CircleAvatars when no image is available.
String avatarInitial(String displayName) =>
    displayName.isNotEmpty ? displayName[0].toUpperCase() : '?';

/// Resolve an mxc:// avatar URL to an authenticated [NetworkImage].
/// Returns null if [mxcUrl] is null or can't be resolved to an HTTP URL.
/// Results are cached by (mxcUrl, size) to avoid redundant resolution.
Future<NetworkImage?> resolveAvatarImage(
  Uri? mxcUrl,
  Client client, {
  int size = 64,
  int? width,
  int? height,
}) async {
  if (mxcUrl == null) return null;

  final w = width ?? size;
  final h = height ?? size;
  final key = '${mxcUrl}_${w}x$h';

  final cached = _cache[key];
  if (cached != null) return cached;

  final resolved = await mxcUrl.getThumbnailUri(
    client,
    width: w,
    height: h,
  );
  if (resolved.scheme != 'http' && resolved.scheme != 'https') return null;
  final image = NetworkImage(
    resolved.toString(),
    headers: {'authorization': 'Bearer ${client.accessToken}'},
  );
  _cache[key] = image;
  return image;
}
