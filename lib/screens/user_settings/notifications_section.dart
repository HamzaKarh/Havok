import 'package:flutter/material.dart';
import '../../main.dart';
import '../../services/notification_service.dart';

class NotificationsSection extends StatefulWidget {
  const NotificationsSection({super.key});

  @override
  State<NotificationsSection> createState() => _NotificationsSectionState();
}

class _NotificationsSectionState extends State<NotificationsSection> {
  bool _enabled = NotificationService.instance.enabled;
  bool _soundEnabled = NotificationService.instance.soundEnabled;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.all(24),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const Text(
            'Notifications',
            style: TextStyle(
              color: Colors.white,
              fontSize: 20,
              fontWeight: FontWeight.bold,
            ),
          ),
          const SizedBox(height: 24),
          Container(
            padding:
                const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
            decoration: BoxDecoration(
              color: AppColors.sidebar,
              borderRadius: BorderRadius.circular(8),
            ),
            child: Column(
              children: [
                SwitchListTile(
                  title: const Text(
                    'Enable notifications',
                    style: TextStyle(color: Colors.white),
                  ),
                  subtitle: Text(
                    'Show desktop notifications for new messages',
                    style: TextStyle(
                        color: Colors.grey.shade400, fontSize: 13),
                  ),
                  value: _enabled,
                  activeTrackColor: AppColors.accent,
                  onChanged: (value) {
                    setState(() => _enabled = value);
                    NotificationService.instance.setEnabled(value);
                  },
                ),
                Divider(color: Colors.grey.shade800, height: 1),
                SwitchListTile(
                  title: const Text(
                    'Notification sound',
                    style: TextStyle(color: Colors.white),
                  ),
                  subtitle: Text(
                    'Play a sound when a notification arrives',
                    style: TextStyle(
                        color: Colors.grey.shade400, fontSize: 13),
                  ),
                  value: _soundEnabled,
                  activeTrackColor: AppColors.accent,
                  onChanged: _enabled
                      ? (value) {
                          setState(() => _soundEnabled = value);
                          NotificationService.instance
                              .setSoundEnabled(value);
                        }
                      : null,
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}
