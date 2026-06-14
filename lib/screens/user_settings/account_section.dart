import 'dart:io';

import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:matrix/matrix.dart';
import '../../main.dart';
import '../../screens/homeserver_selection.dart';
import '../../services/matrix_service.dart';
import '../../utils/avatar.dart';
import '../../widgets/avatar_crop_dialog.dart';
import '../../widgets/common/settings_tile.dart';
import '../../utils/banner.dart';
import '../../utils/snackbar.dart';

class AccountSection extends StatefulWidget {
  final String displayName;
  final String userId;

  const AccountSection({
    super.key,
    required this.displayName,
    required this.userId,
  });

  @override
  State<AccountSection> createState() => _AccountSectionState();
}

class _AccountSectionState extends State<AccountSection> {
  late TextEditingController _displayNameController;
  bool _isEditingDisplayName = false;
  bool _isSavingDisplayName = false;
  String _currentDisplayName = '';
  Uri? _avatarUrl;
  NetworkImage? _resolvedAvatarImage;
  bool _isAvatarHovered = false;
  NetworkImage? _resolvedBannerImage;
  bool _isBannerHovered = false;

  @override
  void initState() {
    super.initState();
    _currentDisplayName = widget.displayName;
    _displayNameController = TextEditingController(text: _currentDisplayName);
    _fetchProfile();
  }

  Future<void> _fetchProfile() async {
    try {
      final client = MatrixService.instance.client;
      final profile = await client.fetchOwnProfile();
      if (!mounted) return;

      final avatarImage =
          await resolveAvatarImage(profile.avatarUrl, client, size: 160);

      final bannerMxc = readOwnBannerMxc(client);
      final bannerImage = await resolveBannerImage(bannerMxc, client);

      if (mounted) {
        setState(() {
          if (profile.displayName != null && profile.displayName!.isNotEmpty) {
            _currentDisplayName = profile.displayName!;
            if (!_isEditingDisplayName) {
              _displayNameController.text = _currentDisplayName;
            }
          }
          _avatarUrl = profile.avatarUrl;
          _resolvedAvatarImage = avatarImage;
          _resolvedBannerImage = bannerImage;
        });
      }
    } catch (e) {
      debugPrint('Fetching own profile failed: $e');
    }
  }

  @override
  void dispose() {
    _displayNameController.dispose();
    super.dispose();
  }

  void _startEditingDisplayName() {
    setState(() {
      _isEditingDisplayName = true;
      _displayNameController.text = _currentDisplayName;
    });
  }

  Future<void> _saveDisplayName() async {
    final newName = _displayNameController.text.trim();
    if (newName.isEmpty) return;

    setState(() => _isSavingDisplayName = true);
    try {
      final client = MatrixService.instance.client;
      await client.setProfileField(
        client.userID!,
        'displayname',
        {'displayname': newName},
      );
      if (mounted) {
        setState(() {
          _currentDisplayName = newName;
          _isEditingDisplayName = false;
          _isSavingDisplayName = false;
        });
        notify(context, 'Display name updated');
      }
    } catch (e) {
      if (mounted) {
        setState(() => _isSavingDisplayName = false);
        notify(context, 'Failed to update display name: $e');
      }
    }
  }

  void _showAvatarOptions() {
    showDialog(
      context: context,
      barrierColor: Colors.black54,
      builder: (dialogContext) => AlertDialog(
        backgroundColor: AppColors.sidebar,
        title: const Text(
          'Profile Photo',
          style: TextStyle(color: Colors.white, fontSize: 16),
        ),
        contentPadding: const EdgeInsets.only(top: 12),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            ListTile(
              leading: Icon(Icons.upload_rounded, color: Colors.grey.shade300),
              title: Text('Upload Photo',
                  style:
                      TextStyle(color: Colors.grey.shade200, fontSize: 14)),
              onTap: () {
                Navigator.pop(dialogContext);
                _pickAndUploadAvatar();
              },
            ),
            ListTile(
              leading: Icon(Icons.delete_outline,
                  color: _avatarUrl != null
                      ? Colors.red.shade400
                      : Colors.grey.shade700),
              title: Text('Remove Photo',
                  style: TextStyle(
                    color: _avatarUrl != null
                        ? Colors.red.shade400
                        : Colors.grey.shade700,
                    fontSize: 14,
                  )),
              onTap: _avatarUrl != null
                  ? () {
                      Navigator.pop(dialogContext);
                      _removeAvatar();
                    }
                  : null,
            ),
          ],
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(dialogContext),
            child:
                Text('Cancel', style: TextStyle(color: Colors.grey.shade400)),
          ),
        ],
      ),
    );
  }

  Future<void> _pickAndUploadAvatar() async {
    try {
      final result = await FilePicker.platform.pickFiles(type: FileType.image);
      if (result == null || result.files.isEmpty) return;

      final file = result.files.first;
      if (file.path == null) return;

      if (!mounted) return;
      final bytes = await showAvatarCropDialog(context, filePath: file.path!);
      if (bytes == null) return;

      final client = MatrixService.instance.client;
      await client.setAvatar(MatrixFile(bytes: bytes, name: 'avatar.png'));
      MatrixService.instance.notifyProfileChanged();

      if (mounted) {
        notify(context, 'Profile photo updated');
        _fetchProfile();
      }
    } catch (e) {
      if (mounted) {
        notify(context, 'Failed to upload photo: $e');
      }
    }
  }

  Future<void> _removeAvatar() async {
    try {
      final client = MatrixService.instance.client;
      await client.setProfileField(
        client.userID!,
        'avatar_url',
        {'avatar_url': ''},
      );
      MatrixService.instance.notifyProfileChanged();
      if (mounted) {
        setState(() {
          _avatarUrl = null;
          _resolvedAvatarImage = null;
        });
        notify(context, 'Profile photo removed');
      }
    } catch (e) {
      if (mounted) {
        notify(context, 'Failed to remove photo: $e');
      }
    }
  }

  Future<void> _pickAndUploadBanner() async {
    try {
      final result = await FilePicker.platform.pickFiles(type: FileType.image);
      if (result == null || result.files.isEmpty) return;

      final file = result.files.first;
      if (file.path == null) return;

      final bytes = await File(file.path!).readAsBytes();
      final client = MatrixService.instance.client;
      final mxcUrl = await client.uploadContent(bytes, filename: file.name);
      await setBannerMxc(client, mxcUrl.toString());

      if (mounted) {
        notify(context, 'Banner updated');
        _fetchProfile();
      }
    } catch (e) {
      if (mounted) {
        notify(context, 'Failed to upload banner: $e');
      }
    }
  }

  Future<void> _removeBanner() async {
    try {
      final client = MatrixService.instance.client;
      await setBannerMxc(client, null);
      if (mounted) {
        setState(() => _resolvedBannerImage = null);
        notify(context, 'Banner removed');
      }
    } catch (e) {
      if (mounted) {
        notify(context, 'Failed to remove banner: $e');
      }
    }
  }

  void _showBannerOptions() {
    showDialog(
      context: context,
      builder: (context) => AlertDialog(
        backgroundColor: AppColors.sidebar,
        title: const Text('Profile Banner',
            style: TextStyle(color: Colors.white)),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            ListTile(
              leading: const Icon(Icons.upload, color: Colors.white70),
              title: const Text('Upload Banner',
                  style: TextStyle(color: Colors.white70)),
              onTap: () {
                Navigator.pop(context);
                _pickAndUploadBanner();
              },
            ),
            if (_resolvedBannerImage != null)
              ListTile(
                leading:
                    Icon(Icons.delete, color: Colors.red.shade400),
                title: Text('Remove Banner',
                    style: TextStyle(color: Colors.red.shade400)),
                onTap: () {
                  Navigator.pop(context);
                  _removeBanner();
                },
              ),
          ],
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context),
            child:
                Text('Cancel', style: TextStyle(color: Colors.grey.shade400)),
          ),
        ],
      ),
    );
  }

  void _showChangePasswordDialog() {
    final rootContext = context;
    showDialog(
      context: context,
      builder: (_) => _ChangePasswordDialog(
        onSuccess: () => notify(rootContext, 'Password changed successfully'),
      ),
    );
  }

  void _showDeleteAccountDialog() {
    final rootContext = context;
    showDialog(
      context: context,
      builder: (_) => _DeleteAccountDialog(
        onDeleted: () {
          Navigator.of(rootContext).pushAndRemoveUntil(
            MaterialPageRoute(
              builder: (_) => const HomeserverSelectionPage(),
            ),
            (_) => false,
          );
        },
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final homeserver = widget.userId.split(':').last;

    return SingleChildScrollView(
      child: Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        const Text(
          'My Account',
          style: TextStyle(
            color: Colors.white,
            fontSize: 20,
            fontWeight: FontWeight.bold,
          ),
        ),
        const SizedBox(height: 24),
        // Profile card with banner
        Container(
          decoration: BoxDecoration(
            color: AppColors.sidebar,
            borderRadius: BorderRadius.circular(12),
          ),
          clipBehavior: Clip.antiAlias,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              // Banner
              MouseRegion(
                cursor: SystemMouseCursors.click,
                onEnter: (_) => setState(() => _isBannerHovered = true),
                onExit: (_) => setState(() => _isBannerHovered = false),
                child: GestureDetector(
                  onTap: _showBannerOptions,
                  child: Stack(
                    children: [
                      Container(
                        height: 100,
                        width: double.infinity,
                        decoration: BoxDecoration(
                          gradient: _resolvedBannerImage == null
                              ? LinearGradient(
                                  colors: bannerColorsForUser(widget.userId),
                                  begin: Alignment.topLeft,
                                  end: Alignment.bottomRight,
                                )
                              : null,
                          image: _resolvedBannerImage != null
                              ? DecorationImage(
                                  image: _resolvedBannerImage!,
                                  fit: BoxFit.cover,
                                )
                              : null,
                        ),
                      ),
                      if (_isBannerHovered)
                        Container(
                          height: 100,
                          width: double.infinity,
                          color: Colors.black38,
                          child: const Center(
                            child: Row(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                Icon(Icons.image_outlined,
                                    color: Colors.white, size: 20),
                                SizedBox(width: 8),
                                Text(
                                  'Change Banner',
                                  style: TextStyle(
                                    color: Colors.white,
                                    fontSize: 13,
                                    fontWeight: FontWeight.w600,
                                  ),
                                ),
                              ],
                            ),
                          ),
                        ),
                    ],
                  ),
                ),
              ),
              // Avatar + info row
              Padding(
                padding: const EdgeInsets.fromLTRB(16, 0, 16, 16),
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.end,
                  children: [
                    // Avatar overlapping the banner
                    Transform.translate(
                      offset: const Offset(0, -24),
                      child: MouseRegion(
                        cursor: SystemMouseCursors.click,
                        onEnter: (_) =>
                            setState(() => _isAvatarHovered = true),
                        onExit: (_) =>
                            setState(() => _isAvatarHovered = false),
                        child: GestureDetector(
                          onTap: _showAvatarOptions,
                          child: Container(
                            decoration: BoxDecoration(
                              shape: BoxShape.circle,
                              border: Border.all(
                                  color: AppColors.sidebar, width: 5),
                            ),
                            child: Stack(
                              children: [
                                CircleAvatar(
                                  radius: 40,
                                  backgroundColor: const Color(0xFF7F1D1D),
                                  backgroundImage: _resolvedAvatarImage,
                                  child: _resolvedAvatarImage == null
                                      ? Text(
                                          _currentDisplayName.isNotEmpty
                                              ? _currentDisplayName[0]
                                                  .toUpperCase()
                                              : '?',
                                          style: const TextStyle(
                                            color: Colors.white,
                                            fontSize: 28,
                                            fontWeight: FontWeight.bold,
                                          ),
                                        )
                                      : null,
                                ),
                                if (_isAvatarHovered)
                                  Positioned.fill(
                                    child: Container(
                                      decoration: const BoxDecoration(
                                        color: Colors.black54,
                                        shape: BoxShape.circle,
                                      ),
                                      child: const Icon(
                                        Icons.camera_alt,
                                        color: Colors.white,
                                        size: 24,
                                      ),
                                    ),
                                  ),
                              ],
                            ),
                          ),
                        ),
                      ),
                    ),
                    const SizedBox(width: 16),
                    Expanded(
                      child: Padding(
                        padding: const EdgeInsets.only(top: 12),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              _currentDisplayName,
                              style: const TextStyle(
                                color: Colors.white,
                                fontSize: 20,
                                fontWeight: FontWeight.bold,
                              ),
                            ),
                            const SizedBox(height: 2),
                            Text(
                              widget.userId,
                              style: TextStyle(
                                color: Colors.grey.shade400,
                                fontSize: 13,
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
        const SizedBox(height: 24),

        if (_isEditingDisplayName)
          Container(
            margin: const EdgeInsets.only(bottom: 1),
            padding:
                const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
            decoration: const BoxDecoration(color: Color(0xFF2B2D31)),
            child: Row(
              children: [
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        'Display Name',
                        style: TextStyle(
                          color: Colors.grey.shade500,
                          fontSize: 11,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                      const SizedBox(height: 6),
                      TextField(
                        controller: _displayNameController,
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
                            borderSide:
                                BorderSide(color: Colors.grey.shade700),
                          ),
                          focusedBorder: const OutlineInputBorder(
                            borderSide:
                                BorderSide(color: Colors.white54),
                          ),
                        ),
                        onSubmitted: (_) => _saveDisplayName(),
                      ),
                    ],
                  ),
                ),
                const SizedBox(width: 12),
                if (_isSavingDisplayName)
                  const SizedBox(
                    width: 20,
                    height: 20,
                    child: CircularProgressIndicator(strokeWidth: 2),
                  )
                else ...[
                  TextButton(
                    onPressed: () =>
                        setState(() => _isEditingDisplayName = false),
                    child: Text(
                      'Cancel',
                      style: TextStyle(color: Colors.grey.shade400),
                    ),
                  ),
                  const SizedBox(width: 4),
                  ElevatedButton(
                    onPressed: _saveDisplayName,
                    child: const Text('Save'),
                  ),
                ],
              ],
            ),
          )
        else
          SettingsTile(
            label: 'Display Name',
            value: _currentDisplayName,
            onTap: _startEditingDisplayName,
          ),

        SettingsTile(
            label: 'Matrix ID', value: widget.userId, onTap: null),
        SettingsTile(label: 'Homeserver', value: homeserver, onTap: null),
        SettingsTile(
          label: 'Password',
          value: '••••••••',
          onTap: _showChangePasswordDialog,
        ),

        const SizedBox(height: 32),
        const Divider(color: Colors.white12),
        const SizedBox(height: 16),
        Text(
          'DANGER ZONE',
          style: TextStyle(
            color: Colors.red.shade400,
            fontSize: 11,
            fontWeight: FontWeight.w700,
            letterSpacing: 0.5,
          ),
        ),
        const SizedBox(height: 12),
        Container(
          padding: const EdgeInsets.all(16),
          decoration: BoxDecoration(
            border: Border.all(color: Colors.red.shade700),
            borderRadius: BorderRadius.circular(8),
          ),
          child: Row(
            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    const Text(
                      'Delete Account',
                      style: TextStyle(
                        color: Colors.white,
                        fontSize: 14,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                    const SizedBox(height: 4),
                    Text(
                      'Permanently delete your account and all associated data.',
                      style: TextStyle(
                          color: Colors.grey.shade400, fontSize: 13),
                    ),
                  ],
                ),
              ),
              ElevatedButton(
                onPressed: _showDeleteAccountDialog,
                style: ElevatedButton.styleFrom(
                  backgroundColor: Colors.red.shade700,
                ),
                child: const Text(
                  'Delete Account',
                  style: TextStyle(color: Colors.white),
                ),
              ),
            ],
          ),
        ),
      ],
    ),
    );
  }
}

class _ChangePasswordDialog extends StatefulWidget {
  final VoidCallback onSuccess;

  const _ChangePasswordDialog({required this.onSuccess});

  @override
  State<_ChangePasswordDialog> createState() => _ChangePasswordDialogState();
}

class _ChangePasswordDialogState extends State<_ChangePasswordDialog> {
  final _currentPasswordController = TextEditingController();
  final _newPasswordController = TextEditingController();
  final _confirmPasswordController = TextEditingController();
  String? _errorText;
  bool _isLoading = false;

  @override
  void dispose() {
    _currentPasswordController.dispose();
    _newPasswordController.dispose();
    _confirmPasswordController.dispose();
    super.dispose();
  }



  Future<void> _submit() async {
    final currentPw = _currentPasswordController.text;
    final newPw = _newPasswordController.text;
    final confirmPw = _confirmPasswordController.text;

    if (currentPw.isEmpty || newPw.isEmpty || confirmPw.isEmpty) {
      setState(() => _errorText = 'All fields are required');
      return;
    }
    if (newPw != confirmPw) {
      setState(() => _errorText = 'New passwords do not match');
      return;
    }

    setState(() {
      _isLoading = true;
      _errorText = null;
    });

    try {
      await MatrixService.instance.client.changePassword(
        newPw,
        oldPassword: currentPw,
        logoutDevices: false,
      );
      if (!mounted) return;
      Navigator.pop(context);
      widget.onSuccess();
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _isLoading = false;
        _errorText = e is MatrixException
            ? e.errorMessage
            : 'Failed to change password: $e';
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      backgroundColor: AppColors.sidebar,
      title: const Text(
        'Change Password',
        style: TextStyle(color: Colors.white),
      ),
      content: SizedBox(
        width: 400,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            _darkPasswordField(_currentPasswordController, 'Current Password'),
            const SizedBox(height: 12),
            _darkPasswordField(_newPasswordController, 'New Password'),
            const SizedBox(height: 12),
            _darkPasswordField(
                _confirmPasswordController, 'Confirm New Password'),
            ..._errorLine(_errorText),
          ],
        ),
      ),
      actions: [
        TextButton(
          onPressed: _isLoading ? null : () => Navigator.pop(context),
          child: Text(
            'Cancel',
            style: TextStyle(color: Colors.grey.shade400),
          ),
        ),
        ElevatedButton(
          onPressed: _isLoading ? null : _submit,
          child: _isLoading
              ? const SizedBox(
                  width: 16,
                  height: 16,
                  child: CircularProgressIndicator(strokeWidth: 2),
                )
              : const Text('Change Password'),
        ),
      ],
    );
  }
}

class _DeleteAccountDialog extends StatefulWidget {
  final VoidCallback onDeleted;

  const _DeleteAccountDialog({required this.onDeleted});

  @override
  State<_DeleteAccountDialog> createState() => _DeleteAccountDialogState();
}

class _DeleteAccountDialogState extends State<_DeleteAccountDialog> {
  final _passwordController = TextEditingController();
  bool _confirmed = false;
  bool _isLoading = false;
  String? _errorText;

  @override
  void initState() {
    super.initState();
    // Listener refreshes the submit button's enable state per keystroke
    // without rebuilding the whole dialog via onChanged.
    _passwordController.addListener(_onPasswordChanged);
  }

  void _onPasswordChanged() {
    if (mounted) setState(() {});
  }

  @override
  void dispose() {
    _passwordController.removeListener(_onPasswordChanged);
    _passwordController.dispose();
    super.dispose();
  }

  Future<void> _submit() async {
    setState(() {
      _isLoading = true;
      _errorText = null;
    });

    try {
      final client = MatrixService.instance.client;
      final userId = client.userID!;

      try {
        await client.deactivateAccount(
          auth: AuthenticationPassword(
            identifier: AuthenticationUserIdentifier(user: userId),
            password: _passwordController.text,
          ),
          erase: true,
        );
      } on MatrixException catch (e) {
        if (!e.requireAdditionalAuthentication) rethrow;
        await client.deactivateAccount(
          auth: AuthenticationPassword(
            identifier: AuthenticationUserIdentifier(user: userId),
            password: _passwordController.text,
            session: e.session,
          ),
          erase: true,
        );
      }

      if (!mounted) return;
      Navigator.pop(context);
      widget.onDeleted();
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _isLoading = false;
        _errorText = e is MatrixException
            ? e.errorMessage
            : 'Failed to delete account: $e';
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final canSubmit =
        _confirmed && _passwordController.text.isNotEmpty && !_isLoading;
    return AlertDialog(
      backgroundColor: AppColors.sidebar,
      title: Row(
        children: [
          Icon(Icons.warning_amber_rounded, color: Colors.red.shade400),
          const SizedBox(width: 8),
          Text(
            'Delete Account',
            style: TextStyle(color: Colors.red.shade400),
          ),
        ],
      ),
      content: SizedBox(
        width: 400,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              'This action is permanent and cannot be undone. All your data, messages, and room memberships will be lost.',
              style: TextStyle(color: Colors.grey.shade300, fontSize: 14),
            ),
            const SizedBox(height: 16),
            _darkPasswordField(
                _passwordController, 'Enter your password to confirm'),
            const SizedBox(height: 12),
            Row(
              children: [
                Checkbox(
                  value: _confirmed,
                  onChanged: _isLoading
                      ? null
                      : (v) => setState(() => _confirmed = v ?? false),
                  activeColor: Colors.red.shade400,
                ),
                Expanded(
                  child: Text(
                    'I understand this is permanent',
                    style: TextStyle(
                      color: Colors.grey.shade300,
                      fontSize: 13,
                    ),
                  ),
                ),
              ],
            ),
            ..._errorLine(_errorText),
          ],
        ),
      ),
      actions: [
        TextButton(
          onPressed: _isLoading ? null : () => Navigator.pop(context),
          child: Text(
            'Cancel',
            style: TextStyle(color: Colors.grey.shade400),
          ),
        ),
        ElevatedButton(
          onPressed: canSubmit ? _submit : null,
          style: ElevatedButton.styleFrom(
            backgroundColor: Colors.red.shade700,
          ),
          child: _isLoading
              ? const SizedBox(
                  width: 16,
                  height: 16,
                  child: CircularProgressIndicator(
                    strokeWidth: 2,
                    color: Colors.white,
                  ),
                )
              : const Text(
                  'Delete Account',
                  style: TextStyle(color: Colors.white),
                ),
        ),
      ],
    );
  }
}

Widget _darkPasswordField(TextEditingController controller, String label) {
  return TextField(
    controller: controller,
    obscureText: true,
    style: const TextStyle(color: Colors.white),
    decoration: InputDecoration(
      labelText: label,
      labelStyle: TextStyle(color: Colors.grey.shade400),
      enabledBorder: OutlineInputBorder(
        borderSide: BorderSide(color: Colors.grey.shade700),
      ),
      focusedBorder: const OutlineInputBorder(
        borderSide: BorderSide(color: Colors.white54),
      ),
    ),
  );
}

List<Widget> _errorLine(String? text) {
  if (text == null) return const [];
  return [
    const SizedBox(height: 12),
    Text(
      text,
      style: TextStyle(color: Colors.red.shade400, fontSize: 13),
    ),
  ];
}
