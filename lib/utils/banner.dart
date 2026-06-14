import 'package:flutter/painting.dart';
import 'package:matrix/matrix.dart';
import 'avatar.dart';

const _kBannerAccountDataType = 'io.havok.profile_banner';

/// Generate a unique gradient from a user ID hash.
List<Color> bannerColorsForUser(String userId) {
  final hash = userId.codeUnits.fold<int>(0, (h, c) => h * 31 + c);
  final hue1 = (hash.abs() % 360).toDouble();
  final hue2 = ((hash.abs() ~/ 360) % 360).toDouble();
  return [
    HSLColor.fromAHSL(1, hue1, 0.5, 0.3).toColor(),
    HSLColor.fromAHSL(1, hue2, 0.4, 0.2).toColor(),
  ];
}

/// Read the current user's banner mxc URL from account data.
String? readOwnBannerMxc(Client client) {
  final raw = client.accountData[_kBannerAccountDataType];
  if (raw == null) return null;
  final url = raw.content['url'] as String?;
  return (url != null && url.isNotEmpty) ? url : null;
}

/// Save a banner mxc URL to account data.
Future<void> setBannerMxc(Client client, String? mxcUrl) async {
  await client.setAccountData(
    client.userID!,
    _kBannerAccountDataType,
    {'url': mxcUrl ?? ''},
  );
}

/// Resolve a banner mxc URL to an authenticated NetworkImage.
Future<NetworkImage?> resolveBannerImage(
    String? mxcUrl, Client client) async {
  if (mxcUrl == null || mxcUrl.isEmpty) return null;
  final uri = Uri.tryParse(mxcUrl);
  if (uri == null) return null;
  return resolveAvatarImage(uri, client, width: 680, height: 240);
}
