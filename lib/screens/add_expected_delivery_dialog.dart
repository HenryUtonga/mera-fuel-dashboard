import 'package:flutter/material.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import 'package:uuid/uuid.dart';

import '../services/dashboard_service.dart';

class AddExpectedDeliveryDialog extends StatefulWidget {
  const AddExpectedDeliveryDialog({super.key});

  @override
  State<AddExpectedDeliveryDialog> createState() =>
      _AddExpectedDeliveryDialogState();
}

class _AddExpectedDeliveryDialogState
    extends State<AddExpectedDeliveryDialog> {
  final _db = Supabase.instance.client;
  final _dashboardService = DashboardService();
  final _formKey = GlobalKey<FormState>();

  final _quantityController = TextEditingController();
  final _notesController = TextEditingController();

  final String _deliveryId = const Uuid().v4();

  List<Map<String, dynamic>> _stations = [];

  String? _stationId;
  String _product = 'PETROL';

  late DateTime _deliveryDate;
  late TimeOfDay _deliveryTime;

  bool _loading = true;
  bool _saving = false;

  String? _error;

  @override
  void initState() {
    super.initState();

    final malawiNow =
        DateTime.now().toUtc().add(const Duration(hours: 2));

    _deliveryDate = DateTime(
      malawiNow.year,
      malawiNow.month,
      malawiNow.day,
    );

    _deliveryTime = TimeOfDay(
      hour: malawiNow.hour,
      minute: malawiNow.minute,
    );

    _loadStations();
  }

  @override
  void dispose() {
    _quantityController.dispose();
    _notesController.dispose();
    super.dispose();
  }

  Future<void> _loadStations() async {
    try {
      final user = _db.auth.currentUser;

      if (user == null) {
        throw Exception('Please log in again.');
      }

      final profile = await _db
          .from('staff_profiles')
          .select('role, active, omc_id')
          .eq('id', user.id)
          .single();

      if (profile['role'] != 'OMC' ||
          profile['active'] != true ||
          profile['omc_id'] == null) {
        throw Exception(
          'Only active OMC users can record expected deliveries.',
        );
      }

      final allowed = await _db.rpc('can_access_dashboard');

      if (allowed != true) {
        throw Exception('Dashboard access is disabled.');
      }

      final rows =
          await _dashboardService.getStationIntelligence();

      final stations = rows.where((row) {
        return row['active'] == true &&
            row['filling_station_id'] != null;
      }).toList();

      stations.sort(
        (a, b) => a['filling_station_name']
            .toString()
            .compareTo(
              b['filling_station_name'].toString(),
            ),
      );

      if (!mounted) return;

      setState(() {
        _stations = stations;
        _loading = false;

        if (_stations.isEmpty) {
          _error =
              'No active filling stations are available for your OMC.';
        }
      });
    } catch (e) {
      if (!mounted) return;

      setState(() {
        _loading = false;
        _error = 'Unable to load filling stations: $e';
      });
    }
  }

  Future<void> _selectDate() async {
    final selected = await showDatePicker(
      context: context,
      initialDate: _deliveryDate,
      firstDate: DateTime(2000),
      lastDate: DateTime(2100),
    );

    if (selected != null && mounted) {
      setState(() => _deliveryDate = selected);
    }
  }

  Future<void> _selectTime() async {
    final selected = await showTimePicker(
      context: context,
      initialTime: _deliveryTime,
    );

    if (selected != null && mounted) {
      setState(() => _deliveryTime = selected);
    }
  }

  String _formatDate(DateTime date) {
    final day = date.day.toString().padLeft(2, '0');
    final month = date.month.toString().padLeft(2, '0');

    return '$day/$month/${date.year}';
  }

  Future<void> _submit() async {
    if (_saving || _loading) return;

    if (!_formKey.currentState!.validate()) {
      return;
    }

    if (_stationId == null) {
      setState(() {
        _error = 'Please select a filling station.';
      });
      return;
    }

    final quantity = double.tryParse(
      _quantityController.text.trim(),
    );

    if (quantity == null ||
        !quantity.isFinite ||
        quantity <= 0) {
      setState(() {
        _error = 'Enter a valid quantity greater than zero.';
      });
      return;
    }

    setState(() {
      _saving = true;
      _error = null;
    });

    try {
      // Interpret the selected date and time as Malawi time.
      // Malawi is UTC+2 throughout the year.

      final expectedDeliveryUtc = DateTime.utc(
        _deliveryDate.year,
        _deliveryDate.month,
        _deliveryDate.day,
        _deliveryTime.hour,
        _deliveryTime.minute,
      ).subtract(const Duration(hours: 2));

      final recordedAt = DateTime.now().toUtc();

      final notes = _notesController.text.trim();

      // Use the same RPC and database table as Android.

      final result = await _db.rpc(
        'submit_expected_delivery',
        params: {
          'p_id': _deliveryId,
          'p_filling_station_id': _stationId,
          'p_product': _product,
          'p_quantity_litres': quantity,
          'p_expected_delivery_at':
              expectedDeliveryUtc.toIso8601String(),
          'p_recorded_at':
              recordedAt.toIso8601String(),
          'p_device_id': 'WEB_DASHBOARD',
          'p_notes': notes.isEmpty ? null : notes,
          'p_created_at':
              recordedAt.toIso8601String(),
        },
      );

      if (result == null ||
          result.toString() != _deliveryId) {
        throw Exception(
          'The delivery submission could not be confirmed.',
        );
      }

      if (!mounted) return;

      Navigator.of(context).pop(_deliveryDate);
    } on PostgrestException catch (e) {
      if (!mounted) return;

      setState(() {
        _error = e.message;
        _saving = false;
      });
    } catch (e) {
      if (!mounted) return;

      setState(() {
        _error = 'Unable to submit expected delivery: $e';
        _saving = false;
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    return PopScope(
      canPop: !_saving,
      child: AlertDialog(
        title: const Text('Record Expected Delivery'),
        content: SizedBox(
          width: 520,
          child: _loading
              ? const SizedBox(
                  height: 160,
                  child: Center(
                    child: CircularProgressIndicator(),
                  ),
                )
              : SingleChildScrollView(
                  child: Form(
                    key: _formKey,
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      crossAxisAlignment:
                          CrossAxisAlignment.start,
                      children: [
                        const Text(
                          'Submit an expected fuel delivery '
                          'for your filling station.',
                        ),

                        const SizedBox(height: 20),

                        DropdownButtonFormField<String>(
                          initialValue: _stationId,
                          isExpanded: true,
                          decoration: const InputDecoration(
                            labelText: 'Filling station *',
                            border: OutlineInputBorder(),
                            prefixIcon: Icon(
                              Icons.local_gas_station_outlined,
                            ),
                          ),
                          items: _stations.map((station) {
                            final id = station[
                                    'filling_station_id']
                                .toString();

                            final name = station[
                                    'filling_station_name']
                                .toString();

                            final district =
                                station['district_name']
                                        ?.toString() ??
                                    '';

                            return DropdownMenuItem<String>(
                              value: id,
                              child: Text(
                                district.isEmpty
                                    ? name
                                    : '$name ($district)',
                                overflow: TextOverflow.ellipsis,
                              ),
                            );
                          }).toList(),
                          onChanged: _saving
                              ? null
                              : (value) {
                                  setState(() {
                                    _stationId = value;
                                  });
                                },
                          validator: (value) {
                            if (value == null) {
                              return 'Select a filling station.';
                            }
                            return null;
                          },
                        ),

                        const SizedBox(height: 16),

                        DropdownButtonFormField<String>(
                          initialValue: _product,
                          decoration: const InputDecoration(
                            labelText: 'Fuel product *',
                            border: OutlineInputBorder(),
                            prefixIcon: Icon(
                              Icons.water_drop_outlined,
                            ),
                          ),
                          items: const [
                            DropdownMenuItem(
                              value: 'PETROL',
                              child: Text('Petrol'),
                            ),
                            DropdownMenuItem(
                              value: 'DIESEL',
                              child: Text('Diesel'),
                            ),
                            DropdownMenuItem(
                              value: 'PARAFFIN',
                              child: Text('Paraffin'),
                            ),
                          ],
                          onChanged: _saving
                              ? null
                              : (value) {
                                  if (value != null) {
                                    setState(() {
                                      _product = value;
                                    });
                                  }
                                },
                        ),

                        const SizedBox(height: 16),

                        TextFormField(
                          controller: _quantityController,
                          enabled: !_saving,
                          keyboardType:
                              const TextInputType.numberWithOptions(
                            decimal: true,
                          ),
                          decoration: const InputDecoration(
                            labelText: 'Quantity in litres *',
                            suffixText: 'L',
                            border: OutlineInputBorder(),
                            prefixIcon: Icon(
                              Icons.local_shipping_outlined,
                            ),
                          ),
                          validator: (value) {
                            final quantity = double.tryParse(
                              value?.trim() ?? '',
                            );

                            if (quantity == null ||
                                !quantity.isFinite ||
                                quantity <= 0) {
                              return 'Enter a valid quantity.';
                            }

                            return null;
                          },
                        ),

                        const SizedBox(height: 16),

                        const Text(
                          'Expected delivery date and time '
                          '(Malawi time)',
                          style: TextStyle(
                            fontWeight: FontWeight.w600,
                          ),
                        ),

                        const SizedBox(height: 8),

                        Wrap(
                          spacing: 12,
                          runSpacing: 12,
                          children: [
                            OutlinedButton.icon(
                              onPressed:
                                  _saving ? null : _selectDate,
                              icon: const Icon(
                                Icons.calendar_today_outlined,
                              ),
                              label: Text(
                                _formatDate(_deliveryDate),
                              ),
                            ),
                            OutlinedButton.icon(
                              onPressed:
                                  _saving ? null : _selectTime,
                              icon: const Icon(
                                Icons.access_time,
                              ),
                              label: Text(
                                _deliveryTime.format(context),
                              ),
                            ),
                          ],
                        ),

                        const SizedBox(height: 16),

                        TextFormField(
                          controller: _notesController,
                          enabled: !_saving,
                          maxLines: 3,
                          decoration: const InputDecoration(
                            labelText: 'Notes (optional)',
                            border: OutlineInputBorder(),
                            alignLabelWithHint: true,
                          ),
                        ),

                        const SizedBox(height: 16),

                        const Text(
                          'This delivery will be saved to the '
                          'central MERA Fuel Control database.',
                          style: TextStyle(
                            color: Colors.black54,
                            fontSize: 12,
                          ),
                        ),

                        if (_error != null) ...[
                          const SizedBox(height: 16),
                          Container(
                            width: double.infinity,
                            padding: const EdgeInsets.all(12),
                            decoration: BoxDecoration(
                              color: Colors.red.shade50,
                              borderRadius:
                                  BorderRadius.circular(8),
                            ),
                            child: Text(
                              _error!,
                              style: TextStyle(
                                color: Colors.red.shade900,
                              ),
                            ),
                          ),
                        ],

                        if (_saving) ...[
                          const SizedBox(height: 16),
                          const LinearProgressIndicator(),
                        ],
                      ],
                    ),
                  ),
                ),
        ),
        actions: [
          TextButton(
            onPressed: _saving
                ? null
                : () => Navigator.of(context).pop(),
            child: const Text('Cancel'),
          ),
          FilledButton.icon(
            onPressed:
                _saving || _loading || _stations.isEmpty
                    ? null
                    : _submit,
            icon: const Icon(Icons.save_outlined),
            label: Text(
              _saving ? 'Submitting...' : 'Submit delivery',
            ),
          ),
        ],
      ),
    );
  }
}