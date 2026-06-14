import 'package:flutter/material.dart';
import 'package:matrix/matrix.dart';
import '../../main.dart';
import '../../services/matrix_service.dart';

class SessionsSection extends StatefulWidget {
  const SessionsSection({super.key});

  @override
  State<SessionsSection> createState() => _SessionsSectionState();
}

class _SessionsSectionState extends State<SessionsSection> {
  List<Device>? _devices;
  bool _loading = true;
  String? _error;
  String? _editingDeviceId;
  late TextEditingController _renameController;

  @override
  void initState() {
    super.initState();
    _renameController = TextEditingController();
    _loadDevices();
  }

  @override
  void dispose() {
    _renameController.dispose();
    super.dispose();
  }

  Future<void> _loadDevices() async {
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final devices = await MatrixService.instance.client.getDevices();
      if (mounted) {
        setState(() {
          _devices = devices;
          _loading = false;
        });
      }
    } catch (e) {
      if (mounted) {
        setState(() {
          _error = 'Failed to load sessions: $e';
          _loading = false;
        });
      }
    }
  }

  IconData _deviceIcon(String? displayName) {
    final name = (displayName ?? '').toLowerCase();
    if (name.contains('android') ||
        name.contains('ios') ||
        name.contains('iphone')) {
      return Icons.phone_android;
    }
    return Icons.computer;
  }

  Widget _verificationBadge(String deviceId) {
    final client = MatrixService.instance.client;
    final userId = client.userID;
    if (userId == null) return const SizedBox.shrink();

    final userDevices = client.userDeviceKeys[userId];
    final deviceKey = userDevices?.deviceKeys[deviceId];

    if (deviceKey == null) {
      return Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(Icons.help_outline, size: 16, color: Colors.grey.shade600),
          const SizedBox(width: 4),
          Text('Unknown',
              style:
                  TextStyle(color: Colors.grey.shade600, fontSize: 12)),
        ],
      );
    }

    if (deviceKey.blocked) {
      return Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(Icons.block, size: 16, color: Colors.red.shade400),
          const SizedBox(width: 4),
          Text('Blocked',
              style:
                  TextStyle(color: Colors.red.shade400, fontSize: 12)),
        ],
      );
    }

    if (deviceKey.verified) {
      return Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(Icons.verified_user,
              size: 16, color: Colors.green.shade400),
          const SizedBox(width: 4),
          Text('Verified',
              style:
                  TextStyle(color: Colors.green.shade400, fontSize: 12)),
        ],
      );
    }

    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        Icon(Icons.shield_outlined,
            size: 16, color: Colors.orange.shade400),
        const SizedBox(width: 4),
        Text('Unverified',
            style:
                TextStyle(color: Colors.orange.shade400, fontSize: 12)),
      ],
    );
  }

  String _formatLastSeen(int? lastSeenTs) {
    if (lastSeenTs == null) return 'Unknown';
    final date = DateTime.fromMillisecondsSinceEpoch(lastSeenTs);
    final now = DateTime.now();
    final diff = now.difference(date);

    if (diff.inMinutes < 1) return 'Just now';
    if (diff.inHours < 1) return '${diff.inMinutes}m ago';
    if (diff.inDays < 1) return '${diff.inHours}h ago';
    if (diff.inDays < 30) return '${diff.inDays}d ago';
    return '${date.year}-${date.month.toString().padLeft(2, '0')}-${date.day.toString().padLeft(2, '0')}';
  }

  Future<void> _renameDevice(String deviceId) async {
    final newName = _renameController.text.trim();
    if (newName.isEmpty) return;

    try {
      await MatrixService.instance.client
          .updateDevice(deviceId, displayName: newName);
      setState(() => _editingDeviceId = null);
      _loadDevices();
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('Device renamed')),
        );
      }
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('Failed to rename device: $e')),
        );
      }
    }
  }

  void _showRemoveDeviceDialog(String deviceId) {
    final passwordController = TextEditingController();

    showDialog(
      context: context,
      builder: (dialogContext) {
        bool isLoading = false;
        String? errorText;

        return StatefulBuilder(
          builder: (dialogContext, setDialogState) {
            return AlertDialog(
              backgroundColor: AppColors.sidebar,
              title: const Text(
                'Remove Session',
                style: TextStyle(color: Colors.white),
              ),
              content: SizedBox(
                width: 400,
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      'This will sign out the session "$deviceId". You will need to enter your password to confirm.',
                      style: TextStyle(
                          color: Colors.grey.shade300, fontSize: 14),
                    ),
                    const SizedBox(height: 16),
                    TextField(
                      controller: passwordController,
                      obscureText: true,
                      style: const TextStyle(color: Colors.white),
                      onChanged: (_) => setDialogState(() {}),
                      decoration: InputDecoration(
                        labelText: 'Password',
                        labelStyle:
                            TextStyle(color: Colors.grey.shade400),
                        enabledBorder: OutlineInputBorder(
                          borderSide:
                              BorderSide(color: Colors.grey.shade700),
                        ),
                        focusedBorder: const OutlineInputBorder(
                          borderSide: BorderSide(color: Colors.white54),
                        ),
                      ),
                    ),
                    if (errorText != null) ...[
                      const SizedBox(height: 12),
                      Text(
                        errorText!,
                        style: TextStyle(
                            color: Colors.red.shade400, fontSize: 13),
                      ),
                    ],
                  ],
                ),
              ),
              actions: [
                TextButton(
                  onPressed: isLoading
                      ? null
                      : () => Navigator.pop(dialogContext),
                  child: Text(
                    'Cancel',
                    style: TextStyle(color: Colors.grey.shade400),
                  ),
                ),
                ElevatedButton(
                  onPressed:
                      (isLoading || passwordController.text.isEmpty)
                          ? null
                          : () async {
                              setDialogState(() {
                                isLoading = true;
                                errorText = null;
                              });

                              try {
                                final client =
                                    MatrixService.instance.client;
                                final userId = client.userID!;

                                try {
                                  await client.deleteDevice(
                                    deviceId,
                                    auth: AuthenticationPassword(
                                      identifier:
                                          AuthenticationUserIdentifier(
                                              user: userId),
                                      password:
                                          passwordController.text,
                                    ),
                                  );
                                } on MatrixException catch (e) {
                                  if (!e
                                      .requireAdditionalAuthentication) {
                                    rethrow;
                                  }
                                  await client.deleteDevice(
                                    deviceId,
                                    auth: AuthenticationPassword(
                                      identifier:
                                          AuthenticationUserIdentifier(
                                              user: userId),
                                      password:
                                          passwordController.text,
                                      session: e.session,
                                    ),
                                  );
                                }

                                if (dialogContext.mounted) {
                                  Navigator.pop(dialogContext);
                                }
                                _loadDevices();
                                if (mounted) {
                                  ScaffoldMessenger.of(context)
                                      .showSnackBar(
                                    const SnackBar(
                                        content:
                                            Text('Session removed')),
                                  );
                                }
                              } catch (e) {
                                setDialogState(() {
                                  isLoading = false;
                                  errorText = e is MatrixException
                                      ? e.errorMessage
                                      : 'Failed to remove session: $e';
                                });
                              }
                            },
                  style: ElevatedButton.styleFrom(
                    backgroundColor: Colors.red.shade700,
                  ),
                  child: isLoading
                      ? const SizedBox(
                          width: 16,
                          height: 16,
                          child: CircularProgressIndicator(
                            strokeWidth: 2,
                            color: Colors.white,
                          ),
                        )
                      : const Text(
                          'Remove',
                          style: TextStyle(color: Colors.white),
                        ),
                ),
              ],
            );
          },
        );
      },
    );
  }

  Widget _buildDeviceTile(Device device, bool isCurrent) {
    final isEditing = _editingDeviceId == device.deviceId;

    return Container(
      margin: const EdgeInsets.only(bottom: 1),
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
      decoration: BoxDecoration(
        color:
            isCurrent ? AppColors.inputField : const Color(0xFF2B2D31),
      ),
      child: Row(
        children: [
          Icon(
            _deviceIcon(device.displayName),
            size: 28,
            color: isCurrent ? Colors.white : Colors.grey.shade400,
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                if (isEditing)
                  Row(
                    children: [
                      Expanded(
                        child: TextField(
                          controller: _renameController,
                          autofocus: true,
                          style: const TextStyle(
                              color: Colors.white, fontSize: 14),
                          decoration: InputDecoration(
                            isDense: true,
                            contentPadding: const EdgeInsets.symmetric(
                              horizontal: 10,
                              vertical: 8,
                            ),
                            enabledBorder: OutlineInputBorder(
                              borderSide: BorderSide(
                                  color: Colors.grey.shade700),
                            ),
                            focusedBorder: const OutlineInputBorder(
                              borderSide:
                                  BorderSide(color: Colors.white54),
                            ),
                          ),
                          onSubmitted: (_) =>
                              _renameDevice(device.deviceId),
                        ),
                      ),
                      const SizedBox(width: 8),
                      IconButton(
                        icon: const Icon(Icons.check,
                            size: 18, color: Colors.green),
                        onPressed: () =>
                            _renameDevice(device.deviceId),
                        constraints: const BoxConstraints(),
                        padding: const EdgeInsets.all(4),
                      ),
                      IconButton(
                        icon: Icon(Icons.close,
                            size: 18, color: Colors.grey.shade400),
                        onPressed: () =>
                            setState(() => _editingDeviceId = null),
                        constraints: const BoxConstraints(),
                        padding: const EdgeInsets.all(4),
                      ),
                    ],
                  )
                else
                  Row(
                    children: [
                      Flexible(
                        child: Text(
                          device.displayName ?? device.deviceId,
                          style: const TextStyle(
                            color: Colors.white,
                            fontSize: 14,
                            fontWeight: FontWeight.w500,
                          ),
                          overflow: TextOverflow.ellipsis,
                        ),
                      ),
                      if (isCurrent) ...[
                        const SizedBox(width: 8),
                        Container(
                          padding: const EdgeInsets.symmetric(
                              horizontal: 6, vertical: 2),
                          decoration: BoxDecoration(
                            color: Colors.green.shade800,
                            borderRadius: BorderRadius.circular(4),
                          ),
                          child: const Text(
                            'This device',
                            style: TextStyle(
                                color: Colors.white,
                                fontSize: 10,
                                fontWeight: FontWeight.w600),
                          ),
                        ),
                      ],
                      if (isCurrent) ...[
                        const SizedBox(width: 4),
                        IconButton(
                          icon: Icon(Icons.edit,
                              size: 14, color: Colors.grey.shade500),
                          onPressed: () {
                            setState(() {
                              _editingDeviceId = device.deviceId;
                              _renameController.text =
                                  device.displayName ?? '';
                            });
                          },
                          constraints: const BoxConstraints(),
                          padding: const EdgeInsets.all(4),
                        ),
                      ],
                    ],
                  ),
                const SizedBox(height: 4),
                Text(
                  '${device.deviceId}${device.lastSeenIp != null ? ' · ${device.lastSeenIp}' : ''} · ${_formatLastSeen(device.lastSeenTs)}',
                  style:
                      TextStyle(color: Colors.grey.shade500, fontSize: 12),
                  overflow: TextOverflow.ellipsis,
                ),
              ],
            ),
          ),
          const SizedBox(width: 12),
          _verificationBadge(device.deviceId),
          if (!isCurrent) ...[
            const SizedBox(width: 12),
            IconButton(
              icon: Icon(Icons.logout,
                  size: 18, color: Colors.red.shade400),
              tooltip: 'Remove session',
              onPressed: () =>
                  _showRemoveDeviceDialog(device.deviceId),
            ),
          ],
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final client = MatrixService.instance.client;
    final currentDeviceId = client.deviceID;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        const Text(
          'Sessions',
          style: TextStyle(
            color: Colors.white,
            fontSize: 20,
            fontWeight: FontWeight.bold,
          ),
        ),
        const SizedBox(height: 8),
        Text(
          'Manage your active sessions. Your current session is highlighted.',
          style: TextStyle(color: Colors.grey.shade400, fontSize: 14),
        ),
        const SizedBox(height: 24),
        if (_loading)
          const Center(child: CircularProgressIndicator())
        else if (_error != null)
          Center(
            child: Column(
              children: [
                Text(_error!,
                    style: TextStyle(color: Colors.red.shade400)),
                const SizedBox(height: 12),
                OutlinedButton(
                  onPressed: _loadDevices,
                  child: const Text('Retry'),
                ),
              ],
            ),
          )
        else if (_devices != null) ...[
          ..._devices!
              .where((d) => d.deviceId == currentDeviceId)
              .map((d) => _buildDeviceTile(d, true)),
          ...(_devices!
                  .where((d) => d.deviceId != currentDeviceId)
                  .toList()
                ..sort((a, b) =>
                    (b.lastSeenTs ?? 0).compareTo(a.lastSeenTs ?? 0)))
              .map((d) => _buildDeviceTile(d, false)),
        ],
      ],
    );
  }
}
