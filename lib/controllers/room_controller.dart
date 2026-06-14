import 'package:flutter/foundation.dart';
import 'package:matrix/matrix.dart';

class RoomController extends ChangeNotifier {
  Room? _selectedRoom;

  Room? get selectedRoom => _selectedRoom;

  void selectRoom(Room room) {
    if (_selectedRoom?.id == room.id) return; // avoid unnecessary rebuild
    _selectedRoom = room;
    notifyListeners();
  }

  void clearSelection() {
    if (_selectedRoom == null) return;
    _selectedRoom = null;
    notifyListeners();
  }
}
