import 'package:flutter/material.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

class FuelOmcUsersDialog extends StatefulWidget {
  final Map<String, dynamic> omc;

  const FuelOmcUsersDialog({super.key, required this.omc});

  @override
  State<FuelOmcUsersDialog> createState() => _FuelOmcUsersDialogState();
}

class _FuelOmcUsersDialogState extends State<FuelOmcUsersDialog> {
  final _db = Supabase.instance.client;

  bool _loading = true;
  bool _busy = false;
  String? _error;

  List<Map<String, dynamic>> _users = [];

  String get _omcId => widget.omc['id'].toString();

  String get _omcName => widget.omc['name']?.toString() ?? 'OMC';

  bool get _omcActive => widget.omc['active'] == true;

  String _show(dynamic value) {
    if (value == null || value.toString().trim().isEmpty) {
      return '—';
    }

    return value.toString();
  }

  void _notice(String message) {
    if (!mounted) return;

    ScaffoldMessenger.of(
      context,
    ).showSnackBar(SnackBar(content: Text(message)));
  }

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    if (!mounted) return;

    setState(() {
      _loading = true;
      _error = null;
    });

    try {
      final rows = await _db.rpc(
        'list_fuel_request_omc_users',
        params: {'p_omc_id': _omcId},
      );

      if (!mounted) return;

      setState(() {
        _users = List<Map<String, dynamic>>.from(rows);
      });
    } catch (e) {
      if (mounted) {
        setState(() => _error = e.toString());
      }
    } finally {
      if (mounted) {
        setState(() => _loading = false);
      }
    }
  }

  Future<T?> _dialog<T>({required WidgetBuilder builder}) async {
    final route = DialogRoute<T>(
      context: context,
      builder: builder,
      barrierDismissible: false,
    );

    final result = await Navigator.of(
      context,
      rootNavigator: true,
    ).push<T>(route);

    await route.completed;

    return result;
  }

  Future<void> _invoke(String action, Map<String, dynamic> payload) async {
    try {
      final response = await _db.functions.invoke(
        'admin-manage-omc-user',
        body: {...payload, 'action': action, 'omc_id': _omcId},
      );

      final data = response.data;

      if (response.status < 200 ||
          response.status >= 300 ||
          data is! Map ||
          data['success'] != true) {
        throw Exception(
          data is Map
              ? data['message'] ?? data['error'] ?? 'Operation failed.'
              : 'Operation failed.',
        );
      }
    } on FunctionException catch (e) {
      final details = e.details;

      if (details is Map) {
        final message = details['message'] ?? details['error'];

        if (message != null && message.toString().trim().isNotEmpty) {
          throw Exception(message.toString());
        }
      }

      throw Exception(
        'Account operation failed (HTTP ${e.status}). '
        'Please try again or contact the administrator.',
      );
    }
  }

  Future<void> _runAction({
    required String action,
    required Map<String, dynamic> payload,
    required String successMessage,
  }) async {
    if (_busy || !mounted) return;

    setState(() => _busy = true);

    try {
      await _invoke(action, payload);

      if (!mounted) return;

      _notice(successMessage);
      await _load();
    } catch (e) {
      _notice('Operation failed: $e');
    } finally {
      if (mounted) {
        setState(() => _busy = false);
      }
    }
  }

  // -------------------------------------------------------
  // CREATE OR EDIT USER
  // -------------------------------------------------------

  Future<void> _editUser([Map<String, dynamic>? user]) async {
    final creating = user == null;

    final name = TextEditingController(
      text: user?['full_name']?.toString() ?? '',
    );

    final email = TextEditingController(text: user?['email']?.toString() ?? '');

    final staffNumber = TextEditingController(
      text: user?['staff_number']?.toString() ?? '',
    );

    final password = TextEditingController();
    final confirmPassword = TextEditingController();

    String registrationMethod = 'INVITATION';

    bool active = true;
    bool dashboardAccess = false;
    bool obscurePassword = true;
    bool saving = false;

    String? error;

    try {
      final saved = await _dialog<bool>(
        builder: (dialogContext) => StatefulBuilder(
          builder: (context, update) => PopScope(
            canPop: !saving,
            child: AlertDialog(
              title: Text(creating ? 'Add OMC User' : 'Edit OMC User'),
              content: SizedBox(
                width: 500,
                child: SingleChildScrollView(
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        _omcName,
                        style: const TextStyle(fontWeight: FontWeight.bold),
                      ),
                      const SizedBox(height: 16),
                      TextField(
                        controller: name,
                        enabled: !saving,
                        decoration: const InputDecoration(
                          labelText: 'Full name *',
                          border: OutlineInputBorder(),
                        ),
                      ),
                      const SizedBox(height: 12),
                      TextField(
                        controller: email,
                        enabled: !saving,
                        keyboardType: TextInputType.emailAddress,
                        decoration: const InputDecoration(
                          labelText: 'Email address *',
                          border: OutlineInputBorder(),
                        ),
                      ),
                      const SizedBox(height: 12),
                      TextField(
                        controller: staffNumber,
                        enabled: !saving,
                        decoration: const InputDecoration(
                          labelText: 'Staff number (optional)',
                          border: OutlineInputBorder(),
                        ),
                      ),

                      if (creating) ...[
                        const SizedBox(height: 20),
                        const Text(
                          'Account registration',
                          style: TextStyle(fontWeight: FontWeight.bold),
                        ),
                        const SizedBox(height: 8),
                        DropdownButtonFormField<String>(
                          initialValue: registrationMethod,
                          isExpanded: true,
                          decoration: const InputDecoration(
                            labelText: 'Registration method',
                            border: OutlineInputBorder(),
                          ),
                          items: const [
                            DropdownMenuItem(
                              value: 'INVITATION',
                              child: Text('Send email invitation'),
                            ),
                            DropdownMenuItem(
                              value: 'PASSWORD',
                              child: Text('Set initial password'),
                            ),
                          ],
                          onChanged: saving
                              ? null
                              : (value) {
                                  if (value != null) {
                                    update(() {
                                      registrationMethod = value;
                                      password.clear();
                                      confirmPassword.clear();
                                    });
                                  }
                                },
                        ),
                        const SizedBox(height: 8),
                        if (registrationMethod == 'INVITATION')
                          const Text(
                            'An invitation will be sent '
                            'to the supplied email address.',
                          ),

                        if (registrationMethod == 'PASSWORD') ...[
                          const SizedBox(height: 12),
                          TextField(
                            controller: password,
                            enabled: !saving,
                            obscureText: obscurePassword,
                            autocorrect: false,
                            enableSuggestions: false,
                            decoration: InputDecoration(
                              labelText: 'Initial password *',
                              helperText: 'Minimum 8 characters',
                              border: const OutlineInputBorder(),
                              suffixIcon: IconButton(
                                onPressed: saving
                                    ? null
                                    : () => update(() {
                                        obscurePassword = !obscurePassword;
                                      }),
                                icon: Icon(
                                  obscurePassword
                                      ? Icons.visibility
                                      : Icons.visibility_off,
                                ),
                              ),
                            ),
                          ),
                          const SizedBox(height: 12),
                          TextField(
                            controller: confirmPassword,
                            enabled: !saving,
                            obscureText: obscurePassword,
                            autocorrect: false,
                            enableSuggestions: false,
                            decoration: const InputDecoration(
                              labelText: 'Confirm password *',
                              border: OutlineInputBorder(),
                            ),
                          ),
                        ],

                        const Divider(height: 28),

                        SwitchListTile(
                          contentPadding: EdgeInsets.zero,
                          title: const Text('Account active'),
                          value: active,
                          onChanged: saving
                              ? null
                              : (value) => update(() {
                                  active = value;
                                  if (!active) {
                                    dashboardAccess = false;
                                  }
                                }),
                        ),

                        SwitchListTile(
                          contentPadding: EdgeInsets.zero,
                          title: const Text('Dashboard access'),
                          subtitle: const Text(
                            'View authorized information '
                            'for this OMC only.',
                          ),
                          value: dashboardAccess,
                          onChanged: saving || !active
                              ? null
                              : (value) =>
                                    update(() => dashboardAccess = value),
                        ),
                      ],

                      if (error != null)
                        Padding(
                          padding: const EdgeInsets.only(top: 12),
                          child: Text(
                            error!,
                            style: const TextStyle(color: Colors.red),
                          ),
                        ),

                      if (saving)
                        const Padding(
                          padding: EdgeInsets.only(top: 12),
                          child: LinearProgressIndicator(),
                        ),
                    ],
                  ),
                ),
              ),
              actions: [
                TextButton(
                  onPressed: saving
                      ? null
                      : () => Navigator.pop(context, false),
                  child: const Text('Cancel'),
                ),
                FilledButton(
                  onPressed: saving
                      ? null
                      : () async {
                          if (name.text.trim().isEmpty ||
                              email.text.trim().isEmpty) {
                            update(() {
                              error =
                                  'Full name and email '
                                  'address are required.';
                            });
                            return;
                          }

                          final validEmail = RegExp(
                            r'^[^@\s]+@[^@\s]+\.[^@\s]+$',
                          ).hasMatch(email.text.trim());

                          if (!validEmail) {
                            update(() {
                              error = 'Enter a valid email address.';
                            });
                            return;
                          }

                          if (creating && registrationMethod == 'PASSWORD') {
                            if (password.text.length < 8 ||
                                password.text.length > 128) {
                              update(() {
                                error =
                                    'Password must contain '
                                    '8 to 128 characters.';
                              });
                              return;
                            }

                            if (password.text != confirmPassword.text) {
                              update(() {
                                error = 'Passwords do not match.';
                              });
                              return;
                            }
                          }

                          update(() {
                            saving = true;
                            error = null;
                          });

                          try {
                            final payload = <String, dynamic>{
                              'full_name': name.text.trim(),
                              'email': email.text.trim(),
                              'staff_number': staffNumber.text.trim().isEmpty
                                  ? null
                                  : staffNumber.text.trim(),
                            };

                            if (creating) {
                              payload.addAll({
                                'registration_method': registrationMethod,
                                'active': active,
                                'dashboard_access': dashboardAccess,
                                if (registrationMethod == 'PASSWORD')
                                  'initial_password': password.text,
                              });
                            } else {
                              payload['staff_id'] = user['id'];
                            }

                            await _invoke(
                              creating ? 'CREATE' : 'UPDATE',
                              payload,
                            );

                            if (context.mounted) {
                              Navigator.pop(context, true);
                            }
                          } catch (e) {
                            if (context.mounted) {
                              update(() {
                                saving = false;
                                error = 'Save failed: $e';
                              });
                            }
                          }
                        },
                  child: Text(
                    saving
                        ? 'Saving...'
                        : creating
                        ? 'Create account'
                        : 'Save changes',
                  ),
                ),
              ],
            ),
          ),
        ),
      );

      if (saved == true && mounted) {
        _notice(
          creating
              ? registrationMethod == 'INVITATION'
                    ? 'Account created. Invitation requested.'
                    : 'User account created successfully.'
              : 'User details updated successfully.',
        );

        await _load();
      }
    } finally {
      name.dispose();
      email.dispose();
      staffNumber.dispose();
      password.dispose();
      confirmPassword.dispose();
    }
  }

  // -------------------------------------------------------
  // RESET PASSWORD
  // -------------------------------------------------------

  Future<void> _resetPassword(Map<String, dynamic> user) async {
    final password = TextEditingController();
    final confirmation = TextEditingController();

    bool obscure = true;
    bool saving = false;

    String? error;

    try {
      final saved = await _dialog<bool>(
        builder: (dialogContext) => StatefulBuilder(
          builder: (context, update) => PopScope(
            canPop: !saving,
            child: AlertDialog(
              title: const Text('Reset Password'),
              content: SizedBox(
                width: 440,
                child: SingleChildScrollView(
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        _show(user['full_name']),
                        style: const TextStyle(fontWeight: FontWeight.bold),
                      ),
                      Text(_show(user['email'])),
                      const SizedBox(height: 16),
                      TextField(
                        controller: password,
                        enabled: !saving,
                        obscureText: obscure,
                        autocorrect: false,
                        enableSuggestions: false,
                        decoration: InputDecoration(
                          labelText: 'New password *',
                          helperText: 'Minimum 8 characters',
                          border: const OutlineInputBorder(),
                          suffixIcon: IconButton(
                            onPressed: saving
                                ? null
                                : () => update(() => obscure = !obscure),
                            icon: Icon(
                              obscure ? Icons.visibility : Icons.visibility_off,
                            ),
                          ),
                        ),
                      ),
                      const SizedBox(height: 12),
                      TextField(
                        controller: confirmation,
                        enabled: !saving,
                        obscureText: obscure,
                        autocorrect: false,
                        enableSuggestions: false,
                        decoration: const InputDecoration(
                          labelText: 'Confirm new password *',
                          border: OutlineInputBorder(),
                        ),
                      ),
                      const SizedBox(height: 12),
                      const Text(
                        'Communicate the new password '
                        'securely to the account holder.',
                      ),
                      if (error != null)
                        Padding(
                          padding: const EdgeInsets.only(top: 12),
                          child: Text(
                            error!,
                            style: const TextStyle(color: Colors.red),
                          ),
                        ),
                      if (saving) const LinearProgressIndicator(),
                    ],
                  ),
                ),
              ),
              actions: [
                TextButton(
                  onPressed: saving
                      ? null
                      : () => Navigator.pop(context, false),
                  child: const Text('Cancel'),
                ),
                FilledButton(
                  onPressed: saving
                      ? null
                      : () async {
                          if (password.text.length < 8 ||
                              password.text.length > 128) {
                            update(() {
                              error =
                                  'Password must contain '
                                  '8 to 128 characters.';
                            });
                            return;
                          }

                          if (password.text != confirmation.text) {
                            update(() {
                              error = 'Passwords do not match.';
                            });
                            return;
                          }

                          update(() {
                            saving = true;
                            error = null;
                          });

                          try {
                            await _invoke('RESET_PASSWORD', {
                              'staff_id': user['id'],
                              'new_password': password.text,
                            });

                            if (context.mounted) {
                              Navigator.pop(context, true);
                            }
                          } catch (e) {
                            if (context.mounted) {
                              update(() {
                                saving = false;
                                error = 'Password reset failed: $e';
                              });
                            }
                          }
                        },
                  child: Text(saving ? 'Resetting...' : 'Reset password'),
                ),
              ],
            ),
          ),
        ),
      );

      if (saved == true && mounted) {
        _notice('Password reset successfully.');
      }
    } finally {
      password.dispose();
      confirmation.dispose();
    }
  }

  // -------------------------------------------------------
  // ACTIVATE OR DEACTIVATE USER
  // -------------------------------------------------------

  Future<void> _setActive(Map<String, dynamic> user) async {
    final enable = user['active'] != true;

    final confirmed = await _dialog<bool>(
      builder: (context) => AlertDialog(
        title: Text(enable ? 'Activate Account' : 'Deactivate Account'),
        content: Text(
          enable
              ? 'Activate ${_show(user['full_name'])}?'
              : 'Deactivate ${_show(user['full_name'])}? '
                    'This restricts the individual account '
                    'without deactivating the OMC or its '
                    'other users.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: const Text('Cancel'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(context, true),
            child: Text(enable ? 'Activate' : 'Deactivate'),
          ),
        ],
      ),
    );

    if (confirmed != true || !mounted) return;

    await _runAction(
      action: 'SET_ACTIVE',
      payload: {'staff_id': user['id'], 'active': enable},
      successMessage: enable
          ? 'User account activated.'
          : 'User account deactivated.',
    );
  }

  // -------------------------------------------------------
  // DASHBOARD PERMISSIONS
  // -------------------------------------------------------

  Future<void> _permissions(Map<String, dynamic> user) async {
    bool enabled = user['dashboard_access'] == true;

    final selected = await _dialog<bool>(
      builder: (dialogContext) => StatefulBuilder(
        builder: (context, update) => AlertDialog(
          title: const Text('User Permissions'),
          content: SizedBox(
            width: 440,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  _show(user['full_name']),
                  style: const TextStyle(fontWeight: FontWeight.bold),
                ),
                Text(_omcName),
                const Divider(height: 24),
                SwitchListTile(
                  contentPadding: EdgeInsets.zero,
                  title: const Text('Dashboard access'),
                  subtitle: const Text(
                    'View authorized dashboard '
                    'information for this OMC.',
                  ),
                  value: enabled,
                  onChanged: (value) {
                    if (value && (!_omcActive || user['active'] != true)) {
                      return;
                    }

                    update(() => enabled = value);
                  },
                ),
                if (!_omcActive || user['active'] != true)
                  const Text(
                    'Dashboard access cannot be granted '
                    'while the account or OMC is inactive.',
                  ),
                const SizedBox(height: 12),
                const Text(
                  'This permission does not grant MERA '
                  'fuel request approval authority.',
                ),
              ],
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(context, false),
              child: const Text('Cancel'),
            ),
            FilledButton(
              onPressed: () => Navigator.pop(context, true),
              child: const Text('Save permissions'),
            ),
          ],
        ),
      ),
    );

    if (selected != true || !mounted) return;

    if (enabled == (user['dashboard_access'] == true)) {
      return;
    }

    await _runAction(
      action: 'SET_DASHBOARD_ACCESS',
      payload: {'staff_id': user['id'], 'dashboard_access': enabled},
      successMessage: 'User permissions updated.',
    );
  }

  // -------------------------------------------------------
  // USER CARD
  // -------------------------------------------------------

  Widget _userCard(Map<String, dynamic> user) {
    final active = user['active'] == true;
    final dashboard = user['dashboard_access'] == true;

    return Card(
      margin: const EdgeInsets.only(bottom: 10),
      child: Padding(
        padding: const EdgeInsets.all(14),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const CircleAvatar(child: Icon(Icons.person_outline)),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        _show(user['full_name']),
                        style: const TextStyle(
                          fontSize: 16,
                          fontWeight: FontWeight.bold,
                        ),
                      ),
                      Text(_show(user['email'])),
                      Text(
                        'Staff number: '
                        '${_show(user['staff_number'])}',
                      ),
                    ],
                  ),
                ),
                Chip(
                  label: Text(active ? 'Active' : 'Inactive'),
                  avatar: Icon(
                    active ? Icons.check_circle_outline : Icons.block,
                    color: active ? Colors.green : Colors.red,
                    size: 18,
                  ),
                ),
              ],
            ),
            const Divider(height: 24),
            Wrap(
              spacing: 20,
              runSpacing: 6,
              children: [
                Text(
                  'Dashboard access: '
                  '${dashboard ? 'Enabled' : 'Disabled'}',
                ),
                Text(
                  'Effective access: '
                  '${dashboard && active && _omcActive ? 'Enabled' : 'Disabled'}',
                ),
                Text(
                  'Last sign-in: '
                  '${_show(user['last_sign_in_at'])}',
                ),
              ],
            ),
            const SizedBox(height: 12),
            Wrap(
              spacing: 8,
              runSpacing: 8,
              children: [
                OutlinedButton.icon(
                  onPressed: _busy ? null : () => _editUser(user),
                  icon: const Icon(Icons.edit_outlined),
                  label: const Text('Edit user'),
                ),
                OutlinedButton.icon(
                  onPressed: _busy ? null : () => _resetPassword(user),
                  icon: const Icon(Icons.key_outlined),
                  label: const Text('Reset password'),
                ),
                OutlinedButton.icon(
                  onPressed: _busy || (!active && !_omcActive)
                      ? null
                      : () => _setActive(user),
                  icon: Icon(active ? Icons.block : Icons.check_circle_outline),
                  label: Text(active ? 'Deactivate' : 'Activate'),
                ),
                OutlinedButton.icon(
                  onPressed: _busy ? null : () => _permissions(user),
                  icon: const Icon(Icons.admin_panel_settings_outlined),
                  label: const Text('Permissions'),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }

  // -------------------------------------------------------
  // MAIN DIALOG
  // -------------------------------------------------------

  @override
  Widget build(BuildContext context) {
    final activeCount = _users.where((user) => user['active'] == true).length;

    return PopScope(
      canPop: !_busy,
      child: AlertDialog(
        title: Text('Manage Users — $_omcName'),
        content: SizedBox(
          width: 850,
          height: 540,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Wrap(
                spacing: 12,
                runSpacing: 8,
                crossAxisAlignment: WrapCrossAlignment.center,
                children: [
                  Chip(label: Text('${_users.length} user accounts')),
                  Chip(label: Text('$activeCount active')),
                  FilledButton.icon(
                    onPressed: _busy || _loading || !_omcActive
                        ? null
                        : () => _editUser(),
                    icon: const Icon(Icons.person_add),
                    label: const Text('Add user'),
                  ),
                  OutlinedButton.icon(
                    onPressed: _busy || _loading ? null : _load,
                    icon: const Icon(Icons.refresh),
                    label: const Text('Refresh'),
                  ),
                ],
              ),
              const SizedBox(height: 12),

              if (!_omcActive)
                const Padding(
                  padding: EdgeInsets.only(bottom: 12),
                  child: Text(
                    'This OMC is inactive. Its users '
                    'cannot access protected OMC services.',
                    style: TextStyle(
                      color: Colors.red,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                ),

              if (_loading || _busy) const LinearProgressIndicator(),

              if (_error != null)
                Padding(
                  padding: const EdgeInsets.all(12),
                  child: SelectableText('Unable to load users: $_error'),
                ),

              if (!_loading && _error == null)
                Expanded(
                  child: _users.isEmpty
                      ? const Center(
                          child: Text(
                            'No user accounts have '
                            'been created for this OMC.',
                          ),
                        )
                      : ListView.builder(
                          itemCount: _users.length,
                          itemBuilder: (context, index) =>
                              _userCard(_users[index]),
                        ),
                ),
            ],
          ),
        ),
        actions: [
          TextButton(
            onPressed: _busy ? null : () => Navigator.pop(context),
            child: const Text('Close'),
          ),
        ],
      ),
    );
  }
}
