import 'package:matrix/matrix.dart';

const _kFavoritesAccountDataType = 'io.havok.favorite_contacts';

List<String> readFavoriteContacts(Client client) {
  final raw = client.accountData[_kFavoritesAccountDataType];
  if (raw == null) return [];
  final list = raw.content['contacts'];
  if (list is List) return List<String>.from(list);
  return [];
}

Future<void> _writeFavorites(Client client, List<String> contacts) async {
  await client.setAccountData(
    client.userID!,
    _kFavoritesAccountDataType,
    {'contacts': contacts},
  );
}

Future<void> addFavoriteContact(Client client, String userId) async {
  final favorites = readFavoriteContacts(client);
  if (favorites.contains(userId)) return;
  favorites.add(userId);
  await _writeFavorites(client, favorites);
}

Future<void> removeFavoriteContact(Client client, String userId) async {
  final favorites = readFavoriteContacts(client);
  if (!favorites.remove(userId)) return;
  await _writeFavorites(client, favorites);
}

bool isFavoriteContact(Client client, String userId) {
  return readFavoriteContacts(client).contains(userId);
}

Future<void> toggleFavoriteContact(Client client, String userId) async {
  if (isFavoriteContact(client, userId)) {
    await removeFavoriteContact(client, userId);
  } else {
    await addFavoriteContact(client, userId);
  }
}
