import 'package:flutter/foundation.dart';
import 'package:matrix/matrix.dart';

class ThreadController extends ChangeNotifier {
  String? _threadRootEventId;
  Room? _threadRoom;

  String? get threadRootEventId => _threadRootEventId;
  Room? get threadRoom => _threadRoom;
  bool get isThreadOpen => _threadRootEventId != null;

  void openThread(Room room, String rootEventId) {
    if (_threadRootEventId == rootEventId && _threadRoom?.id == room.id) return;
    _threadRoom = room;
    _threadRootEventId = rootEventId;
    notifyListeners();
  }

  void closeThread() {
    if (_threadRootEventId == null) return;
    _threadRootEventId = null;
    _threadRoom = null;
    notifyListeners();
  }
}
