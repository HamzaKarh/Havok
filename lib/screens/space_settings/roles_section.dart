import 'package:flutter/material.dart';
import 'package:matrix/matrix.dart';
import '../../main.dart';
import 'helpers.dart';

class RolesSection extends StatefulWidget {
  final Room space;
  final bool isSpace;

  const RolesSection({
    super.key,
    required this.space,
    this.isSpace = true,
  });

  @override
  State<RolesSection> createState() => _RolesSectionState();
}

class _RolesSectionState extends State<RolesSection> {
  bool _saving = false;
  bool _loading = true;
  bool _canEdit = false;

  late final TextEditingController _banCtrl;
  late final TextEditingController _kickCtrl;
  late final TextEditingController _inviteCtrl;
  late final TextEditingController _redactCtrl;
  late final TextEditingController _stateDefaultCtrl;
  late final TextEditingController _eventsDefaultCtrl;
  late final TextEditingController _usersDefaultCtrl;
  late final TextEditingController _spaceChildCtrl;

  Map<String, Object?> _serverContent = {};
  bool _loadError = false;

  @override
  void initState() {
    super.initState();
    _banCtrl = TextEditingController();
    _kickCtrl = TextEditingController();
    _inviteCtrl = TextEditingController();
    _redactCtrl = TextEditingController();
    _stateDefaultCtrl = TextEditingController();
    _eventsDefaultCtrl = TextEditingController();
    _usersDefaultCtrl = TextEditingController();
    _spaceChildCtrl = TextEditingController();
    _loadPowerLevels();
  }

  @override
  void dispose() {
    _banCtrl.dispose();
    _kickCtrl.dispose();
    _inviteCtrl.dispose();
    _redactCtrl.dispose();
    _stateDefaultCtrl.dispose();
    _eventsDefaultCtrl.dispose();
    _usersDefaultCtrl.dispose();
    _spaceChildCtrl.dispose();
    super.dispose();
  }

  Future<Map<String, Object?>> _fetchPowerLevels() =>
      fetchPowerLevels(widget.space);

  Future<void> _loadPowerLevels() async {
    _canEdit = widget.space.canChangePowerLevel;

    try {
      _serverContent = await _fetchPowerLevels();
      _loadError = false;
    } catch (_) {
      _serverContent = {};
      _loadError = true;
    }

    String field(String key) {
      final v = _serverContent[key];
      return v is num ? '${v.toInt()}' : '';
    }

    _banCtrl.text = field('ban');
    _kickCtrl.text = field('kick');
    _inviteCtrl.text = field('invite');
    _redactCtrl.text = field('redact');
    _stateDefaultCtrl.text = field('state_default');
    _eventsDefaultCtrl.text = field('events_default');
    _usersDefaultCtrl.text = field('users_default');

    final events = _serverContent['events'];
    if (events is Map) {
      final v = events['m.space.child'];
      _spaceChildCtrl.text = v is num ? '${v.toInt()}' : '';
    } else {
      _spaceChildCtrl.text = '';
    }

    if (mounted) setState(() => _loading = false);
  }

  Future<void> _save() async {
    setState(() => _saving = true);
    try {
      final client = widget.space.client;
      final updated = await _fetchPowerLevels();

      void writeField(String key, TextEditingController ctrl) {
        final text = ctrl.text.trim();
        if (text.isEmpty) return;
        final val = int.tryParse(text);
        if (val == null) return;
        updated[key] = val;
      }

      writeField('ban', _banCtrl);
      writeField('kick', _kickCtrl);
      writeField('invite', _inviteCtrl);
      writeField('redact', _redactCtrl);
      writeField('state_default', _stateDefaultCtrl);
      writeField('events_default', _eventsDefaultCtrl);
      writeField('users_default', _usersDefaultCtrl);

      final spaceChildText = _spaceChildCtrl.text.trim();
      if (spaceChildText.isNotEmpty) {
        final val = int.tryParse(spaceChildText);
        if (val != null) {
          final events = updated['events'] is Map
              ? Map<String, Object?>.from(updated['events'] as Map)
              : <String, Object?>{};
          events['m.space.child'] = val;
          updated['events'] = events;
        }
      }

      await client.setRoomStateWithKey(
        widget.space.id,
        EventTypes.RoomPowerLevels,
        '',
        updated,
      );

      // Update local state from what we just sent — no need to re-fetch.
      _serverContent = updated;

      if (mounted) {
        ScaffoldMessenger.of(
          context,
        ).showSnackBar(const SnackBar(content: Text('Saved')));
      }
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('$e'), backgroundColor: Colors.red),
        );
      }
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    if (_loading) {
      return const Center(child: CircularProgressIndicator(strokeWidth: 2));
    }
    if (_loadError && _serverContent.isEmpty) {
      return Center(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Text(
              'Failed to load power levels from the server.',
              style: TextStyle(color: Colors.red.shade300),
            ),
            const SizedBox(height: 12),
            ElevatedButton(
              onPressed: () {
                setState(() => _loading = true);
                _loadPowerLevels();
              },
              child: const Text('Retry'),
            ),
          ],
        ),
      );
    }
    return SingleChildScrollView(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const Text(
            'Roles & Permissions',
            style: TextStyle(
              color: Colors.white,
              fontSize: 20,
              fontWeight: FontWeight.bold,
            ),
          ),
          if (!_canEdit) ...[
            const SizedBox(height: 8),
            Text(
              'You do not have permission to edit power levels.',
              style: TextStyle(color: Colors.grey.shade500, fontSize: 13),
            ),
          ],
          const SizedBox(height: 24),

          const Text(
            'PERMISSIONS',
            style: TextStyle(
              color: Colors.grey,
              fontSize: 11,
              fontWeight: FontWeight.w700,
              letterSpacing: 0.5,
            ),
          ),
          const SizedBox(height: 12),
          _thresholdRow('Ban members', _banCtrl),
          _thresholdRow('Kick members', _kickCtrl),
          _thresholdRow('Invite members', _inviteCtrl),
          _thresholdRow("Delete others' messages", _redactCtrl),
          _thresholdRow('Change room settings', _stateDefaultCtrl),
          _thresholdRow('Send messages', _eventsDefaultCtrl),
          if (widget.isSpace) _thresholdRow('Create channels', _spaceChildCtrl),

          const SizedBox(height: 24),
          const Divider(color: Colors.white12),
          const SizedBox(height: 16),

          const Text(
            'DEFAULT POWER LEVEL',
            style: TextStyle(
              color: Colors.grey,
              fontSize: 11,
              fontWeight: FontWeight.w700,
              letterSpacing: 0.5,
            ),
          ),
          const SizedBox(height: 8),
          _thresholdRow(
            'Default power level for new members',
            _usersDefaultCtrl,
          ),

          if (_canEdit) ...[
            const SizedBox(height: 24),
            ElevatedButton(
              onPressed: _saving ? null : _save,
              child: _saving
                  ? const SizedBox(
                      width: 16,
                      height: 16,
                      child: CircularProgressIndicator(strokeWidth: 2),
                    )
                  : const Text('Save Changes'),
            ),
          ],
          const SizedBox(height: 40),
        ],
      ),
    );
  }

  Widget _thresholdRow(String label, TextEditingController controller) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 8),
      child: Row(
        children: [
          Expanded(
            child: Text(
              label,
              style: const TextStyle(color: Colors.white, fontSize: 14),
            ),
          ),
          SizedBox(
            width: 80,
            child: TextField(
              controller: controller,
              enabled: _canEdit,
              keyboardType: TextInputType.number,
              textAlign: TextAlign.center,
              style: const TextStyle(color: Colors.white, fontSize: 14),
              decoration: InputDecoration(
                filled: true,
                fillColor: AppColors.inputField,
                border: OutlineInputBorder(
                  borderRadius: BorderRadius.circular(4),
                  borderSide: BorderSide.none,
                ),
                contentPadding: const EdgeInsets.symmetric(
                  horizontal: 8,
                  vertical: 10,
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }
}
