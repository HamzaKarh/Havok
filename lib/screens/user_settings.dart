import 'package:flutter/material.dart';
import '../main.dart';
import '../services/matrix_service.dart';
import '../controllers/voice_controller.dart';
import '../widgets/common/nav_tile.dart';
import 'user_settings/account_section.dart';
import 'user_settings/sessions_section.dart';
import 'user_settings/encryption_section.dart';
import 'user_settings/notifications_section.dart';
import 'user_settings/blocked_users_section.dart';
import 'user_settings/integrations_section.dart';
import 'user_settings/voice_video_section.dart';

class UserSettingsPage extends StatefulWidget {
  final VoiceController? voiceController;

  const UserSettingsPage({super.key, this.voiceController});

  static Future<void> show(
      BuildContext context, VoiceController? voiceController) {
    return showGeneralDialog(
      context: context,
      barrierDismissible: true,
      barrierLabel: 'Dismiss',
      barrierColor: Colors.black87,
      transitionDuration: const Duration(milliseconds: 200),
      pageBuilder: (_, _, _) =>
          UserSettingsPage(voiceController: voiceController),
      transitionBuilder: (_, anim, _, child) => FadeTransition(
        opacity: anim,
        child: ScaleTransition(
          scale: Tween(begin: 0.95, end: 1.0).animate(anim),
          child: child,
        ),
      ),
    );
  }

  @override
  State<UserSettingsPage> createState() => _UserSettingsPageState();
}

class _UserSettingsPageState extends State<UserSettingsPage> {
  int _selectedSection = 0;

  static const _sections = [
    (icon: Icons.person_outline, label: 'My Account'),
    (icon: Icons.devices_outlined, label: 'Sessions'),
    (icon: Icons.lock_outline, label: 'Encryption'),
    (icon: Icons.notifications_outlined, label: 'Notifications'),
    (icon: Icons.voicemail_outlined, label: 'Voice & Video'),
    (icon: Icons.extension_outlined, label: 'Integrations'),
    (icon: Icons.block_outlined, label: 'Blocked Users'),
  ];

  @override
  Widget build(BuildContext context) {
    final client = MatrixService.instance.client;
    final userId = client.userID ?? '';
    final displayName = userId.split(':').first.replaceFirst('@', '');

    return Scaffold(
      backgroundColor: AppColors.background,
      body: Row(
        children: [
          Container(
            width: 220,
            color: AppColors.sidebar,
            child: Column(
              children: [
                const SizedBox(height: 32),
                Padding(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 16,
                    vertical: 8,
                  ),
                  child: Align(
                    alignment: Alignment.centerLeft,
                    child: Text(
                      'User Settings',
                      style: TextStyle(
                        color: Colors.grey.shade500,
                        fontSize: 11,
                        fontWeight: FontWeight.w700,
                        letterSpacing: 0.5,
                      ),
                    ),
                  ),
                ),
                ...List.generate(_sections.length, (i) {
                  final s = _sections[i];
                  return NavTile(
                    icon: s.icon,
                    label: s.label,
                    selected: _selectedSection == i,
                    onTap: () => setState(() => _selectedSection = i),
                  );
                }),
                const Spacer(),
                const Divider(color: Colors.white12),
                NavTile(
                  icon: Icons.logout,
                  label: 'Log Out',
                  selected: false,
                  color: Colors.red.shade400,
                  onTap: () => Navigator.pop(context),
                ),
                const SizedBox(height: 16),
              ],
            ),
          ),
          Expanded(
            child: Stack(
              children: [
                SingleChildScrollView(
                  padding: const EdgeInsets.all(40),
                  child: _buildContent(displayName, userId),
                ),
                Positioned(
                  top: 16,
                  right: 16,
                  child: IconButton(
                    icon: const Icon(Icons.close, color: Colors.white54),
                    onPressed: () => Navigator.pop(context),
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildContent(String displayName, String userId) {
    switch (_selectedSection) {
      case 0:
        return AccountSection(displayName: displayName, userId: userId);
      case 1:
        return const SessionsSection();
      case 2:
        return const EncryptionSection();
      case 3:
        return const NotificationsSection();
      case 4:
        return VoiceVideoSection(voiceController: widget.voiceController);
      case 5:
        return const IntegrationsSection();
      case 6:
        return const BlockedUsersSection();
      default:
        return const SizedBox.shrink();
    }
  }
}
