import 'package:flutter/material.dart';
import 'package:matrix/matrix.dart';

bool canEditRoomState(Room room) {
  final plEvent = room.getState(EventTypes.RoomPowerLevels);
  final stateDefault =
      (plEvent?.content['state_default'] as num?)?.toInt() ?? 50;
  return room.ownPowerLevel >= stateDefault;
}

Future<Map<String, Object?>> fetchPowerLevels(Room room) async {
  final result = await room.client.getRoomStateWithKey(
    room.id,
    EventTypes.RoomPowerLevels,
    '',
  );
  return Map<String, Object?>.from(result);
}

class SectionInfo {
  final IconData icon;
  final String label;

  const SectionInfo({required this.icon, required this.label});
}
