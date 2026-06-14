import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:http/http.dart' as http;
import 'package:matrix/matrix.dart' as matrix;

class LiveKitCredentials {
  final String url;
  final String jwt;

  LiveKitCredentials({required this.url, required this.jwt});
}

// Fix #6: Make liveKit non-nullable since it's always force-unwrapped
Future<LiveKitCredentials> fetchVoiceCredentials({
  required matrix.Client client,
  required matrix.LiveKitBackend liveKit,
  required String roomId,
}) async {
  final jwtUrl = liveKit.livekitServiceUrl.toString();
  final userId = client.userID;
  final deviceId = client.deviceID ?? 'FLUTTER_CLIENT';

  if (userId == null) {
    throw Exception('Cannot fetch voice credentials: not logged in');
  }

  final openIdToken = await client.requestOpenIdToken(
    userId,
    <String, Object?>{},
  );

  // /get_token requires a unique member "id" — use the foci membership format
  // This is the MatrixRTC membership ID, typically: userId + "_" + deviceId
  final memberId = '${userId}_$deviceId';

  final body = jsonEncode({
    'room_id': roomId,
    'slot_id': 'm.call',
    'openid_token': {
      'access_token': openIdToken.accessToken,
      'token_type': 'Bearer',
      'matrix_server_name': userId.split(':').last,
      'expires_in': 3600,
    },
    'member': {
      'id': memberId,
      'claimed_user_id': userId,
      'claimed_device_id': deviceId,
    },
  });

  // Fix #14: Don't log full request body with tokens
  if (kDebugMode) {
    debugPrint('POST $jwtUrl/get_token for room $roomId');
  }

  // Fix #22: Add timeout to HTTP request
  final response = await http
      .post(
        Uri.parse('$jwtUrl/get_token'),
        headers: {'Content-Type': 'application/json'},
        body: body,
      )
      .timeout(const Duration(seconds: 10));

  if (response.statusCode != 200) {
    throw Exception(
      'Failed to fetch LiveKit credentials: ${response.statusCode}',
    );
  }

  // Fix #7: Validate JSON response
  final result = jsonDecode(response.body) as Map<String, dynamic>;
  final url = result['url'] as String?;
  final jwt = result['jwt'] as String?;
  if (url == null || jwt == null) {
    throw Exception('Missing url or jwt in LiveKit response');
  }

  return LiveKitCredentials(url: url, jwt: jwt);
}
