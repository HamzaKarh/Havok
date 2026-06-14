import 'dart:convert';

import 'package:crypto/crypto.dart';
import 'package:livekit_client/livekit_client.dart' show RemoteParticipant;
import 'package:matrix/matrix.dart';

/// MSC3401 voice-membership state event type. Centralised so a typo can't
/// silently break voice presence across the codebase.
const String kCallMemberEventType = 'org.matrix.msc3401.call.member';

/// The localpart of a Matrix user ID: `@alice:example.org` → `alice`.
String mxidLocalpart(String mxid) =>
    mxid.split(':').first.replaceFirst('@', '');

/// All LiveKit `identity` variants a member could be published under. lk-jwt
/// hashes `sha256("<mxid>|<deviceId>|<memberId>")` and encodes the digest as
/// unpadded base64 — but the upstream uses standard base64 while some
/// deployments emit base64url. Legacy hex-sha256(memberId) is kept for older
/// token servers, and the raw memberId is the bare-mxid fallback.
class LkIdentityVariants {
  /// Raw `<mxid>_<deviceId>` — bare-mxid fallback some token servers use as-is.
  final String memberId;
  final String legacyHex;
  final String lkStd;
  final String lkUrl;

  const LkIdentityVariants({
    required this.memberId,
    required this.legacyHex,
    required this.lkStd,
    required this.lkUrl,
  });

  RemoteParticipant? lookup(Map<String, RemoteParticipant> byIdentity) =>
      byIdentity[memberId] ??
      byIdentity[legacyHex] ??
      byIdentity[lkStd] ??
      byIdentity[lkUrl];

  bool matches(String identity) =>
      identity == memberId ||
      identity == legacyHex ||
      identity == lkStd ||
      identity == lkUrl;
}

LkIdentityVariants lkIdentityVariants(
  String userId,
  String deviceId,
  String memberId,
) {
  final legacyHex = sha256.convert(utf8.encode(memberId)).toString();
  // Official lk-jwt-service (SFURequest path) hashes the JSON-marshaled
  // [userId, deviceId, memberId] tuple. jsonEncode matches Go's
  // json.Marshal output for plain ASCII strings without escapable chars,
  // which is the case for mxids, device IDs and our memberId format.
  final lkInput = jsonEncode([userId, deviceId, memberId]);
  final lkBytes = sha256.convert(utf8.encode(lkInput)).bytes;
  final lkStd = base64.encode(lkBytes).replaceAll('=', '');
  final lkUrl = base64Url.encode(lkBytes).replaceAll('=', '');
  return LkIdentityVariants(
    memberId: memberId,
    legacyHex: legacyHex,
    lkStd: lkStd,
    lkUrl: lkUrl,
  );
}

/// One active voice membership: a Matrix user joined on a specific device,
/// optionally paired with the LiveKit participant carrying their live state
/// (mute, speaking, video). Name and avatar always come from Matrix so they
/// render correctly even when the LiveKit identity hash doesn't match.
class VoiceMember {
  final User user;
  final String memberId;
  final RemoteParticipant? lkParticipant;

  VoiceMember({
    required this.user,
    required this.memberId,
    required this.lkParticipant,
  });

  String get displayName => user.displayName ?? mxidLocalpart(user.id);
}

/// Build the list of remote voice members from MSC3401 state, attaching the
/// matching LiveKit RemoteParticipant when one exists. The local user is
/// excluded — call sites render their own tile separately.
List<VoiceMember> buildVoiceMembers(
  Room room,
  List<RemoteParticipant> lkParticipants, {
  required String localUserId,
}) {
  final now = DateTime.now().millisecondsSinceEpoch;
  final byIdentity = <String, RemoteParticipant>{
    for (final p in lkParticipants) p.identity: p,
  };
  final members = <VoiceMember>[];
  final seen = <String>{};

  final states = room.states[kCallMemberEventType];
  if (states == null) return members;

  for (final event in states.values) {
    if (event.senderId == localUserId) continue;
    final memberships = event.content['memberships'] as List<dynamic>?;
    if (memberships == null) continue;
    for (final m in memberships) {
      if (m is! Map) continue;
      final rawTs = m['expires_ts'];
      final expiresTs = rawTs is int ? rawTs : null;
      if (expiresTs == null || expiresTs <= now) continue;
      final deviceId = m['device_id'] as String?;
      if (deviceId == null) continue;
      final memberId = '${event.senderId}_$deviceId';
      if (!seen.add(memberId)) continue;
      final lk = lkIdentityVariants(event.senderId, deviceId, memberId)
          .lookup(byIdentity);
      members.add(VoiceMember(
        user: room.unsafeGetUserFromMemoryOrFallback(event.senderId),
        memberId: memberId,
        lkParticipant: lk,
      ));
    }
  }
  return members;
}

/// Find the LiveKit RemoteParticipant in [lkParticipants] that corresponds to
/// the Matrix user [userId] in [room], by matching against the LK identity
/// hashes derived from each active MSC3401 membership. Returns null when the
/// user has no active membership or none of their devices match a connected LK
/// participant (e.g. local user isn't joined to the same LiveKit room).
RemoteParticipant? findLkParticipantForUser(
  Room room,
  String userId,
  List<RemoteParticipant> lkParticipants,
) {
  final now = DateTime.now().millisecondsSinceEpoch;
  final states = room.states[kCallMemberEventType];
  if (states == null) return null;
  final byIdentity = <String, RemoteParticipant>{
    for (final p in lkParticipants) p.identity: p,
  };
  for (final event in states.values) {
    if (event.senderId != userId) continue;
    final memberships = event.content['memberships'] as List<dynamic>?;
    if (memberships == null) continue;
    for (final m in memberships) {
      if (m is! Map) continue;
      final rawTs = m['expires_ts'];
      final expiresTs = rawTs is int ? rawTs : null;
      if (expiresTs == null || expiresTs <= now) continue;
      final deviceId = m['device_id'] as String?;
      if (deviceId == null) continue;
      final memberId = '${userId}_$deviceId';
      final hit = lkIdentityVariants(userId, deviceId, memberId)
          .lookup(byIdentity);
      if (hit != null) return hit;
    }
  }
  return null;
}

/// Inverse of [findLkParticipantForUser]: given a LiveKit participant identity
/// hash, find which Matrix user (mxid) it belongs to within [room]'s active
/// MSC3401 memberships. Returns null if no active membership produces the
/// given identity.
String? findUserIdForLkParticipant(Room room, String lkIdentity) {
  final now = DateTime.now().millisecondsSinceEpoch;
  final states = room.states[kCallMemberEventType];
  if (states == null) return null;
  for (final event in states.values) {
    final memberships = event.content['memberships'] as List<dynamic>?;
    if (memberships == null) continue;
    for (final m in memberships) {
      if (m is! Map) continue;
      final rawTs = m['expires_ts'];
      final expiresTs = rawTs is int ? rawTs : null;
      if (expiresTs == null || expiresTs <= now) continue;
      final deviceId = m['device_id'] as String?;
      if (deviceId == null) continue;
      final memberId = '${event.senderId}_$deviceId';
      final variants =
          lkIdentityVariants(event.senderId, deviceId, memberId);
      if (variants.matches(lkIdentity)) return event.senderId;
    }
  }
  return null;
}

/// True when [user] has at least one active membership in [room] whose
/// `io.havok.deafened` flag is set. Read from `org.matrix.msc3401.call.member`
/// state so it works for any participant the local user can see, including
/// those they aren't connected to via LiveKit.
bool isUserDeafenedInRoom(Room room, String userId) {
  final now = DateTime.now().millisecondsSinceEpoch;
  final states = room.states[kCallMemberEventType];
  if (states == null) return false;
  for (final event in states.values) {
    if (event.senderId != userId) continue;
    final memberships = event.content['memberships'] as List<dynamic>?;
    if (memberships == null) continue;
    for (final m in memberships) {
      if (m is! Map) continue;
      final rawTs = m['expires_ts'];
      final expiresTs = rawTs is int ? rawTs : null;
      if (expiresTs == null || expiresTs <= now) continue;
      if (m['io.havok.deafened'] == true) return true;
    }
  }
  return false;
}

/// Reads org.matrix.msc3401.call.member state events to get
/// who is currently in a voice room — works without being connected
List<User> getVoiceParticipants(Room room) {
  final now = DateTime.now().millisecondsSinceEpoch;
  final participants = <User>[];

  // Each user in voice has a state event with their mxid as the state key
  final states = room.states[kCallMemberEventType];
  if (states == null) return [];

  for (final event in states.values) {
    // memberships is the array of active sessions for this user
    final memberships = event.content['memberships'] as List<dynamic>?;
    if (memberships == null || memberships.isEmpty) continue;

    // Check if any membership is still active (not expired)
    final isActive = memberships.any((m) {
      final rawTs = m['expires_ts'];
      final expiresTs = rawTs is int ? rawTs : null;
      if (expiresTs == null) return false;
      return expiresTs > now; // expired memberships mean user left
    });

    if (!isActive) continue;

    final user = room.unsafeGetUserFromMemoryOrFallback(event.senderId);
    participants.add(user);
  }

  return participants;
}
