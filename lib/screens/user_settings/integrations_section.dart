import 'package:flutter/material.dart';
import '../../main.dart';
import '../../services/giphy_service.dart';
import '../../services/session_service.dart';

class IntegrationsSection extends StatefulWidget {
  const IntegrationsSection({super.key});

  @override
  State<IntegrationsSection> createState() => _IntegrationsSectionState();
}

class _IntegrationsSectionState extends State<IntegrationsSection> {
  final _controller = TextEditingController();
  bool _loading = true;
  bool _hasStoredKey = false;
  bool _saving = false;

  @override
  void initState() {
    super.initState();
    _load();
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  Future<void> _load() async {
    final stored = await SessionService.instance.loadGiphyApiKey();
    if (!mounted) return;
    setState(() {
      _hasStoredKey = stored != null && stored.isNotEmpty;
      _controller.text = stored ?? '';
      _loading = false;
    });
  }

  Future<void> _save() async {
    setState(() => _saving = true);
    final value = _controller.text.trim();
    await SessionService.instance.saveGiphyApiKey(value.isEmpty ? null : value);
    GiphyService.instance.refresh();
    if (!mounted) return;
    setState(() {
      _hasStoredKey = value.isNotEmpty;
      _saving = false;
    });
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(content: Text(value.isEmpty ? 'Giphy key cleared' : 'Giphy key saved')),
    );
  }

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.all(24),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const Text(
            'Integrations',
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
            child: _loading
                ? const SizedBox(
                    height: 60,
                    child: Center(child: CircularProgressIndicator()),
                  )
                : GiphyService.instance.hasBakedKey
                    ? _bakedKeyBody()
                    : _userKeyBody(),
          ),
        ],
      ),
    );
  }

  Widget _bakedKeyBody() {
    return Row(
      children: [
        Icon(Icons.check_circle, color: Colors.green.shade400, size: 22),
        const SizedBox(width: 12),
        const Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                'Giphy: using built-in key',
                style: TextStyle(color: Colors.white, fontSize: 15),
              ),
              SizedBox(height: 4),
              Text(
                'This build was compiled with a Giphy API key. The GIF '
                'picker is ready to use.',
                style: TextStyle(color: Colors.white54, fontSize: 13),
              ),
            ],
          ),
        ),
      ],
    );
  }

  Widget _userKeyBody() {
    final statusColor = _hasStoredKey ? Colors.green.shade400 : Colors.orange.shade400;
    final statusIcon = _hasStoredKey ? Icons.check_circle : Icons.info_outline;
    final statusText = _hasStoredKey
        ? 'Giphy: personal key configured.'
        : 'Giphy: not configured — the GIF picker is disabled until you add a key.';

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          children: [
            Icon(statusIcon, color: statusColor, size: 22),
            const SizedBox(width: 12),
            Expanded(
              child: Text(
                statusText,
                style: const TextStyle(color: Colors.white, fontSize: 14),
              ),
            ),
          ],
        ),
        const SizedBox(height: 16),
        const Text(
          'Giphy API key',
          style: TextStyle(color: Colors.white70, fontSize: 13),
        ),
        const SizedBox(height: 6),
        TextField(
          controller: _controller,
          obscureText: true,
          autocorrect: false,
          enableSuggestions: false,
          style: const TextStyle(color: Colors.white),
          decoration: InputDecoration(
            hintText: 'Paste your Giphy API key',
            hintStyle: TextStyle(color: Colors.grey.shade500),
            filled: true,
            fillColor: AppColors.inputField,
            contentPadding: const EdgeInsets.symmetric(horizontal: 12, vertical: 12),
            border: OutlineInputBorder(
              borderRadius: BorderRadius.circular(6),
              borderSide: BorderSide.none,
            ),
          ),
        ),
        const SizedBox(height: 8),
        Text(
          'Get a free key at developers.giphy.com. Stored locally in secure '
          'storage; never sent anywhere except api.giphy.com.',
          style: TextStyle(color: Colors.grey.shade500, fontSize: 12),
        ),
        const SizedBox(height: 16),
        Row(
          children: [
            ElevatedButton(
              onPressed: _saving ? null : _save,
              style: ElevatedButton.styleFrom(
                backgroundColor: AppColors.accent,
                foregroundColor: Colors.white,
              ),
              child: Text(_saving ? 'Saving…' : 'Save'),
            ),
            const SizedBox(width: 8),
            if (_hasStoredKey)
              TextButton(
                onPressed: _saving
                    ? null
                    : () {
                        _controller.clear();
                        _save();
                      },
                child: const Text('Clear'),
              ),
          ],
        ),
      ],
    );
  }
}
