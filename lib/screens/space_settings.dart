import 'package:flutter/material.dart';
import 'package:matrix/matrix.dart';
import '../main.dart';
import 'space_settings/helpers.dart';
import '../widgets/common/nav_tile.dart';
import 'space_settings/overview_section.dart';
import 'space_settings/roles_section.dart';
import 'space_settings/members_section.dart';
import 'space_settings/bans_section.dart';
import 'space_settings/audit_log_section.dart';

/// Full-screen settings page for both spaces and rooms.
///
/// Pass [isSpace] = false to show room-specific labels and actions.
class SpaceSettingsPage extends StatefulWidget {
  final Room space;
  final bool isSpace;

  const SpaceSettingsPage({
    super.key,
    required this.space,
    this.isSpace = true,
  });

  static Future<void> show(
    BuildContext context,
    Room room, {
    bool isSpace = true,
  }) {
    return showGeneralDialog(
      context: context,
      barrierDismissible: true,
      barrierLabel: 'Dismiss',
      barrierColor: Colors.black87,
      transitionDuration: const Duration(milliseconds: 200),
      pageBuilder: (_, _, _) =>
          SpaceSettingsPage(space: room, isSpace: isSpace),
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
  State<SpaceSettingsPage> createState() => _SpaceSettingsPageState();
}

class _SpaceSettingsPageState extends State<SpaceSettingsPage> {
  int _selectedSection = 0;

  String get _entityLabel => widget.isSpace ? 'Space' : 'Room';

  bool get _canEditSettings => canEditRoomState(widget.space);

  List<SectionInfo> get _sections => [
        const SectionInfo(icon: Icons.info_outline, label: 'Overview'),
        const SectionInfo(icon: Icons.people_outline, label: 'Members'),
        if (_canEditSettings)
          const SectionInfo(icon: Icons.shield_outlined, label: 'Roles'),
        const SectionInfo(icon: Icons.block, label: 'Bans'),
        const SectionInfo(icon: Icons.history, label: 'Audit Log'),
      ];

  @override
  Widget build(BuildContext context) {
    final name = widget.space.getLocalizedDisplayname();
    final sections = _sections;

    return Scaffold(
      backgroundColor: AppColors.background,
      body: Row(
        children: [
          // Left nav
          Container(
            width: 220,
            color: AppColors.sidebar,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const SizedBox(height: 32),
                Padding(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 16,
                    vertical: 8,
                  ),
                  child: Text(
                    name.toUpperCase(),
                    style: TextStyle(
                      color: Colors.grey.shade500,
                      fontSize: 11,
                      fontWeight: FontWeight.w700,
                      letterSpacing: 0.5,
                    ),
                  ),
                ),
                ...List.generate(sections.length, (i) {
                  final s = sections[i];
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
                  icon: widget.isSpace
                      ? Icons.delete_outline
                      : Icons.exit_to_app,
                  label: widget.isSpace ? 'Delete Space' : 'Leave Room',
                  selected: false,
                  color: Colors.red.shade400,
                  onTap: () => _confirmDestructiveAction(context),
                ),
                const SizedBox(height: 16),
              ],
            ),
          ),

          // Content
          Expanded(
            child: Stack(
              alignment: Alignment.topLeft,
              children: [
                Positioned.fill(
                  child: Padding(
                    padding: const EdgeInsets.all(40),
                    child: _buildContent(sections),
                  ),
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

  Widget _buildContent(List<SectionInfo> sections) {
    final idx = _selectedSection.clamp(0, sections.length - 1);
    final label = sections[idx].label;
    switch (label) {
      case 'Overview':
        return OverviewSection(
            space: widget.space, entityLabel: _entityLabel);
      case 'Members':
        return MembersSection(
            space: widget.space, entityLabel: _entityLabel);
      case 'Roles':
        return RolesSection(space: widget.space, isSpace: widget.isSpace);
      case 'Bans':
        return BansSection(space: widget.space, entityLabel: _entityLabel);
      case 'Audit Log':
        return AuditLogSection(
            space: widget.space, entityLabel: _entityLabel);
      default:
        return Center(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(
                sections[idx].icon,
                size: 48,
                color: Colors.grey.shade600,
              ),
              const SizedBox(height: 16),
              Text(
                sections[idx].label,
                style: const TextStyle(
                  color: Colors.white,
                  fontSize: 24,
                  fontWeight: FontWeight.bold,
                ),
              ),
              const SizedBox(height: 8),
              Text(
                'Coming soon',
                style: TextStyle(color: Colors.grey.shade500),
              ),
            ],
          ),
        );
    }
  }

  Future<void> _confirmDestructiveAction(BuildContext context) async {
    final name = widget.space.getLocalizedDisplayname();
    final title = widget.isSpace ? 'Delete Space' : 'Leave Room';
    final message = widget.isSpace
        ? 'Are you sure you want to delete $name? This cannot be undone.'
        : 'Are you sure you want to leave $name?';
    final actionLabel = widget.isSpace ? 'Delete' : 'Leave';

    final confirmed = await showDialog<bool>(
      context: context,
      builder: (_) => AlertDialog(
        title: Text(title),
        content: Text(message),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: const Text('Cancel'),
          ),
          ElevatedButton(
            style: ElevatedButton.styleFrom(backgroundColor: Colors.red),
            onPressed: () => Navigator.pop(context, true),
            child: Text(actionLabel),
          ),
        ],
      ),
    );
    if (confirmed == true && context.mounted) {
      await widget.space.leave();
      if (context.mounted) Navigator.pop(context);
    }
  }
}
