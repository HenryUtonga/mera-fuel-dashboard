import 'package:flutter/material.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

class SetPasswordPage extends StatefulWidget {
  const SetPasswordPage({
    super.key,
    required this.isCustomer,
    required this.expectedUserId,
    required this.onCompleted,
  });

  final bool isCustomer;
  final String expectedUserId;
  final Future<void> Function() onCompleted;

  @override
  State<SetPasswordPage> createState() => _SetPasswordPageState();
}

class _SetPasswordPageState extends State<SetPasswordPage> {
  final _formKey = GlobalKey<FormState>();

  final _passwordController = TextEditingController();
  final _confirmController = TextEditingController();

  final _supabase = Supabase.instance.client;

  bool _hidePassword = true;
  bool _hideConfirm = true;
  bool _saving = false;
  bool _completed = false;

  String? _error;

  int get _minimumLength => widget.isCustomer ? 12 : 8;

  @override
  void dispose() {
    _passwordController.dispose();
    _confirmController.dispose();
    super.dispose();
  }

  Future<void> _setPassword() async {
    if (_saving || _completed) return;

    if (!_formKey.currentState!.validate()) return;

    if (_supabase.auth.currentSession == null ||
        _supabase.auth.currentUser?.id != widget.expectedUserId) {
      setState(() {
        _error =
            'Your invitation session has expired. '
            'Please contact your administrator for a new link.';
      });
      return;
    }

    setState(() {
      _saving = true;
      _error = null;
    });

    try {
      final verifiedUser = await _supabase.auth.getUser();

      if (verifiedUser.user?.id != widget.expectedUserId ||
          _supabase.auth.currentUser?.id != widget.expectedUserId) {
        throw AuthException('Your invitation session is no longer valid.');
      }

      await _supabase.auth.updateUser(
        UserAttributes(password: _passwordController.text),
      );

      _passwordController.clear();
      _confirmController.clear();

      if (!mounted) return;

      setState(() {
        _completed = true;
      });
    } on AuthException catch (error) {
      if (!mounted) return;

      setState(() {
        _error = error.message;
      });
    } catch (_) {
      if (!mounted) return;

      setState(() {
        _error =
            'Unable to set your password. '
            'Please try again.';
      });
    } finally {
      if (mounted) {
        setState(() {
          _saving = false;
        });
      }
    }
  }

  Future<void> _continueToLogin() async {
    if (_saving) return;

    setState(() {
      _saving = true;
      _error = null;
    });

    try {
      await widget.onCompleted();
    } catch (_) {
      if (!mounted) return;

      setState(() {
        _error = 'Unable to continue. Please try again.';
      });
    } finally {
      if (mounted) {
        setState(() {
          _saving = false;
        });
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);

    return Scaffold(
      backgroundColor: const Color(0xFFF3F6FA),
      body: SafeArea(
        child: Center(
          child: SingleChildScrollView(
            padding: const EdgeInsets.all(24),
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 480),
              child: Card(
                elevation: 3,
                child: Padding(
                  padding: const EdgeInsets.all(28),
                  child: Form(
                    key: _formKey,
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        Icon(
                          _completed
                              ? Icons.check_circle_outline
                              : Icons.lock_outline,
                          size: 64,
                          color: _completed
                              ? Colors.green
                              : theme.colorScheme.primary,
                        ),

                        const SizedBox(height: 20),

                        Text(
                          'MERA Fuel Control',
                          textAlign: TextAlign.center,
                          style: theme.textTheme.headlineSmall?.copyWith(
                            fontWeight: FontWeight.bold,
                          ),
                        ),

                        const SizedBox(height: 8),

                        Text(
                          widget.isCustomer
                              ? 'Registered Customer Portal'
                              : 'OMC Account',
                          textAlign: TextAlign.center,
                          style: theme.textTheme.titleMedium,
                        ),

                        const SizedBox(height: 24),

                        if (_completed) ...[
                          Text(
                            'Password created successfully',
                            textAlign: TextAlign.center,
                            style: theme.textTheme.titleLarge,
                          ),

                          const SizedBox(height: 12),

                          const Text(
                            'Your password has been saved. '
                            'You can now sign in using your '
                            'email address and new password.',
                            textAlign: TextAlign.center,
                          ),

                          const SizedBox(height: 24),

                          FilledButton(
                            onPressed: _saving ? null : _continueToLogin,
                            child: const Text('Continue to Login'),
                          ),
                        ] else ...[
                          Text(
                            'Create your password',
                            textAlign: TextAlign.center,
                            style: theme.textTheme.titleLarge,
                          ),

                          const SizedBox(height: 12),

                          const Text(
                            'Welcome to the MERA Fuel Control '
                            'System. Set your password to '
                            'complete your account registration.',
                            textAlign: TextAlign.center,
                          ),

                          const SizedBox(height: 24),

                          TextFormField(
                            controller: _passwordController,
                            obscureText: _hidePassword,
                            enabled: !_saving,
                            autocorrect: false,
                            enableSuggestions: false,
                            autofillHints: const [AutofillHints.newPassword],
                            decoration: InputDecoration(
                              labelText: 'New password',
                              border: const OutlineInputBorder(),
                              prefixIcon: const Icon(Icons.lock_outline),
                              suffixIcon: IconButton(
                                onPressed: () {
                                  setState(() {
                                    _hidePassword = !_hidePassword;
                                  });
                                },
                                icon: Icon(
                                  _hidePassword
                                      ? Icons.visibility
                                      : Icons.visibility_off,
                                ),
                              ),
                            ),
                            validator: (value) {
                              if (value == null || value.isEmpty) {
                                return 'Enter a password.';
                              }

                              if (value.length < _minimumLength) {
                                return 'Use at least '
                                    '$_minimumLength characters.';
                              }

                              if (value.length > 128) {
                                return 'Use no more than '
                                    '128 characters.';
                              }

                              return null;
                            },
                          ),

                          const SizedBox(height: 16),

                          TextFormField(
                            controller: _confirmController,
                            obscureText: _hideConfirm,
                            enabled: !_saving,
                            autocorrect: false,
                            enableSuggestions: false,
                            decoration: InputDecoration(
                              labelText: 'Confirm password',
                              border: const OutlineInputBorder(),
                              prefixIcon: const Icon(Icons.lock_outline),
                              suffixIcon: IconButton(
                                onPressed: () {
                                  setState(() {
                                    _hideConfirm = !_hideConfirm;
                                  });
                                },
                                icon: Icon(
                                  _hideConfirm
                                      ? Icons.visibility
                                      : Icons.visibility_off,
                                ),
                              ),
                            ),
                            validator: (value) {
                              if (value != _passwordController.text) {
                                return 'Passwords do not match.';
                              }

                              return null;
                            },
                          ),

                          const SizedBox(height: 12),

                          Text(
                            'Password must contain at least '
                            '$_minimumLength characters.',
                            style: theme.textTheme.bodySmall,
                          ),

                          const SizedBox(height: 24),

                          FilledButton(
                            onPressed: _saving ? null : _setPassword,
                            child: _saving
                                ? const SizedBox(
                                    width: 22,
                                    height: 22,
                                    child: CircularProgressIndicator(
                                      strokeWidth: 2,
                                    ),
                                  )
                                : const Text('Set Password'),
                          ),
                        ],

                        if (_error != null) ...[
                          const SizedBox(height: 16),
                          Text(
                            _error!,
                            textAlign: TextAlign.center,
                            style: TextStyle(color: theme.colorScheme.error),
                          ),
                        ],

                        const SizedBox(height: 24),

                        Text(
                          'Malawi Energy Regulatory Authority',
                          textAlign: TextAlign.center,
                          style: theme.textTheme.bodySmall,
                        ),
                      ],
                    ),
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}
