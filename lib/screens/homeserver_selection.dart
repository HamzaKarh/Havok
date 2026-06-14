import 'package:flutter/material.dart';
import 'package:matrix/matrix.dart';
import '../main.dart';
import '../services/matrix_service.dart';
import '../services/session_service.dart';
import 'main_layout.dart';
import 'matrix_login.dart';

class HomeserverSelectionPage extends StatefulWidget {
  const HomeserverSelectionPage({super.key});

  @override
  State<HomeserverSelectionPage> createState() =>
      _HomeserverSelectionPageState();
}

class _HomeserverSelectionPageState extends State<HomeserverSelectionPage> {
  final _matrix = MatrixService.instance;
  final _session = SessionService.instance;
  final _urlController = TextEditingController();

  List<String> _homeservers = [];
  bool _checkingSession = true;
  bool _connecting = false;
  String? _error;

  @override
  void initState() {
    super.initState();
    _bootstrap();
  }

  @override
  void dispose() {
    _urlController.dispose();
    super.dispose();
  }

  Future<void> _bootstrap() async {
    // Try auto-restore first
    final homeserver = await _session.load();
    if (!mounted) return;
    if (homeserver != null) {
      try {
        await _matrix.connectToHomeserver(homeserver);
        final restored = await _matrix.restoreSession();
        if (!mounted) return;
        if (restored) {
          Navigator.of(context).pushReplacement(
            MaterialPageRoute(builder: (_) => const MainLayout()),
          );
          return;
        }
      } catch (e) {
        debugPrint('Session bootstrap failed: $e');
        await _session.clear();
      }
    }

    // Load saved homeservers list
    final saved = await _session.loadHomeservers();
    if (!mounted) return;
    setState(() {
      _homeservers = saved;
      _checkingSession = false;
    });
  }

  Future<void> _selectHomeserver(String url) async {
    setState(() {
      _connecting = true;
      _error = null;
    });

    try {
      await _matrix.connectToHomeserver(url);
      await _session.addHomeserver(url);

      // Probe registration flows by calling register with no auth.
      // The server responds 401 with the required UIA flows.
      // We must avoid passing username/password here — some servers
      // reject empty strings with M_INVALID_USERNAME before returning
      // the UIA challenge.
      List<AuthenticationFlow>? regFlows;
      String? regSession;
      try {
        await _matrix.client.register(inhibitLogin: true);
      } on MatrixException catch (e) {
        if (e.requireAdditionalAuthentication) {
          regFlows = e.authenticationFlows;
          regSession = e.session;
        }
        // If it's a different error (e.g. M_FORBIDDEN for disabled registration),
        // regFlows stays null → registration tab won't be shown
      } catch (e) {
        debugPrint('Registration probe failed: $e');
      }

      if (!mounted) return;
      Navigator.of(context).push(
        MaterialPageRoute(
          builder: (_) => MatrixLoginPage(
            homeserver: url,
            registrationFlows: regFlows,
            registrationSession: regSession,
          ),
        ),
      );
    } catch (e) {
      if (mounted) {
        setState(() => _error = 'Failed to connect: $e');
      }
    } finally {
      if (mounted) setState(() => _connecting = false);
    }
  }

  Future<void> _addAndSelect() async {
    final url = _urlController.text.trim();
    if (url.isEmpty) return;
    _urlController.clear();
    await _selectHomeserver(url);
    if (!mounted) return;
    final saved = await _session.loadHomeservers();
    if (!mounted) return;
    setState(() => _homeservers = saved);
  }

  Future<void> _removeHomeserver(String url) async {
    await _session.removeHomeserver(url);
    final saved = await _session.loadHomeservers();
    if (mounted) setState(() => _homeservers = saved);
  }

  @override
  Widget build(BuildContext context) {
    if (_checkingSession) {
      return const Scaffold(body: Center(child: CircularProgressIndicator()));
    }

    return Scaffold(
      body: Center(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 420),
          child: Padding(
            padding: const EdgeInsets.all(24),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Text(
                  'Select Homeserver',
                  style: Theme.of(context).textTheme.headlineSmall?.copyWith(
                        color: AppColors.textPrimary,
                        fontWeight: FontWeight.bold,
                      ),
                  textAlign: TextAlign.center,
                ),
                const SizedBox(height: 24),
                if (_homeservers.isNotEmpty) ...[
                  ...(_homeservers.map((url) => Padding(
                        padding: const EdgeInsets.only(bottom: 8),
                        child: _HomeserverTile(
                          url: url,
                          connecting: _connecting,
                          onTap: () => _selectHomeserver(url),
                          onDelete: () => _removeHomeserver(url),
                        ),
                      ))),
                  const Divider(height: 32),
                ],
                Row(
                  children: [
                    Expanded(
                      child: TextField(
                        controller: _urlController,
                        enabled: !_connecting,
                        decoration: const InputDecoration(
                          labelText: 'Homeserver URL',
                          hintText: 'https://matrix.example.com',
                          border: OutlineInputBorder(),
                        ),
                        onSubmitted: (_) => _addAndSelect(),
                      ),
                    ),
                    const SizedBox(width: 12),
                    IconButton.filled(
                      onPressed: _connecting ? null : _addAndSelect,
                      icon: const Icon(Icons.arrow_forward),
                    ),
                  ],
                ),
                if (_connecting) ...[
                  const SizedBox(height: 16),
                  const Center(child: CircularProgressIndicator()),
                ],
                if (_error != null) ...[
                  const SizedBox(height: 16),
                  Text(
                    _error!,
                    style: const TextStyle(color: Colors.red),
                    textAlign: TextAlign.center,
                  ),
                ],
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _HomeserverTile extends StatelessWidget {
  final String url;
  final bool connecting;
  final VoidCallback onTap;
  final VoidCallback onDelete;

  const _HomeserverTile({
    required this.url,
    required this.connecting,
    required this.onTap,
    required this.onDelete,
  });

  @override
  Widget build(BuildContext context) {
    return Material(
      color: AppColors.cardBackground,
      borderRadius: BorderRadius.circular(8),
      child: InkWell(
        onTap: connecting ? null : onTap,
        borderRadius: BorderRadius.circular(8),
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
          child: Row(
            children: [
              const Icon(Icons.dns_outlined, color: AppColors.textSecondary),
              const SizedBox(width: 12),
              Expanded(
                child: Text(
                  url,
                  style: const TextStyle(color: AppColors.textPrimary),
                  overflow: TextOverflow.ellipsis,
                ),
              ),
              IconButton(
                icon: const Icon(Icons.close, size: 18),
                color: AppColors.textSecondary,
                onPressed: connecting ? null : onDelete,
                padding: EdgeInsets.zero,
                constraints: const BoxConstraints(),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
