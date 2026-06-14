import 'package:flutter/material.dart';
import '../../services/matrix_service.dart';

class BlockedUsersSection extends StatefulWidget {
  const BlockedUsersSection({super.key});

  @override
  State<BlockedUsersSection> createState() => _BlockedUsersSectionState();
}

class _BlockedUsersSectionState extends State<BlockedUsersSection> {
  List<String> _blockedUsers = [];
  final Set<String> _unblocking = {};

  @override
  void initState() {
    super.initState();
    _blockedUsers =
        List<String>.from(MatrixService.instance.client.ignoredUsers);
  }

  Future<void> _unblockUser(String userId) async {
    setState(() => _unblocking.add(userId));
    try {
      await MatrixService.instance.client.unignoreUser(userId);
      if (mounted) {
        setState(() {
          _blockedUsers =
              List<String>.from(MatrixService.instance.client.ignoredUsers);
          _unblocking.remove(userId);
        });
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('Unblocked $userId')),
        );
      }
    } catch (e) {
      if (mounted) {
        setState(() => _unblocking.remove(userId));
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('Failed to unblock: $e')),
        );
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        const Text(
          'Blocked Users',
          style: TextStyle(
            color: Colors.white,
            fontSize: 20,
            fontWeight: FontWeight.bold,
          ),
        ),
        const SizedBox(height: 8),
        Text(
          'Blocked users cannot send you messages or invites. You will not see their messages in rooms.',
          style: TextStyle(color: Colors.grey.shade400, fontSize: 14),
        ),
        const SizedBox(height: 24),
        if (_blockedUsers.isEmpty)
          Center(
            child: Padding(
              padding: const EdgeInsets.symmetric(vertical: 40),
              child: Column(
                children: [
                  Icon(Icons.check_circle_outline,
                      size: 48, color: Colors.grey.shade600),
                  const SizedBox(height: 12),
                  Text(
                    'No blocked users',
                    style:
                        TextStyle(color: Colors.grey.shade500, fontSize: 14),
                  ),
                ],
              ),
            ),
          )
        else
          for (final userId in _blockedUsers)
            _buildUserTile(userId),
      ],
    );
  }

  Widget _buildUserTile(String userId) {
    final isUnblocking = _unblocking.contains(userId);
    return Container(
      margin: const EdgeInsets.only(bottom: 1),
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
      decoration: const BoxDecoration(
        color: Color(0xFF2B2D31),
      ),
      child: Row(
        children: [
          CircleAvatar(
            radius: 18,
            backgroundColor: const Color(0xFF7F1D1D),
            child: Text(
              userId.replaceFirst('@', '')[0].toUpperCase(),
              style: const TextStyle(
                color: Colors.white,
                fontSize: 13,
                fontWeight: FontWeight.bold,
              ),
            ),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Text(
              userId,
              style: const TextStyle(
                color: Colors.white,
                fontSize: 14,
              ),
              overflow: TextOverflow.ellipsis,
            ),
          ),
          const SizedBox(width: 12),
          isUnblocking
              ? const SizedBox(
                  width: 20,
                  height: 20,
                  child: CircularProgressIndicator(
                    strokeWidth: 2,
                    color: Colors.white54,
                  ),
                )
              : TextButton(
                  onPressed: () => _unblockUser(userId),
                  style: TextButton.styleFrom(
                    foregroundColor: Colors.red.shade400,
                    padding: const EdgeInsets.symmetric(
                        horizontal: 12, vertical: 6),
                  ),
                  child: const Text('Unblock'),
                ),
        ],
      ),
    );
  }
}
