import 'package:flutter/material.dart';
import 'package:matrix/matrix.dart';
import '../main.dart';
import '../services/matrix_service.dart';
import '../services/session_service.dart';
import 'main_layout.dart';

class MatrixLoginPage extends StatefulWidget {
  final String homeserver;
  final List<AuthenticationFlow>? registrationFlows;
  final String? registrationSession;

  const MatrixLoginPage({
    super.key,
    required this.homeserver,
    this.registrationFlows,
    this.registrationSession,
  });

  @override
  State<MatrixLoginPage> createState() => _MatrixLoginPageState();
}

class _MatrixLoginPageState extends State<MatrixLoginPage> {
  final _matrix = MatrixService.instance;
  final _session = SessionService.instance;
  final _usernameController = TextEditingController();
  final _passwordController = TextEditingController();
  final _confirmPasswordController = TextEditingController();
  final _tokenController = TextEditingController();

  bool _isRegisterMode = false;
  bool _connecting = false;
  String? _status;

  /// Whether the server requires a registration token.
  bool get _needsToken {
    final flows = widget.registrationFlows;
    if (flows == null) return false;
    // Check if any flow contains m.login.registration_token
    return flows.any(
      (f) => f.stages.contains('m.login.registration_token'),
    );
  }

  /// Whether registration is available (any supported flow exists).
  bool get _registrationAvailable {
    final flows = widget.registrationFlows;
    if (flows == null) return false;
    return flows.any(
      (f) => f.stages.every(
        (s) => s == 'm.login.dummy' || s == 'm.login.registration_token',
      ),
    );
  }

  @override
  void dispose() {
    _usernameController.dispose();
    _passwordController.dispose();
    _confirmPasswordController.dispose();
    _tokenController.dispose();
    super.dispose();
  }

  Future<void> _login() async {
    final username = _usernameController.text.trim();
    final password = _passwordController.text.trim();
    if (username.isEmpty || password.isEmpty) return;

    setState(() {
      _connecting = true;
      _status = 'Logging in...';
    });

    try {
      await _matrix.loginWithPassword(username: username, password: password);
      if (mounted) setState(() => _status = 'Login successful, loading...');
      await _session.save(homeserver: widget.homeserver);
      if (!mounted) return;
      Navigator.of(context).pushAndRemoveUntil(
        MaterialPageRoute(builder: (_) => const MainLayout()),
        (_) => false,
      );
    } catch (err) {
      if (mounted) setState(() => _status = 'Error: $err');
    } finally {
      if (mounted) setState(() => _connecting = false);
    }
  }

  Future<void> _register() async {
    final username = _usernameController.text.trim();
    final password = _passwordController.text.trim();
    final confirmPassword = _confirmPasswordController.text.trim();
    if (username.isEmpty || password.isEmpty) return;

    if (password != confirmPassword) {
      setState(() => _status = 'Passwords do not match');
      return;
    }

    setState(() {
      _connecting = true;
      _status = 'Registering...';
    });

    try {
      AuthenticationData auth;
      if (_needsToken) {
        final token = _tokenController.text.trim();
        if (token.isEmpty) {
          setState(() {
            _status = 'Registration token is required';
            _connecting = false;
          });
          return;
        }
        auth = AuthenticationData.fromJson({
          'type': 'm.login.registration_token',
          'session': widget.registrationSession,
          'token': token,
        });
      } else {
        auth = AuthenticationData.fromJson({
          'type': AuthenticationTypes.dummy,
          'session': widget.registrationSession,
        });
      }

      await _matrix.registerUser(
        username: username,
        password: password,
        auth: auth,
      );
      if (mounted) setState(() => _status = 'Registration successful, loading...');
      await _session.save(homeserver: widget.homeserver);
      if (!mounted) return;
      Navigator.of(context).pushAndRemoveUntil(
        MaterialPageRoute(builder: (_) => const MainLayout()),
        (_) => false,
      );
    } on MatrixException catch (e) {
      if (mounted) {
        setState(() => _status = e.errorMessage);
      }
    } catch (err) {
      if (mounted) setState(() => _status = 'Error: $err');
    } finally {
      if (mounted) setState(() => _connecting = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: Text(_isRegisterMode ? 'Create Account' : 'Login'),
      ),
      body: Center(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 420),
          child: Padding(
            padding: const EdgeInsets.all(16),
            child: SingleChildScrollView(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Text(
                    widget.homeserver,
                    style: TextStyle(
                      color: AppColors.textSecondary,
                      fontSize: 13,
                    ),
                    textAlign: TextAlign.center,
                  ),
                  const SizedBox(height: 20),
                  TextField(
                    controller: _usernameController,
                    enabled: !_connecting,
                    decoration: const InputDecoration(labelText: 'Username'),
                  ),
                  const SizedBox(height: 12),
                  TextField(
                    controller: _passwordController,
                    enabled: !_connecting,
                    obscureText: true,
                    decoration: const InputDecoration(labelText: 'Password'),
                  ),
                  if (_isRegisterMode) ...[
                    const SizedBox(height: 12),
                    TextField(
                      controller: _confirmPasswordController,
                      enabled: !_connecting,
                      obscureText: true,
                      decoration:
                          const InputDecoration(labelText: 'Confirm Password'),
                    ),
                    if (_needsToken) ...[
                      const SizedBox(height: 12),
                      TextField(
                        controller: _tokenController,
                        enabled: !_connecting,
                        decoration: const InputDecoration(
                          labelText: 'Registration Token',
                        ),
                      ),
                    ],
                  ],
                  const SizedBox(height: 16),
                  ElevatedButton(
                    onPressed: _connecting
                        ? null
                        : (_isRegisterMode ? _register : _login),
                    child: Text(_isRegisterMode ? 'Register' : 'Login'),
                  ),
                  if (_status != null) ...[
                    const SizedBox(height: 16),
                    Text(
                      _status!,
                      textAlign: TextAlign.center,
                      style: TextStyle(
                        color: _status!.startsWith('Error') ||
                                _status == 'Passwords do not match' ||
                                _status ==
                                    'Registration token is required'
                            ? Colors.red
                            : AppColors.textSecondary,
                      ),
                    ),
                  ],
                  const SizedBox(height: 16),
                  if (_registrationAvailable)
                    TextButton(
                      onPressed: _connecting
                          ? null
                          : () {
                              setState(() {
                                _isRegisterMode = !_isRegisterMode;
                                _status = null;
                              });
                            },
                      child: Text(
                        _isRegisterMode
                            ? 'Already have an account? Login'
                            : "Don't have an account? Register",
                      ),
                    )
                  else
                    Text(
                      'Registration is disabled on this server',
                      textAlign: TextAlign.center,
                      style: TextStyle(
                        color: AppColors.textSecondary,
                        fontSize: 13,
                      ),
                    ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}
