import 'package:flutter/material.dart';
import '../../main.dart';
import '../../services/matrix_service.dart';
import '../../widgets/common/settings_tile.dart';

class EncryptionSection extends StatelessWidget {
  const EncryptionSection({super.key});

  @override
  Widget build(BuildContext context) {
    final client = MatrixService.instance.client;
    final enabled = client.encryptionEnabled;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        const Text(
          'Encryption',
          style: TextStyle(
            color: Colors.white,
            fontSize: 20,
            fontWeight: FontWeight.bold,
          ),
        ),
        const SizedBox(height: 24),
        Container(
          padding: const EdgeInsets.all(16),
          decoration: BoxDecoration(
            color: AppColors.sidebar,
            borderRadius: BorderRadius.circular(8),
          ),
          child: Row(
            children: [
              Icon(
                enabled ? Icons.lock : Icons.lock_open,
                size: 32,
                color: enabled ? Colors.green : Colors.orange,
              ),
              const SizedBox(width: 16),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      enabled
                          ? 'Encryption Active'
                          : 'Encryption Unavailable',
                      style: const TextStyle(
                        color: Colors.white,
                        fontSize: 16,
                        fontWeight: FontWeight.bold,
                      ),
                    ),
                    const SizedBox(height: 4),
                    Text(
                      enabled
                          ? 'Your messages in encrypted rooms are end-to-end encrypted.'
                          : 'Encryption could not be initialized.',
                      style: TextStyle(
                          color: Colors.grey.shade400, fontSize: 13),
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
        const SizedBox(height: 24),
        SettingsTile(
          label: 'Device ID',
          value: client.deviceID ?? 'Unknown',
          onTap: null,
        ),
        SettingsTile(
          label: 'Fingerprint Key',
          value: client.fingerprintKey.isNotEmpty
              ? client.fingerprintKey
              : 'Not available',
          onTap: null,
        ),
        SettingsTile(
          label: 'Identity Key',
          value: client.identityKey.isNotEmpty
              ? client.identityKey
              : 'Not available',
          onTap: null,
        ),
      ],
    );
  }
}
