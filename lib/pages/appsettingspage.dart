import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:http/http.dart' as http;
import 'package:meter_reader_flutter/helpers/appsettings_helper.dart';
import 'package:meter_reader_flutter/helpers/blueprinter_helper.dart';
import 'package:meter_reader_flutter/models/features_model.dart';
import 'package:meter_reader_flutter/models/databaselog_model.dart';
import 'package:meter_reader_flutter/models/serversettings_model.dart';
import 'package:provider/provider.dart';

class AppSettingsPage extends StatefulWidget {
  const AppSettingsPage({super.key});

  @override
  State<AppSettingsPage> createState() => _AppSettingsPageState();
}

class _AppSettingsPageState extends State<AppSettingsPage> {
  final AppSettingsHelper _settingsHelper = AppSettingsHelper();
  List<FeatureModel> _features = [];
  List<DatabaseLogModel> _logs = [];
  ServerSettingsModel? _server;
  bool _loading = true;

  // Server settings controllers
  final TextEditingController _ipController = TextEditingController();
  final TextEditingController _portController = TextEditingController();
  final List<TextEditingController> _receiptMessageControllers =
      List.generate(3, (_) => TextEditingController());

  // Ping state
  bool _pinging = false;
  bool? _pingSuccess;
  String _pingMessage = '';
  bool _savingReceiptMessages = false;
  bool _importingReceiptMessages = false;
  bool _exportingReceiptMessages = false;
  bool _printingReceiptMessages = false;

  @override
  void initState() {
    super.initState();
    _loadData();
  }

  @override
  void dispose() {
    _ipController.dispose();
    _portController.dispose();
    for (final controller in _receiptMessageControllers) {
      controller.dispose();
    }
    super.dispose();
  }

  Future<void> _loadData() async {
    final features = await _settingsHelper.getAllFeatures();
    final logs = await _settingsHelper.getLogs();
    final server = await _settingsHelper.getServerSettings();
    final receiptMessages = await _settingsHelper.getReceiptMessages();
    if (!mounted) return;
    setState(() {
      _features = features;
      _logs = logs;
      _server = server;
      _ipController.text = server.ip;
      _portController.text = server.port.toString();
      for (var index = 0; index < _receiptMessageControllers.length; index++) {
        _receiptMessageControllers[index].text = receiptMessages[index];
      }
      _loading = false;
    });
  }

  Future<void> _toggle(String key, bool value) async {
    await _settingsHelper.setFeature(key, value);
    final features = await _settingsHelper.getAllFeatures();
    if (!mounted) return;
    setState(() => _features = features);
  }

  Future<void> _saveReceiptMessages() async {
    setState(() => _savingReceiptMessages = true);
    try {
      await _settingsHelper.saveReceiptMessages(
        _receiptMessageControllers
            .map((controller) => controller.text)
            .toList(),
      );
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Receipt messages saved')),
      );
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('Could not save receipt messages: $e')),
      );
    } finally {
      if (mounted) setState(() => _savingReceiptMessages = false);
    }
  }

  Future<void> _importReceiptMessages() async {
    setState(() => _importingReceiptMessages = true);
    try {
      final result = await FilePicker.platform.pickFiles(
        type: FileType.any,
        allowMultiple: false,
      );
      if (result == null || result.files.single.path == null) return;
      if (!result.files.single.name.toLowerCase().endsWith('.json')) {
        throw const FormatException('Please select a .json file');
      }

      final decoded = jsonDecode(
        await File(result.files.single.path!).readAsString(),
      );
      if (decoded is! Map<String, dynamic>) {
        throw const FormatException(
            'Expected a JSON object of receipt messages');
      }

      final messages = <String>[];
      for (var index = 1; index <= _receiptMessageControllers.length; index++) {
        final value = decoded['message$index'];
        if (value is! String) {
          throw FormatException('message$index must be a string');
        }
        messages.add(value);
      }

      await _settingsHelper.saveReceiptMessages(messages);
      if (!mounted) return;
      setState(() {
        for (var index = 0; index < messages.length; index++) {
          _receiptMessageControllers[index].text = messages[index];
        }
      });
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Receipt messages imported')),
      );
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('Could not import receipt messages: $e')),
      );
    } finally {
      if (mounted) setState(() => _importingReceiptMessages = false);
    }
  }

  Future<void> _exportReceiptMessages() async {
    setState(() => _exportingReceiptMessages = true);
    try {
      final messages = <String, String>{
        for (var index = 0; index < _receiptMessageControllers.length; index++)
          'message${index + 1}': _receiptMessageControllers[index].text,
      };
      final bytes = Uint8List.fromList(
        utf8.encode(const JsonEncoder.withIndent('  ').convert(messages)),
      );
      final path = await FilePicker.platform.saveFile(
        dialogTitle: 'Export receipt messages',
        fileName: 'receipt_messages.json',
        type: FileType.custom,
        allowedExtensions: ['json'],
        bytes: bytes,
      );
      if (path == null) return;

      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('Receipt messages exported to $path')),
      );
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('Could not export receipt messages: $e')),
      );
    } finally {
      if (mounted) setState(() => _exportingReceiptMessages = false);
    }
  }

  Future<void> _testPrintReceiptMessages() async {
    setState(() => _printingReceiptMessages = true);
    try {
      await context.read<BluePrinterHelper>().printReceiptNotice(
            _receiptMessageControllers[0].text,
            _receiptMessageControllers[1].text,
            _receiptMessageControllers[2].text,
          );
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Test receipt printed')),
      );
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('Could not print receipt messages: $e')),
      );
    } finally {
      if (mounted) setState(() => _printingReceiptMessages = false);
    }
  }

  Future<void> _saveServerSettings() async {
    final ip = _ipController.text.trim();
    final port = int.tryParse(_portController.text.trim()) ?? 8765;
    if (ip.isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Please enter a server IP address')),
      );
      return;
    }
    await _settingsHelper.saveServerSettings(ip: ip, port: port);
    if (!mounted) return;
    setState(() => _pingSuccess = null);
    ScaffoldMessenger.of(context).showSnackBar(
      const SnackBar(content: Text('Server settings saved')),
    );
  }

  Future<void> _pingServer() async {
    final ip = _ipController.text.trim();
    final port = int.tryParse(_portController.text.trim()) ?? 8765;
    if (ip.isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Enter an IP address first')),
      );
      return;
    }
    setState(() {
      _pinging = true;
      _pingSuccess = null;
      _pingMessage = '';
    });
    try {
      final uri = Uri.parse('http://$ip:$port/ping');
      final response = await http.get(uri).timeout(const Duration(seconds: 5));
      if (!mounted) return;
      if (response.statusCode == 200 &&
          response.body.contains('MRA_SERVER_OK')) {
        setState(() {
          _pingSuccess = true;
          _pingMessage = 'Server is reachable at $ip:$port';
        });
      } else {
        setState(() {
          _pingSuccess = false;
          _pingMessage = 'Server responded but returned an unexpected response';
        });
      }
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _pingSuccess = false;
        _pingMessage = 'Could not reach server at $ip:$port: $e';
      });
    } finally {
      if (mounted) setState(() => _pinging = false);
    }
  }

  String _formatDateTime(DateTime dt) {
    return '${dt.year}-${dt.month.toString().padLeft(2, '0')}-${dt.day.toString().padLeft(2, '0')} '
        '${dt.hour.toString().padLeft(2, '0')}:${dt.minute.toString().padLeft(2, '0')}';
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: const Color(0xFFF2F2F2),
      appBar: AppBar(
        title: const Text(
          'App Settings',
          style: TextStyle(fontWeight: FontWeight.w500),
        ),
        actions: [
          Padding(
            padding: const EdgeInsets.only(right: 16),
            child: Center(
              child: Container(
                padding:
                    const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
                decoration: BoxDecoration(
                  color: Colors.white.withOpacity(0.16),
                  borderRadius: BorderRadius.circular(20),
                  border: Border.all(color: Colors.white.withOpacity(0.5)),
                ),
                child: const Text(
                  'Version 2.10',
                  style: TextStyle(
                    color: Colors.white,
                    fontSize: 12,
                    fontWeight: FontWeight.w600,
                  ),
                ),
              ),
            ),
          ),
        ],
        backgroundColor: Colors.blue,
        foregroundColor: Colors.white,
        elevation: 0,
      ),
      body: _loading
          ? const Center(child: CircularProgressIndicator(color: Colors.blue))
          : ListView(
              padding: const EdgeInsets.all(16),
              children: [
                // ── Server Settings ────────────────────────
                const _SectionLabel(label: 'Server Settings'),
                const SizedBox(height: 8),
                Container(
                  decoration: BoxDecoration(
                    color: Colors.white,
                    borderRadius: BorderRadius.circular(12),
                    border: Border.all(color: Colors.black.withOpacity(0.08)),
                  ),
                  child: Column(
                    children: [
                      // IP field
                      Padding(
                        padding: const EdgeInsets.fromLTRB(14, 14, 14, 8),
                        child: TextField(
                          controller: _ipController,
                          keyboardType: TextInputType.number,
                          decoration: InputDecoration(
                            labelText: 'Server IP Address',
                            hintText: '192.168.1.1',
                            prefixIcon: const Icon(Icons.computer_outlined,
                                color: Colors.blue, size: 20),
                            border: OutlineInputBorder(
                                borderRadius: BorderRadius.circular(8)),
                            focusedBorder: OutlineInputBorder(
                              borderRadius: BorderRadius.circular(8),
                              borderSide: const BorderSide(color: Colors.blue),
                            ),
                            contentPadding: const EdgeInsets.symmetric(
                                horizontal: 12, vertical: 10),
                          ),
                          onChanged: (_) => setState(() => _pingSuccess = null),
                        ),
                      ),
                      // Port field
                      Padding(
                        padding: const EdgeInsets.fromLTRB(14, 0, 14, 14),
                        child: TextField(
                          controller: _portController,
                          keyboardType: TextInputType.number,
                          decoration: InputDecoration(
                            labelText: 'Server Port',
                            hintText: '8765',
                            prefixIcon: const Icon(Icons.lan_outlined,
                                color: Colors.blue, size: 20),
                            border: OutlineInputBorder(
                                borderRadius: BorderRadius.circular(8)),
                            focusedBorder: OutlineInputBorder(
                              borderRadius: BorderRadius.circular(8),
                              borderSide: const BorderSide(color: Colors.blue),
                            ),
                            contentPadding: const EdgeInsets.symmetric(
                                horizontal: 12, vertical: 10),
                          ),
                          onChanged: (_) => setState(() => _pingSuccess = null),
                        ),
                      ),
                      const Divider(height: 1, thickness: 0.5),
                      // Ping status
                      if (_pingSuccess != null)
                        Container(
                          margin: const EdgeInsets.fromLTRB(14, 12, 14, 0),
                          padding: const EdgeInsets.symmetric(
                              horizontal: 12, vertical: 8),
                          decoration: BoxDecoration(
                            color: _pingSuccess!
                                ? Colors.green.withOpacity(0.08)
                                : Colors.red.withOpacity(0.08),
                            borderRadius: BorderRadius.circular(8),
                            border: Border.all(
                              color: _pingSuccess!
                                  ? Colors.green.shade300
                                  : Colors.red.shade300,
                            ),
                          ),
                          child: Row(
                            children: [
                              Icon(
                                _pingSuccess!
                                    ? Icons.check_circle_outline
                                    : Icons.error_outline,
                                size: 16,
                                color: _pingSuccess!
                                    ? Colors.green.shade700
                                    : Colors.red.shade700,
                              ),
                              const SizedBox(width: 8),
                              Expanded(
                                child: Text(
                                  _pingMessage,
                                  style: TextStyle(
                                    fontSize: 12,
                                    fontWeight: FontWeight.w500,
                                    color: _pingSuccess!
                                        ? Colors.green.shade700
                                        : Colors.red.shade700,
                                  ),
                                ),
                              ),
                            ],
                          ),
                        ),
                      // Buttons
                      Padding(
                        padding: const EdgeInsets.all(14),
                        child: Row(
                          children: [
                            Expanded(
                              child: OutlinedButton.icon(
                                onPressed: _pinging ? null : _pingServer,
                                style: OutlinedButton.styleFrom(
                                  foregroundColor: Colors.blue,
                                  side: const BorderSide(color: Colors.blue),
                                  padding:
                                      const EdgeInsets.symmetric(vertical: 10),
                                  shape: RoundedRectangleBorder(
                                      borderRadius: BorderRadius.circular(8)),
                                ),
                                icon: _pinging
                                    ? const SizedBox(
                                        width: 14,
                                        height: 14,
                                        child: CircularProgressIndicator(
                                            strokeWidth: 2, color: Colors.blue),
                                      )
                                    : const Icon(Icons.wifi_find_outlined,
                                        size: 16),
                                label: Text(
                                  _pinging ? 'Pinging...' : 'Test Connection',
                                  style: const TextStyle(
                                      fontSize: 13,
                                      fontWeight: FontWeight.w600),
                                ),
                              ),
                            ),
                            const SizedBox(width: 10),
                            Expanded(
                              child: ElevatedButton.icon(
                                onPressed: _saveServerSettings,
                                style: ElevatedButton.styleFrom(
                                  backgroundColor: Colors.blue,
                                  foregroundColor: Colors.white,
                                  elevation: 0,
                                  padding:
                                      const EdgeInsets.symmetric(vertical: 10),
                                  shape: RoundedRectangleBorder(
                                      borderRadius: BorderRadius.circular(8)),
                                ),
                                icon: const Icon(Icons.save_outlined, size: 16),
                                label: const Text(
                                  'Save',
                                  style: TextStyle(
                                      fontSize: 13,
                                      fontWeight: FontWeight.w600),
                                ),
                              ),
                            ),
                          ],
                        ),
                      ),
                    ],
                  ),
                ),

                const SizedBox(height: 20),

                // ── Features ──────────────────────────────
                const _SectionLabel(label: 'Features'),
                const SizedBox(height: 8),
                Container(
                  decoration: BoxDecoration(
                    color: Colors.white,
                    borderRadius: BorderRadius.circular(12),
                    border: Border.all(color: Colors.black.withOpacity(0.08)),
                  ),
                  child: Column(
                    children: _features.asMap().entries.map((entry) {
                      final index = entry.key;
                      final feature = entry.value;
                      final isLast = index == _features.length - 1;

                      return Column(
                        children: [
                          Padding(
                            padding: const EdgeInsets.symmetric(
                                horizontal: 14, vertical: 4),
                            child: Row(
                              children: [
                                Expanded(
                                  child: Column(
                                    crossAxisAlignment:
                                        CrossAxisAlignment.start,
                                    children: [
                                      Text(
                                        feature.label,
                                        style: const TextStyle(
                                          fontSize: 14,
                                          fontWeight: FontWeight.w500,
                                          color: Colors.black87,
                                        ),
                                      ),
                                      Text(
                                        feature.enabled
                                            ? 'Enabled'
                                            : 'Disabled',
                                        style: TextStyle(
                                          fontSize: 12,
                                          color: feature.enabled
                                              ? Colors.blue
                                              : Colors.black45,
                                        ),
                                      ),
                                    ],
                                  ),
                                ),
                                Switch(
                                  value: feature.enabled,
                                  activeColor: Colors.blue,
                                  onChanged: (val) => _toggle(feature.key, val),
                                ),
                              ],
                            ),
                          ),
                          if (!isLast)
                            const Divider(
                                height: 1, thickness: 0.5, indent: 14),
                        ],
                      );
                    }).toList(),
                  ),
                ),

                const SizedBox(height: 20),

                // ── Receipt Messages ──────────────────────
                const _SectionLabel(label: 'Receipt Messages'),
                const SizedBox(height: 8),
                Container(
                  padding: const EdgeInsets.all(14),
                  decoration: BoxDecoration(
                    color: Colors.white,
                    borderRadius: BorderRadius.circular(12),
                    border: Border.all(color: Colors.black.withOpacity(0.08)),
                  ),
                  child: Column(
                    children: [
                      for (var index = 0;
                          index < _receiptMessageControllers.length;
                          index++) ...[
                        TextField(
                          controller: _receiptMessageControllers[index],
                          minLines: 2,
                          maxLines: 4,
                          decoration: InputDecoration(
                            labelText: 'Message ${index + 1}',
                            hintText: 'Enter a receipt message',
                            alignLabelWithHint: true,
                            border: OutlineInputBorder(
                              borderRadius: BorderRadius.circular(8),
                            ),
                            focusedBorder: OutlineInputBorder(
                              borderRadius: BorderRadius.circular(8),
                              borderSide: const BorderSide(color: Colors.blue),
                            ),
                          ),
                        ),
                        if (index < _receiptMessageControllers.length - 1)
                          const SizedBox(height: 12),
                      ],
                      const SizedBox(height: 14),
                      Row(
                        children: [
                          Expanded(
                            child: OutlinedButton.icon(
                              onPressed: _savingReceiptMessages ||
                                      _importingReceiptMessages ||
                                      _exportingReceiptMessages ||
                                      _printingReceiptMessages
                                  ? null
                                  : _importReceiptMessages,
                              style: OutlinedButton.styleFrom(
                                foregroundColor: Colors.blue,
                                side: BorderSide(
                                  color: Colors.blue.withValues(alpha: 0.5),
                                ),
                                padding:
                                    const EdgeInsets.symmetric(vertical: 12),
                                shape: RoundedRectangleBorder(
                                  borderRadius: BorderRadius.circular(8),
                                ),
                              ),
                              icon: _importingReceiptMessages
                                  ? const SizedBox(
                                      width: 16,
                                      height: 16,
                                      child: CircularProgressIndicator(
                                        strokeWidth: 2,
                                        color: Colors.blue,
                                      ),
                                    )
                                  : const Icon(Icons.upload_outlined, size: 18),
                              label: const Text('Import JSON'),
                            ),
                          ),
                          const SizedBox(width: 8),
                          Expanded(
                            child: OutlinedButton.icon(
                              onPressed: _savingReceiptMessages ||
                                      _importingReceiptMessages ||
                                      _exportingReceiptMessages ||
                                      _printingReceiptMessages
                                  ? null
                                  : _exportReceiptMessages,
                              style: OutlinedButton.styleFrom(
                                foregroundColor: Colors.blue,
                                side: BorderSide(
                                  color: Colors.blue.withValues(alpha: 0.5),
                                ),
                                padding:
                                    const EdgeInsets.symmetric(vertical: 12),
                                shape: RoundedRectangleBorder(
                                  borderRadius: BorderRadius.circular(8),
                                ),
                              ),
                              icon: _exportingReceiptMessages
                                  ? const SizedBox(
                                      width: 16,
                                      height: 16,
                                      child: CircularProgressIndicator(
                                        strokeWidth: 2,
                                        color: Colors.blue,
                                      ),
                                    )
                                  : const Icon(Icons.download_outlined,
                                      size: 18),
                              label: const Text('Export JSON'),
                            ),
                          ),
                        ],
                      ),
                      const SizedBox(height: 14),
                      SizedBox(
                        width: double.infinity,
                        child: ElevatedButton.icon(
                          onPressed: _savingReceiptMessages ||
                                  _importingReceiptMessages ||
                                  _exportingReceiptMessages ||
                                  _printingReceiptMessages
                              ? null
                              : _saveReceiptMessages,
                          style: ElevatedButton.styleFrom(
                            backgroundColor: Colors.blue,
                            foregroundColor: Colors.white,
                            elevation: 0,
                            padding: const EdgeInsets.symmetric(vertical: 12),
                            shape: RoundedRectangleBorder(
                              borderRadius: BorderRadius.circular(8),
                            ),
                          ),
                          icon: _savingReceiptMessages
                              ? const SizedBox(
                                  width: 16,
                                  height: 16,
                                  child: CircularProgressIndicator(
                                    strokeWidth: 2,
                                    color: Colors.white,
                                  ),
                                )
                              : const Icon(Icons.save_outlined, size: 18),
                          label: Text(
                            _savingReceiptMessages
                                ? 'Saving...'
                                : 'Save Messages',
                            style: const TextStyle(
                              fontSize: 13,
                              fontWeight: FontWeight.w600,
                            ),
                          ),
                        ),
                      ),
                      const SizedBox(height: 8),
                      SizedBox(
                        width: double.infinity,
                        child: OutlinedButton.icon(
                          onPressed: _savingReceiptMessages ||
                                  _importingReceiptMessages ||
                                  _exportingReceiptMessages ||
                                  _printingReceiptMessages
                              ? null
                              : _testPrintReceiptMessages,
                          style: OutlinedButton.styleFrom(
                            foregroundColor: Colors.blue,
                            side: BorderSide(
                              color: Colors.blue.withValues(alpha: 0.5),
                            ),
                            padding: const EdgeInsets.symmetric(vertical: 12),
                            shape: RoundedRectangleBorder(
                              borderRadius: BorderRadius.circular(8),
                            ),
                          ),
                          icon: _printingReceiptMessages
                              ? const SizedBox(
                                  width: 16,
                                  height: 16,
                                  child: CircularProgressIndicator(
                                    strokeWidth: 2,
                                    color: Colors.blue,
                                  ),
                                )
                              : const Icon(Icons.print_outlined, size: 18),
                          label: Text(
                            _printingReceiptMessages
                                ? 'Printing...'
                                : 'Test Print',
                          ),
                        ),
                      ),
                    ],
                  ),
                ),

                const SizedBox(height: 20),

                // ── Database Logs ──────────────────────────
                Row(
                  children: [
                    const _SectionLabel(label: 'Database Logs'),
                    const Spacer(),
                    if (_logs.isNotEmpty)
                      Text(
                        '${_logs.length} entries',
                        style: const TextStyle(
                          fontSize: 11,
                          color: Colors.black45,
                        ),
                      ),
                  ],
                ),
                const SizedBox(height: 8),
                _logs.isEmpty
                    ? Container(
                        padding: const EdgeInsets.all(20),
                        decoration: BoxDecoration(
                          color: Colors.white,
                          borderRadius: BorderRadius.circular(12),
                          border:
                              Border.all(color: Colors.black.withOpacity(0.08)),
                        ),
                        child: const Center(
                          child: Text(
                            'No logs yet',
                            style:
                                TextStyle(fontSize: 13, color: Colors.black45),
                          ),
                        ),
                      )
                    : Container(
                        height: 320,
                        decoration: BoxDecoration(
                          color: Colors.white,
                          borderRadius: BorderRadius.circular(12),
                          border:
                              Border.all(color: Colors.black.withOpacity(0.08)),
                        ),
                        child: ClipRRect(
                          borderRadius: BorderRadius.circular(12),
                          child: ListView.separated(
                            padding: EdgeInsets.zero,
                            itemCount: _logs.length,
                            separatorBuilder: (_, __) => const Divider(
                                height: 1, thickness: 0.5, indent: 14),
                            itemBuilder: (context, index) {
                              final log = _logs[index];
                              final isUpload = log.type == 'upload';
                              final isWireless = log.method == 'wireless';

                              return Padding(
                                padding: const EdgeInsets.symmetric(
                                    horizontal: 14, vertical: 10),
                                child: Row(
                                  children: [
                                    Container(
                                      width: 36,
                                      height: 36,
                                      decoration: BoxDecoration(
                                        color: isUpload
                                            ? Colors.green.withOpacity(0.1)
                                            : Colors.blue.withOpacity(0.1),
                                        borderRadius: BorderRadius.circular(8),
                                      ),
                                      child: Icon(
                                        isUpload
                                            ? Icons.upload_file_outlined
                                            : Icons.download_outlined,
                                        size: 18,
                                        color: isUpload
                                            ? Colors.green.shade700
                                            : Colors.blue.shade700,
                                      ),
                                    ),
                                    const SizedBox(width: 12),
                                    Expanded(
                                      child: Column(
                                        crossAxisAlignment:
                                            CrossAxisAlignment.start,
                                        children: [
                                          Row(
                                            children: [
                                              Text(
                                                isUpload
                                                    ? 'Upload'
                                                    : 'Download',
                                                style: TextStyle(
                                                  fontSize: 13,
                                                  fontWeight: FontWeight.w600,
                                                  color: isUpload
                                                      ? Colors.green.shade700
                                                      : Colors.blue.shade700,
                                                ),
                                              ),
                                              const SizedBox(width: 8),
                                              Container(
                                                padding:
                                                    const EdgeInsets.symmetric(
                                                        horizontal: 6,
                                                        vertical: 2),
                                                decoration: BoxDecoration(
                                                  color: isWireless
                                                      ? Colors.orange
                                                          .withOpacity(0.1)
                                                      : Colors.grey
                                                          .withOpacity(0.1),
                                                  borderRadius:
                                                      BorderRadius.circular(4),
                                                ),
                                                child: Row(
                                                  mainAxisSize:
                                                      MainAxisSize.min,
                                                  children: [
                                                    Icon(
                                                      isWireless
                                                          ? Icons.wifi
                                                          : Icons.usb_outlined,
                                                      size: 10,
                                                      color: isWireless
                                                          ? Colors
                                                              .orange.shade700
                                                          : Colors.black54,
                                                    ),
                                                    const SizedBox(width: 3),
                                                    Text(
                                                      isWireless
                                                          ? 'Wireless'
                                                          : 'Manual',
                                                      style: TextStyle(
                                                        fontSize: 10,
                                                        fontWeight:
                                                            FontWeight.w500,
                                                        color: isWireless
                                                            ? Colors
                                                                .orange.shade700
                                                            : Colors.black54,
                                                      ),
                                                    ),
                                                  ],
                                                ),
                                              ),
                                            ],
                                          ),
                                          const SizedBox(height: 4),
                                          Text(
                                            _formatDateTime(log.datetime),
                                            style: const TextStyle(
                                              fontSize: 11,
                                              color: Colors.black45,
                                            ),
                                          ),
                                        ],
                                      ),
                                    ),
                                  ],
                                ),
                              );
                            },
                          ),
                        ),
                      ),
                const SizedBox(height: 20),
              ],
            ),
    );
  }
}

class _SectionLabel extends StatelessWidget {
  final String label;
  const _SectionLabel({required this.label});

  @override
  Widget build(BuildContext context) {
    return Text(
      label.toUpperCase(),
      style: const TextStyle(
        fontSize: 11,
        fontWeight: FontWeight.w600,
        color: Colors.black54,
        letterSpacing: 0.8,
      ),
    );
  }
}
