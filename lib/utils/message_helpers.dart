import 'package:matrix/matrix.dart';

String formatMessageTime(DateTime time) {
  return '${time.hour}:${time.minute.toString().padLeft(2, '0')}';
}

String? resolveImageUrl(Event event, Client client) {
  final uri = event.attachmentMxcUrl;
  if (uri == null) return null;

  if (uri.scheme == 'https' || uri.scheme == 'http') {
    return uri.toString();
  }

  if (uri.scheme == 'mxc') {
    // ignore: deprecated_member_use
    final downloadUri = uri.getDownloadLink(client);
    final result = downloadUri.toString();
    return result.isNotEmpty ? result : null;
  }

  return null;
}

bool isDisplayableMessage(Event e) {
  return e.type == EventTypes.Message &&
      (e.messageType == MessageTypes.Text ||
          e.messageType == MessageTypes.Notice ||
          e.messageType == MessageTypes.Image ||
          e.messageType == MessageTypes.BadEncrypted);
}

bool isStateEvent(Event e) {
  return e.type != EventTypes.Message &&
      e.type != EventTypes.Sticker &&
      e.type != EventTypes.Encrypted &&
      EventLocalizations.localizationsMap.containsKey(e.type);
}


String pluralReplies(int count) {
  return '$count ${count == 1 ? 'reply' : 'replies'}';
}
