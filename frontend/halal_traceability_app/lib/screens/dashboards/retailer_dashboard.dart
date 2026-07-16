import 'dart:convert';
import 'dart:io';
import 'package:flutter/material.dart';
import 'package:http/http.dart' as http;
import 'package:mobile_scanner/mobile_scanner.dart';
import 'package:image_picker/image_picker.dart';
import 'package:open_file/open_file.dart';
import 'package:path_provider/path_provider.dart';

import '../../config.dart';
import '../../services/auth_session_service.dart';
import '../../services/profile_image_service.dart';
import '../../services/qr_payload_service.dart';
import '../../services/role_assistant_context_builder.dart';
import '../../services/role_assistant_session_controller.dart';
import '../../widgets/role_assistant_page.dart';
import 'widgets/dashboard_widgets.dart';

/// Retailer workspace for incoming shipments, scanning, and inventory control.
class RetailerDashboard extends StatefulWidget {
  const RetailerDashboard({super.key});

  @override
  State<RetailerDashboard> createState() => _RetailerDashboardState();
}

class _RetailerDashboardState extends State<RetailerDashboard> {
  int _selectedIndex =
      0; // 0: Incoming, 1: Scanner, 2: My Inventory, 3: Reports

  // --- GLOBAL DATA ---
  Map<String, dynamic> _userData = {
    "name": "Loading...",
    "email": "...",
    "phone": "...",
    "profile_image": null,
    "retailer_profile": {
      "store_name": "...",
      "business_reg_no": "...",
      "outlet_address": "..."
    }
  };

  // --- STATE DATA ---
  List<dynamic> _incomingShipments = [];
  List<dynamic> _myInventory = [];
  bool _isLoading = true;
  String? _incomingError;
  String? _inventoryError;
  DateTime? _incomingUpdatedAt;
  DateTime? _inventoryUpdatedAt;
  bool _isSubmitting = false;
  bool _isDownloadingPdf = false;
  int _profileImageVersion = DateTime.now().millisecondsSinceEpoch;

  // --- Quality Check ---
  String? _scannedBatchId;
  final TextEditingController _arrivalTemperatureController =
      TextEditingController();
  final TextEditingController _rejectionReasonController =
      TextEditingController();
  String? _arrivalTemperatureError;
  String? _rejectionReasonError;
  String? _qualityChecksError;
  final Map<String, bool> _qualityChecks = {
    "packaging_intact": false,
    "temperature_check": false,
    "halal_cert_present": false,
    "quantity_match": false,
    "expiry_valid": false,
  };

  @override
  void initState() {
    super.initState();
    _fetchProfile();
    _fetchIncomingShipments();
    _fetchMyInventory();
  }

  // --- ALL API CALLS (UNCHANGED) ---

  Future<String?> _getToken() async {
    return AuthSessionService.getToken();
  }

  String _apiErrorMessage(http.Response response, String fallback) {
    try {
      final payload = jsonDecode(response.body);
      if (payload is Map &&
          payload['message']?.toString().trim().isNotEmpty == true) {
        return payload['message'].toString();
      }
    } catch (_) {}
    return fallback;
  }

  Future<void> _fetchProfile() async {
    try {
      final token = await _getToken();
      final response = await http.get(
        Uri.parse('$baseUrl/user'),
        headers: {
          'Authorization': 'Bearer $token',
          'Accept': 'application/json'
        },
      );
      if (response.statusCode == 200) {
        final data = jsonDecode(response.body);
        final nextUserData = (data['user'] as Map).cast<String, dynamic>();
        if (nextUserData['retailer_profile'] == null) {
          nextUserData['retailer_profile'] = {};
        }
        final nextVersion = DateTime.now().millisecondsSinceEpoch;
        await ProfileImageService.evict(
          previousPath: _userData['profile_image'],
          nextPath: nextUserData['profile_image'],
          currentVersion: _profileImageVersion,
          nextVersion: nextVersion,
        );
        setState(() {
          _profileImageVersion = nextVersion;
          _userData = nextUserData;
        });
      }
    } catch (e) {
      debugPrint("Profile Error: $e");
    }
  }

  Future<void> _fetchIncomingShipments() async {
    setState(() {
      _isLoading = true;
      _incomingError = null;
    });
    try {
      final token = await _getToken();
      final response = await http.get(
        Uri.parse('$baseUrl/retailer/incoming'),
        headers: {
          'Authorization': 'Bearer $token',
          'Accept': 'application/json'
        },
      );

      if (response.statusCode == 200) {
        if (!mounted) return;
        setState(() {
          _incomingShipments = jsonDecode(response.body)['data'] ?? [];
          _isLoading = false;
          _incomingUpdatedAt = DateTime.now();
        });
      } else {
        if (!mounted) return;
        setState(() {
          _isLoading = false;
          _incomingError =
              'Unable to load incoming shipments. Please try again.';
        });
      }
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _isLoading = false;
        _incomingError = 'Connection error while loading incoming shipments.';
      });
    }
  }

  Future<void> _fetchMyInventory() async {
    setState(() => _inventoryError = null);
    try {
      final token = await _getToken();
      final response = await http.get(
        Uri.parse('$baseUrl/retailer/inventory'),
        headers: {
          'Authorization': 'Bearer $token',
          'Accept': 'application/json'
        },
      );
      if (response.statusCode == 200) {
        if (!mounted) return;
        setState(() {
          _myInventory = jsonDecode(response.body)['data'] ?? [];
          _inventoryUpdatedAt = DateTime.now();
        });
      } else if (mounted) {
        setState(() {
          _inventoryError =
              'Unable to load retailer inventory. Please try again.';
        });
      }
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _inventoryError = 'Connection error while loading retailer inventory.';
      });
    }
  }

  Future<void> _scanQR() async {
    final result = await Navigator.push(
      context,
      MaterialPageRoute(builder: (context) => const RetailerScannerPage()),
    );

    final batchId = QrPayloadService.extractBatchId(result?.toString());
    if (batchId == null) {
      if (!mounted || result == null) return;
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Invalid batch QR code format.')),
      );
      return;
    }

    if (!mounted) return;
    setState(() {
      _scannedBatchId = batchId;
      _selectedIndex = 1;
    });
  }

  Future<void> _acceptShipment() async {
    if (_scannedBatchId == null) return;
    if (!_qualityChecks.values.every((v) => v)) {
      setState(() {
        _qualityChecksError =
            'Complete every mandatory quality check before acceptance.';
      });
      return;
    }
    if (double.tryParse(_arrivalTemperatureController.text.trim()) == null) {
      setState(() {
        _arrivalTemperatureError = 'Enter a valid arrival temperature.';
      });
      return;
    }
    setState(() {
      _qualityChecksError = null;
      _arrivalTemperatureError = null;
    });

    setState(() => _isSubmitting = true);
    final confirmed = await showOperationalConfirmation(
      context,
      title: 'Accept this shipment?',
      message:
          'Acceptance marks the batch as delivered and adds it to retailer inventory.',
      confirmLabel: 'Accept shipment',
      details: {
        'Batch': _scannedBatchId!,
        'Temperature': '${_arrivalTemperatureController.text.trim()}°C',
        'Quality checks':
            '${_qualityChecks.values.where((value) => value).length}/${_qualityChecks.length} complete',
        'Result': 'Delivered to retailer inventory',
      },
    );
    if (!mounted) return;
    if (!confirmed) {
      setState(() => _isSubmitting = false);
      return;
    }
    try {
      final token = await _getToken();
      final response = await http.post(
        Uri.parse('$baseUrl/retailer/accept'),
        headers: {
          'Authorization': 'Bearer $token',
          'Content-Type': 'application/json',
          'Accept': 'application/json',
        },
        body: jsonEncode({
          "batch_id": _scannedBatchId,
          "quality_checks": _qualityChecks,
          "arrival_temperature": _arrivalTemperatureController.text.trim(),
        }),
      );
      if (!mounted) return;
      if (response.statusCode == 200) {
        ScaffoldMessenger.of(context).showSnackBar(
            const SnackBar(content: Text("Shipment Accepted Successfully!")));
        _resetScanData();
        _fetchIncomingShipments();
        _fetchMyInventory();
      } else {
        ScaffoldMessenger.of(context).showSnackBar(SnackBar(
          content: Text(_apiErrorMessage(
            response,
            'Unable to accept this shipment. Review the inspection and try again.',
          )),
        ));
      }
    } catch (e) {
      ScaffoldMessenger.of(context).showSnackBar(const SnackBar(
        content: Text(
            'Connection error while accepting the shipment. Your inspection was not submitted.'),
      ));
    } finally {
      if (mounted) setState(() => _isSubmitting = false);
    }
  }

  Future<void> _rejectShipment() async {
    if (_scannedBatchId == null) return;
    if (double.tryParse(_arrivalTemperatureController.text.trim()) == null) {
      setState(() {
        _arrivalTemperatureError = 'Enter a valid arrival temperature.';
      });
      return;
    }
    if (_rejectionReasonController.text.trim().length < 5) {
      setState(() {
        _rejectionReasonError =
            'Add at least five characters explaining the rejection.';
      });
      return;
    }
    setState(() {
      _arrivalTemperatureError = null;
      _rejectionReasonError = null;
    });

    setState(() => _isSubmitting = true);
    final confirmed = await showOperationalConfirmation(
      context,
      title: 'Reject this shipment?',
      message:
          'Rejection flags the batch for investigation and creates an incident record.',
      confirmLabel: 'Reject shipment',
      destructive: true,
      details: {
        'Batch': _scannedBatchId!,
        'Temperature': '${_arrivalTemperatureController.text.trim()}°C',
        'Reason': _rejectionReasonController.text.trim(),
        'Result': 'Rejected and under investigation',
      },
    );
    if (!mounted) return;
    if (!confirmed) {
      setState(() => _isSubmitting = false);
      return;
    }
    try {
      final token = await _getToken();
      final response = await http.post(
        Uri.parse('$baseUrl/retailer/reject'),
        headers: {
          'Authorization': 'Bearer $token',
          'Content-Type': 'application/json',
          'Accept': 'application/json',
        },
        body: jsonEncode({
          "batch_id": _scannedBatchId,
          "arrival_temperature": _arrivalTemperatureController.text.trim(),
          "reason": _rejectionReasonController.text.trim(),
          "severity": "moderate",
        }),
      );
      if (!mounted) return;
      if (response.statusCode == 200) {
        ScaffoldMessenger.of(context)
            .showSnackBar(const SnackBar(content: Text("Shipment Rejected!")));
        _resetScanData();
        _fetchIncomingShipments();
      } else {
        ScaffoldMessenger.of(context).showSnackBar(SnackBar(
          content: Text(_apiErrorMessage(
            response,
            'Unable to reject this shipment. Review the reason and try again.',
          )),
        ));
      }
    } catch (e) {
      ScaffoldMessenger.of(context).showSnackBar(const SnackBar(
        content: Text(
            'Connection error while rejecting the shipment. No rejection was submitted.'),
      ));
    } finally {
      if (mounted) setState(() => _isSubmitting = false);
    }
  }

  Future<void> _downloadManifest() async {
    setState(() => _isDownloadingPdf = true);

    try {
      final token = await _getToken();
      final response = await http.get(
        Uri.parse('$baseUrl/reports/manifest'),
        headers: {
          'Authorization': 'Bearer $token',
          'Accept': 'application/pdf',
        },
      );

      if (response.statusCode == 200) {
        final dir = await getTemporaryDirectory();
        final file = File('${dir.path}/retailer_manifest_report.pdf');
        await file.writeAsBytes(response.bodyBytes);
        await OpenFile.open(file.path);

        if (mounted) {
          ScaffoldMessenger.of(context).showSnackBar(
            const SnackBar(content: Text("PDF Downloaded & Opened!")),
          );
        }
      } else if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text("Server Error: ${response.statusCode}")),
        );
      }
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text("Download Failed: $e")),
        );
      }
    } finally {
      if (mounted) {
        setState(() => _isDownloadingPdf = false);
      }
    }
  }

  String _assistantScreen() {
    switch (_selectedIndex) {
      case 1:
        return 'retailer.receive_inspect';
      case 2:
        return 'retailer.inventory';
      case 3:
        return 'retailer.reports';
      default:
        return 'retailer.incoming';
    }
  }

  Map<String, dynamic> _assistantContext() {
    return RoleAssistantContextBuilder.retailerDashboard(
      selectedIndex: _selectedIndex,
      userData: _userData,
      incomingShipments: _incomingShipments,
      inventory: _myInventory,
      scannedBatchId: _scannedBatchId,
      arrivalTemperature: _arrivalTemperatureController.text.trim(),
      rejectionReason: _rejectionReasonController.text.trim(),
      qualityChecks: Map<String, bool>.from(_qualityChecks),
    );
  }

  void _openAssistantPage() {
    Navigator.push(
      context,
      MaterialPageRoute(
        builder: (context) => RoleAssistantPage(
          role: 'retailer',
          screen: _assistantScreen(),
          title: 'Retailer Assistant',
          accentColor: const Color(0xFFE65100),
          contextBuilder: _assistantContext,
          activeEntityBuilder: () => _scannedBatchId == null
              ? null
              : {'type': 'batch', 'batch_id': _scannedBatchId},
        ),
      ),
    );
  }

  Future<void> _openProfile() async {
    await Navigator.push(
      context,
      MaterialPageRoute(
        builder: (context) => ProfileScreen(
          userData: _userData,
          onProfileUpdate: _fetchProfile,
        ),
      ),
    );
  }

  void _handleAccountAction(DashboardAccountAction action) {
    switch (action) {
      case DashboardAccountAction.profile:
        _openProfile();
        return;
      case DashboardAccountAction.assistant:
        _openAssistantPage();
        return;
      case DashboardAccountAction.logout:
        _logout();
        return;
    }
  }

  void _resetScanData() {
    setState(() {
      _scannedBatchId = null;
      _qualityChecks.updateAll((key, value) => false);
      _arrivalTemperatureController.clear();
      _rejectionReasonController.clear();
      _arrivalTemperatureError = null;
      _rejectionReasonError = null;
      _qualityChecksError = null;
    });
  }

  @override
  void dispose() {
    _arrivalTemperatureController.dispose();
    _rejectionReasonController.dispose();
    super.dispose();
  }

  Future<void> _logout() async {
    RoleAssistantSessionController.clearAll();
    await AuthSessionService.clearAuthSession();
    if (mounted) {
      Navigator.pushNamedAndRemoveUntil(context, '/login', (route) => false);
    }
  }

  Widget _buildIncomingView() {
    if (_isLoading) return const ShimmerLoader(itemCount: 4);

    if (_incomingError != null && _incomingShipments.isEmpty) {
      return OperationalStateCard(
        icon: Icons.cloud_off_rounded,
        title: 'Incoming shipments unavailable',
        message: _incomingError!,
        onRetry: _fetchIncomingShipments,
      );
    }

    return RefreshIndicator(
      onRefresh: () async {
        await Future.wait([_fetchIncomingShipments(), _fetchMyInventory()]);
      },
      child: SingleChildScrollView(
        padding: const EdgeInsets.all(20),
        physics: const AlwaysScrollableScrollPhysics(),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            StaggeredListItem(
              index: 0,
              child: WorkspaceHero(
                eyebrow: "Retail receiving",
                title: "Receiving command",
                subtitle:
                    "${_incomingShipments.length} shipments await inspection. Verify condition before accepting inventory.",
                statusLabel: "Dock ready",
                actionLabel: "Receive & inspect",
                icon: Icons.storefront_rounded,
                actionIcon: Icons.qr_code_scanner_rounded,
                colors: const [
                  Color(0xFF8D2D08),
                  Color(0xFFE65100),
                  Color(0xFFFF7A18),
                ],
                onAction: () => setState(() => _selectedIndex = 1),
              ),
            ),
            const SizedBox(height: 20),
            Align(
              alignment: Alignment.centerRight,
              child: DataFreshnessLabel(updatedAt: _incomingUpdatedAt),
            ),
            const SizedBox(height: 12),

            // Stat cards
            StaggeredListItem(
              index: 1,
              child: Row(
                children: [
                  AnimatedStatCard(
                      title: "Pending Receipt",
                      value: "${_incomingShipments.length}",
                      color: const Color(0xFFE65100),
                      icon: Icons.hourglass_top_rounded),
                  const SizedBox(width: 12),
                  AnimatedStatCard(
                      title: "Inventory",
                      value: "${_myInventory.length}",
                      color: const Color(0xFF4CAF50),
                      icon: Icons.check_circle_rounded),
                ],
              ),
            ),
            const SizedBox(height: 28),

            const SectionTitle(
                title: "Incoming Shipments", accentColor: Color(0xFFE65100)),
            const SizedBox(height: 12),

            if (_incomingShipments.isEmpty)
              Center(
                child: Padding(
                  padding: const EdgeInsets.all(40),
                  child: Column(
                    children: [
                      Icon(Icons.inbox_rounded,
                          size: 80, color: Colors.grey[300]),
                      const SizedBox(height: 16),
                      Text("No incoming shipments",
                          style: TextStyle(
                              color: Colors.grey[400],
                              fontWeight: FontWeight.w600)),
                    ],
                  ),
                ),
              )
            else
              ListView.builder(
                shrinkWrap: true,
                physics: const NeverScrollableScrollPhysics(),
                itemCount: _incomingShipments.length,
                itemBuilder: (context, index) {
                  final shipment = _incomingShipments[index];
                  return StaggeredListItem(
                    index: 2 + index,
                    child: GlassCard(
                      padding: const EdgeInsets.all(18),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Row(
                            mainAxisAlignment: MainAxisAlignment.spaceBetween,
                            children: [
                              Expanded(
                                child: Row(children: [
                                  Container(
                                    padding: const EdgeInsets.all(10),
                                    decoration: BoxDecoration(
                                      color: const Color(0xFFE65100)
                                          .withValues(alpha: 0.1),
                                      borderRadius: BorderRadius.circular(12),
                                    ),
                                    child: const Icon(Icons.inventory_2_rounded,
                                        color: Color(0xFFE65100), size: 22),
                                  ),
                                  const SizedBox(width: 12),
                                  Expanded(
                                    child: Column(
                                      crossAxisAlignment:
                                          CrossAxisAlignment.start,
                                      children: [
                                        Text(
                                          shipment['batch_id'],
                                          maxLines: 1,
                                          overflow: TextOverflow.ellipsis,
                                          style: const TextStyle(
                                              fontWeight: FontWeight.w700,
                                              fontSize: 16),
                                        ),
                                        Text(
                                          "${shipment['product_type']} • ${shipment['weight']}",
                                          maxLines: 1,
                                          overflow: TextOverflow.ellipsis,
                                          style: TextStyle(
                                              color: Colors.grey[500],
                                              fontSize: 12),
                                        ),
                                      ],
                                    ),
                                  ),
                                ]),
                              ),
                              const SizedBox(width: 12),
                              Container(
                                padding: const EdgeInsets.symmetric(
                                    horizontal: 10, vertical: 5),
                                decoration: BoxDecoration(
                                  gradient: LinearGradient(
                                    colors: shipment['status'] == "In Transit"
                                        ? [
                                            const Color(0xFF1565C0),
                                            const Color(0xFF42A5F5)
                                          ]
                                        : [
                                            const Color(0xFF4CAF50),
                                            const Color(0xFF66BB6A)
                                          ],
                                  ),
                                  borderRadius: BorderRadius.circular(20),
                                ),
                                child: Text(shipment['status'],
                                    style: const TextStyle(
                                        color: Colors.white,
                                        fontSize: 10,
                                        fontWeight: FontWeight.w700)),
                              ),
                            ],
                          ),
                          const SizedBox(height: 12),
                          Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Row(
                                children: [
                                  Icon(Icons.agriculture_rounded,
                                      size: 14, color: Colors.grey[400]),
                                  const SizedBox(width: 4),
                                  Expanded(
                                    child: Text(
                                      "From: ${shipment['origin']}",
                                      maxLines: 1,
                                      overflow: TextOverflow.ellipsis,
                                      style: TextStyle(
                                          color: Colors.grey[500],
                                          fontSize: 12),
                                    ),
                                  ),
                                ],
                              ),
                              const SizedBox(height: 6),
                              Row(
                                children: [
                                  Icon(Icons.person_rounded,
                                      size: 14, color: Colors.grey[400]),
                                  const SizedBox(width: 4),
                                  Expanded(
                                    child: Text(
                                      "Driver: ${shipment['driver']}",
                                      maxLines: 1,
                                      overflow: TextOverflow.ellipsis,
                                      style: TextStyle(
                                          color: Colors.grey[500],
                                          fontSize: 12),
                                    ),
                                  ),
                                ],
                              ),
                            ],
                          ),
                        ],
                      ),
                    ),
                  );
                },
              ),
          ],
        ),
      ),
    );
  }

  Widget _buildScannerView() {
    return SingleChildScrollView(
      padding: const EdgeInsets.all(20),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (_scannedBatchId == null)
            PulseWidget(
              child: InkWell(
                onTap: _scanQR,
                borderRadius: BorderRadius.circular(24),
                child: Container(
                  height: 160,
                  decoration: BoxDecoration(
                    gradient: const LinearGradient(
                      colors: [
                        Color(0xFFBF360C),
                        Color(0xFFE65100),
                        Color(0xFFFF6D00)
                      ],
                      begin: Alignment.topLeft,
                      end: Alignment.bottomRight,
                    ),
                    borderRadius: BorderRadius.circular(24),
                    boxShadow: [
                      BoxShadow(
                          color: const Color(0xFFE65100).withValues(alpha: 0.3),
                          blurRadius: 20,
                          offset: const Offset(0, 8)),
                    ],
                  ),
                  child: Column(
                    mainAxisAlignment: MainAxisAlignment.center,
                    children: [
                      Container(
                        padding: const EdgeInsets.all(16),
                        decoration: BoxDecoration(
                          color: Colors.white.withValues(alpha: 0.15),
                          borderRadius: BorderRadius.circular(20),
                        ),
                        child: const Icon(Icons.qr_code_scanner_rounded,
                            size: 44, color: Colors.white),
                      ),
                      const SizedBox(height: 14),
                      const Text("TAP TO SCAN & INSPECT",
                          style: TextStyle(
                              color: Colors.white,
                              fontWeight: FontWeight.w700,
                              fontSize: 16,
                              letterSpacing: 1)),
                    ],
                  ),
                ),
              ),
            )
          else
            GlassCard(
              borderColor: Colors.green.withValues(alpha: 0.3),
              padding: const EdgeInsets.all(18),
              child: Row(
                children: [
                  Container(
                    padding: const EdgeInsets.all(10),
                    decoration: BoxDecoration(
                      color: Colors.green.withValues(alpha: 0.1),
                      borderRadius: BorderRadius.circular(12),
                    ),
                    child: const Icon(Icons.check_circle_rounded,
                        color: Colors.green, size: 28),
                  ),
                  const SizedBox(width: 14),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        const Text("Batch Scanned",
                            style: TextStyle(
                                color: Colors.green,
                                fontWeight: FontWeight.w700,
                                fontSize: 12)),
                        Text(_scannedBatchId!,
                            style: const TextStyle(
                                fontWeight: FontWeight.w700, fontSize: 16)),
                      ],
                    ),
                  ),
                  IconButton(
                      icon: Icon(Icons.close_rounded, color: Colors.grey[400]),
                      onPressed: _resetScanData),
                ],
              ),
            ),
          const SizedBox(height: 18),
          const OperationalChecklistCard(
            title: "Receiving verification",
            subtitle: "Inspect the shipment before making the final decision.",
            accentColor: Color(0xFFE65100),
            items: [
              (
                icon: Icons.qr_code_scanner_rounded,
                label: "Verify signed batch",
                detail: "Scan the secure QR to load the assigned shipment."
              ),
              (
                icon: Icons.fact_check_rounded,
                label: "Complete quality checks",
                detail: "Confirm packaging, certificate, quantity and expiry."
              ),
              (
                icon: Icons.rule_rounded,
                label: "Accept or reject",
                detail: "The decision updates inventory and the audit trail."
              ),
            ],
          ),
          const SizedBox(height: 24),
          if (_scannedBatchId != null) ...[
            const SectionTitle(
                title: "Quality Inspection", accentColor: Color(0xFFE65100)),
            const SizedBox(height: 16),
            GlassCard(
              padding: const EdgeInsets.all(8),
              child: Column(
                children: _qualityChecks.entries.map((entry) {
                  String label = entry.key
                      .replaceAll('_', ' ')
                      .split(' ')
                      .map((w) => "${w[0].toUpperCase()}${w.substring(1)}")
                      .join(' ');
                  return CheckboxListTile(
                    value: entry.value,
                    onChanged: (val) {
                      setState(() {
                        _qualityChecks[entry.key] = val!;
                        _qualityChecksError = null;
                      });
                    },
                    title: Text(label,
                        style: const TextStyle(
                            fontSize: 14, fontWeight: FontWeight.w500)),
                    controlAffinity: ListTileControlAffinity.leading,
                    activeColor: const Color(0xFF4CAF50),
                    contentPadding: const EdgeInsets.symmetric(horizontal: 8),
                    shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(12)),
                  );
                }).toList(),
              ),
            ),
            if (_qualityChecksError != null)
              Padding(
                padding: const EdgeInsets.only(top: 8),
                child: Text(
                  _qualityChecksError!,
                  style: TextStyle(
                    color: Theme.of(context).colorScheme.error,
                    fontSize: 12,
                  ),
                ),
              ),
            const SizedBox(height: 24),
            TextField(
              controller: _arrivalTemperatureController,
              onChanged: (_) => setState(() => _arrivalTemperatureError = null),
              keyboardType:
                  const TextInputType.numberWithOptions(decimal: true),
              decoration: InputDecoration(
                labelText: "Arrival Temperature (°C)",
                prefixIcon: const Icon(Icons.thermostat_rounded),
                errorText: _arrivalTemperatureError,
              ),
            ),
            const SizedBox(height: 16),
            TextField(
              controller: _rejectionReasonController,
              onChanged: (_) => setState(() => _rejectionReasonError = null),
              maxLines: 3,
              decoration: InputDecoration(
                labelText: "Rejection Reason",
                prefixIcon: const Icon(Icons.report_problem_rounded),
                alignLabelWithHint: true,
                errorText: _rejectionReasonError,
              ),
            ),
            const SizedBox(height: 24),

            // Accept button
            SizedBox(
              height: 54,
              child: ElevatedButton.icon(
                onPressed: _isSubmitting ? null : _acceptShipment,
                icon: const Icon(Icons.check_circle_rounded),
                label: _isSubmitting
                    ? const CircularProgressIndicator(color: Colors.white)
                    : const Text("ACCEPT SHIPMENT"),
                style: ElevatedButton.styleFrom(
                    backgroundColor: const Color(0xFF4CAF50),
                    foregroundColor: Colors.white),
              ),
            ),
            const SizedBox(height: 12),

            // Reject button
            SizedBox(
              height: 54,
              child: OutlinedButton.icon(
                onPressed: _isSubmitting ? null : _rejectShipment,
                icon: const Icon(Icons.cancel_rounded),
                label: const Text("REJECT SHIPMENT"),
                style: OutlinedButton.styleFrom(
                    foregroundColor: const Color(0xFFEF5350),
                    side: const BorderSide(color: Color(0xFFEF5350))),
              ),
            ),
          ],
        ],
      ),
    );
  }

  Widget _buildInventoryView() {
    if (_inventoryError != null && _myInventory.isEmpty) {
      return OperationalStateCard(
        icon: Icons.cloud_off_rounded,
        title: 'Inventory unavailable',
        message: _inventoryError!,
        onRetry: _fetchMyInventory,
      );
    }

    if (_myInventory.isEmpty) {
      return OperationalStateCard(
        icon: Icons.inventory_2_outlined,
        title: 'No items in inventory',
        message:
            'Accepted shipments will appear here after receiving verification is complete.',
        onRetry: _fetchMyInventory,
        retryLabel: 'Refresh inventory',
      );
    }

    return RefreshIndicator(
      onRefresh: _fetchMyInventory,
      child: ListView.builder(
        physics: const AlwaysScrollableScrollPhysics(),
        padding: const EdgeInsets.all(20),
        itemCount: _myInventory.length + 1,
        itemBuilder: (context, index) {
          if (index == 0) {
            return Padding(
              padding: const EdgeInsets.only(bottom: 12),
              child: Align(
                alignment: Alignment.centerRight,
                child: DataFreshnessLabel(updatedAt: _inventoryUpdatedAt),
              ),
            );
          }
          final item = _myInventory[index - 1];
          return StaggeredListItem(
            index: index - 1,
            child: GlassCard(
              padding: const EdgeInsets.all(18),
              child: Row(
                children: [
                  Container(
                    padding: const EdgeInsets.all(12),
                    decoration: BoxDecoration(
                      color: const Color(0xFF4CAF50).withValues(alpha: 0.1),
                      borderRadius: BorderRadius.circular(14),
                    ),
                    child: const Icon(Icons.check_circle_rounded,
                        color: Color(0xFF4CAF50)),
                  ),
                  const SizedBox(width: 14),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(item['batch_id'] ?? 'N/A',
                            style: const TextStyle(
                                fontWeight: FontWeight.w700, fontSize: 15)),
                        const SizedBox(height: 2),
                        Text("${item['product_type']} • ${item['weight']}",
                            style: TextStyle(
                                color: Colors.grey[500], fontSize: 12)),
                      ],
                    ),
                  ),
                  Container(
                    padding:
                        const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
                    decoration: BoxDecoration(
                      gradient: const LinearGradient(
                          colors: [Color(0xFF4CAF50), Color(0xFF66BB6A)]),
                      borderRadius: BorderRadius.circular(20),
                    ),
                    child: const Text("Received",
                        style: TextStyle(
                            color: Colors.white,
                            fontSize: 10,
                            fontWeight: FontWeight.w700)),
                  ),
                ],
              ),
            ),
          );
        },
      ),
    );
  }

  Widget _buildReportsView() {
    return SingleChildScrollView(
      padding: const EdgeInsets.all(20),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          const ReportWorkspaceCard(
            title: "Retail receiving report",
            subtitle:
                "Present incoming shipment decisions and received inventory in one portable PDF.",
            accentColor: Color(0xFFE65100),
            icon: Icons.analytics_rounded,
            includes: [
              "Receiving history",
              "Inventory status",
              "Acceptance evidence",
              "Traceability details",
            ],
          ),
          const SizedBox(height: 18),
          Row(
            children: [
              AnimatedStatCard(
                title: "Pending receipt",
                value: "${_incomingShipments.length}",
                color: const Color(0xFFE65100),
                icon: Icons.hourglass_top_rounded,
              ),
              const SizedBox(width: 12),
              AnimatedStatCard(
                title: "Received stock",
                value: "${_myInventory.length}",
                color: const Color(0xFF2E7D32),
                icon: Icons.inventory_rounded,
              ),
            ],
          ),
          const SizedBox(height: 18),
          GlassCard(
            padding: const EdgeInsets.all(18),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                const Text("Export report",
                    style:
                        TextStyle(fontSize: 16, fontWeight: FontWeight.w800)),
                const SizedBox(height: 5),
                Text(
                  "The PDF opens on this device and can be shared during the exhibition.",
                  style: TextStyle(color: Colors.grey[600], fontSize: 12),
                ),
                const SizedBox(height: 18),
                SizedBox(
                  height: 54,
                  child: ElevatedButton.icon(
                    onPressed: _isDownloadingPdf ? null : _downloadManifest,
                    icon: _isDownloadingPdf
                        ? const SizedBox(
                            width: 18,
                            height: 18,
                            child: CircularProgressIndicator(
                              strokeWidth: 2,
                              color: Colors.white,
                            ),
                          )
                        : const Icon(Icons.download_rounded),
                    label: Text(
                      _isDownloadingPdf
                          ? "Preparing PDF..."
                          : "Download Retail Report (PDF)",
                    ),
                    style: ElevatedButton.styleFrom(
                        backgroundColor: const Color(0xFFE65100),
                        foregroundColor: Colors.white),
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(height: 24),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final titles = [
      "Retailer Hub",
      "Receive & Inspect",
      "My Inventory",
      "Reports"
    ];

    return Scaffold(
      backgroundColor: Colors.transparent,
      appBar: GradientAppBar(
        title: titles[_selectedIndex],
        gradientColors: const [
          Color(0xFFBF360C),
          Color(0xFFE65100),
          Color(0xFFFF6D00),
        ],
        actions: [
          DashboardAppBarActions(
            onAssistant: _openAssistantPage,
            onSelected: _handleAccountAction,
          ),
        ],
      ),
      body: GradientBackground(
        colors: GradientBackground.retailer,
        child: AnimatedViewSwitcher(
          child: KeyedSubtree(
            key: ValueKey<int>(_selectedIndex),
            child: _selectedIndex == 0
                ? _buildIncomingView()
                : _selectedIndex == 1
                    ? _buildScannerView()
                    : _selectedIndex == 2
                        ? _buildInventoryView()
                        : _buildReportsView(),
          ),
        ),
      ),
      bottomNavigationBar: RoleBottomNavigation(
        selectedIndex: _selectedIndex,
        accentColor: const Color(0xFFE65100),
        onDestinationSelected: (index) =>
            setState(() => _selectedIndex = index),
        items: const [
          DashboardNavItem(
            icon: Icons.local_shipping_outlined,
            selectedIcon: Icons.local_shipping_rounded,
            label: 'Incoming',
          ),
          DashboardNavItem(
            icon: Icons.fact_check_outlined,
            selectedIcon: Icons.fact_check_rounded,
            label: 'Receive',
          ),
          DashboardNavItem(
            icon: Icons.inventory_2_outlined,
            selectedIcon: Icons.inventory_2_rounded,
            label: 'Inventory',
          ),
          DashboardNavItem(
            icon: Icons.analytics_outlined,
            selectedIcon: Icons.analytics_rounded,
            label: 'Reports',
          ),
        ],
      ),
    );
  }
}

// --- SCANNER PAGE (UNCHANGED) ---
/// Scanner page that returns decoded batch IDs to the retailer dashboard.
class RetailerScannerPage extends StatefulWidget {
  const RetailerScannerPage({super.key});

  @override
  State<RetailerScannerPage> createState() => _RetailerScannerPageState();
}

class _RetailerScannerPageState extends State<RetailerScannerPage> {
  final MobileScannerController controller = MobileScannerController();

  @override
  Widget build(BuildContext context) {
    final double scanArea = (MediaQuery.of(context).size.width < 400 ||
            MediaQuery.of(context).size.height < 400)
        ? 250.0
        : 300.0;

    return Scaffold(
      appBar: AppBar(
        title: const Text("Scan Delivery QR"),
        backgroundColor: Colors.black,
        foregroundColor: Colors.white,
        actions: [
          IconButton(
            icon: ValueListenableBuilder(
              valueListenable: controller,
              builder: (context, state, child) {
                return Icon(
                  state.torchState == TorchState.on
                      ? Icons.flash_on
                      : Icons.flash_off,
                  color: Colors.white,
                );
              },
            ),
            onPressed: () => controller.toggleTorch(),
          ),
        ],
      ),
      body: Stack(
        children: [
          MobileScanner(
            controller: controller,
            onDetect: (capture) {
              final List<Barcode> barcodes = capture.barcodes;
              for (final barcode in barcodes) {
                if (barcode.rawValue != null) {
                  controller.dispose();
                  Navigator.pop(context, barcode.rawValue);
                  break;
                }
              }
            },
          ),
          CustomPaint(
            painter: _ScannerOverlayPainter(Rect.fromCenter(
              center: Offset(MediaQuery.of(context).size.width / 2,
                  MediaQuery.of(context).size.height / 2),
              width: scanArea,
              height: scanArea,
            )),
            child: Container(),
          ),
          const Positioned(
            bottom: 80,
            left: 0,
            right: 0,
            child: Text(
              "Align Delivery QR within frame",
              textAlign: TextAlign.center,
              style: TextStyle(color: Colors.white, fontSize: 16),
            ),
          ),
        ],
      ),
    );
  }
}

/// Paints the scanning-frame overlay for the retailer QR camera.
class _ScannerOverlayPainter extends CustomPainter {
  final Rect scanWindow;
  final double borderRadius = 20.0;

  _ScannerOverlayPainter(this.scanWindow);

  @override
  void paint(Canvas canvas, Size size) {
    final backgroundPaint = Paint()
      ..color = const Color.fromRGBO(0, 0, 0, 0.5)
      ..style = PaintingStyle.fill;

    final backgroundPath = Path()
      ..addRect(Rect.fromLTWH(0, 0, size.width, size.height));

    final cutoutPath = Path()
      ..addRRect(
          RRect.fromRectAndRadius(scanWindow, Radius.circular(borderRadius)));

    final backgroundWithHole = Path.combine(
      PathOperation.difference,
      backgroundPath,
      cutoutPath,
    );

    canvas.drawPath(backgroundWithHole, backgroundPaint);

    final borderPaint = Paint()
      ..color = Colors.white
      ..style = PaintingStyle.stroke
      ..strokeWidth = 3.0;

    canvas.drawRRect(
        RRect.fromRectAndRadius(scanWindow, Radius.circular(borderRadius)),
        borderPaint);
  }

  @override
  bool shouldRepaint(covariant CustomPainter oldDelegate) => false;
}

// --- PROFILE SCREEN (UNCHANGED) ---
/// Profile editing screen for retailer store and contact details.
class ProfileScreen extends StatefulWidget {
  final Map<String, dynamic> userData;
  final VoidCallback onProfileUpdate;

  const ProfileScreen(
      {super.key, required this.userData, required this.onProfileUpdate});

  @override
  State<ProfileScreen> createState() => _ProfileScreenState();
}

class _ProfileScreenState extends State<ProfileScreen> {
  late Map<String, dynamic> _userData;
  File? _profileImage;
  bool _isEditing = false;
  bool _isSaving = false;
  bool _hasChanges = false;
  int _profileImageVersion = DateTime.now().millisecondsSinceEpoch;

  late TextEditingController _nameController;
  late TextEditingController _phoneController;
  late TextEditingController _storeNameController;
  late TextEditingController _regNoController;
  late TextEditingController _addressController;

  @override
  void initState() {
    super.initState();
    _userData = widget.userData;
    _nameController = TextEditingController(text: _userData['name']);
    _phoneController = TextEditingController(
        text: _userData['phone_number'] ?? _userData['phone']);
    _storeNameController = TextEditingController(
        text: _userData['retailer_profile']?['store_name'] ?? '');
    _regNoController = TextEditingController(
        text: _userData['retailer_profile']?['business_reg_no'] ?? '');
    _addressController = TextEditingController(
        text: _userData['retailer_profile']?['outlet_address'] ?? '');
    _nameController.addListener(_markDirty);
    _phoneController.addListener(_markDirty);
    _storeNameController.addListener(_markDirty);
    _regNoController.addListener(_markDirty);
    _addressController.addListener(_markDirty);
  }

  @override
  void dispose() {
    _nameController.dispose();
    _phoneController.dispose();
    _storeNameController.dispose();
    _regNoController.dispose();
    _addressController.dispose();
    super.dispose();
  }

  void _markDirty() {
    if (!_isEditing || _hasChanges) return;
    setState(() => _hasChanges = true);
  }

  void _resetDraft() {
    _nameController.text = _userData['name'] ?? "";
    _phoneController.text =
        _userData['phone_number'] ?? _userData['phone'] ?? "";
    _storeNameController.text =
        _userData['retailer_profile']?['store_name'] ?? '';
    _regNoController.text =
        _userData['retailer_profile']?['business_reg_no'] ?? '';
    _addressController.text =
        _userData['retailer_profile']?['outlet_address'] ?? '';
    _profileImage = null;
    _hasChanges = false;
  }

  void _toggleEditing() {
    setState(() {
      _isEditing = !_isEditing;
      if (!_isEditing) _resetDraft();
    });
  }

  Future<void> _pickImage() async {
    if (!_isEditing) return;
    final ImagePicker picker = ImagePicker();
    final XFile? image = await picker.pickImage(source: ImageSource.gallery);
    if (image != null) {
      setState(() {
        _profileImage = File(image.path);
        _hasChanges = true;
      });
    }
  }

  Future<void> _updateProfile() async {
    setState(() => _isSaving = true);
    try {
      final token = await AuthSessionService.getToken();

      var request =
          http.MultipartRequest('POST', Uri.parse('$baseUrl/user/update'));
      request.headers['Authorization'] = 'Bearer $token';
      request.headers['Accept'] = 'application/json';

      request.fields['name'] = _nameController.text;
      request.fields['phone_number'] = _phoneController.text;

      request.fields['store_name'] = _storeNameController.text;
      request.fields['business_reg_no'] = _regNoController.text;
      request.fields['outlet_address'] = _addressController.text;

      if (_profileImage != null) {
        request.files.add(await http.MultipartFile.fromPath(
            'profile_image', _profileImage!.path));
      }

      var streamedResponse = await request.send();
      var response = await http.Response.fromStream(streamedResponse);

      if (!mounted) return;

      if (response.statusCode == 200) {
        final updatedData =
            (jsonDecode(response.body)['user'] as Map).cast<String, dynamic>();
        final nextVersion = DateTime.now().millisecondsSinceEpoch;
        await ProfileImageService.evict(
          previousPath: _userData['profile_image'],
          nextPath: updatedData['profile_image'],
          currentVersion: _profileImageVersion,
          nextVersion: nextVersion,
        );
        if (!mounted) return;
        setState(() {
          _profileImageVersion = nextVersion;
          _userData = updatedData;
          _isEditing = false;
          _profileImage = null;
          _hasChanges = false;
        });
        widget.onProfileUpdate();

        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
              content: Text("Profile Updated Successfully!"),
              backgroundColor: Colors.green),
        );
      } else {
        String message = "Update Failed";
        try {
          final body = jsonDecode(response.body);
          if (body is Map && body['message'] != null) {
            message = body['message'].toString();
          }
        } catch (_) {}
        if (!mounted) return;
        ScaffoldMessenger.of(context).showSnackBar(
            SnackBar(content: Text(message), backgroundColor: Colors.red));
      }
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(const SnackBar(
          content: Text("Connection Error"), backgroundColor: Colors.red));
    } finally {
      if (mounted) setState(() => _isSaving = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    ImageProvider? backgroundImage;
    if (_profileImage != null) {
      backgroundImage = FileImage(_profileImage!);
    } else if (_userData['profile_image'] != null) {
      final imageUrl = ProfileImageService.buildUrl(
        _userData['profile_image'],
        version: _profileImageVersion,
      );
      if (imageUrl != null) {
        backgroundImage = NetworkImage(imageUrl);
      }
    }

    String storeName = _userData['retailer_profile']?['store_name'] ?? 'N/A';
    String regNo = _userData['retailer_profile']?['business_reg_no'] ?? 'N/A';
    String address = _userData['retailer_profile']?['outlet_address'] ?? 'N/A';

    return Scaffold(
      backgroundColor: Colors.transparent,
      appBar: GradientAppBar(
        title: "Store Profile",
        gradientColors: const [
          Color(0xFFBF360C),
          Color(0xFFE65100),
          Color(0xFFFF6D00),
        ],
        actions: [
          IconButton(
            icon: AnimatedSwitcher(
              duration: const Duration(milliseconds: 180),
              transitionBuilder: (child, animation) => RotationTransition(
                turns: Tween<double>(begin: 0.85, end: 1).animate(animation),
                child: FadeTransition(opacity: animation, child: child),
              ),
              child: Icon(
                _isEditing ? Icons.close_rounded : Icons.edit_rounded,
                key: ValueKey(_isEditing),
                color: Colors.white,
              ),
            ),
            onPressed: _toggleEditing,
          ),
          const SizedBox(width: 10),
        ],
      ),
      body: GradientBackground(
        colors: GradientBackground.retailer,
        child: SingleChildScrollView(
          padding: const EdgeInsets.symmetric(horizontal: 20),
          child: Column(
            children: [
              const SizedBox(height: 30),
              AnimatedSwitcher(
                duration: const Duration(milliseconds: 250),
                transitionBuilder: (child, animation) => FadeTransition(
                  opacity: animation,
                  child: SizeTransition(sizeFactor: animation, child: child),
                ),
                child: _isEditing
                    ? Container(
                        key: const ValueKey('editing-banner'),
                        margin: const EdgeInsets.only(bottom: 14),
                        padding: const EdgeInsets.symmetric(
                            horizontal: 14, vertical: 8),
                        decoration: BoxDecoration(
                          color: const Color(0xFFE65100).withValues(alpha: 0.1),
                          borderRadius: BorderRadius.circular(14),
                          border: Border.all(
                            color:
                                const Color(0xFFE65100).withValues(alpha: 0.35),
                          ),
                        ),
                        child: Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            const Icon(Icons.edit_note_rounded,
                                size: 18, color: Color(0xFFE65100)),
                            const SizedBox(width: 8),
                            Text(
                              _hasChanges
                                  ? "Unsaved changes"
                                  : "Editing mode enabled",
                              style: const TextStyle(
                                  color: Color(0xFFBF360C),
                                  fontWeight: FontWeight.w600),
                            ),
                          ],
                        ),
                      )
                    : const SizedBox.shrink(key: ValueKey('view-banner')),
              ),
              GlassCard(
                child: Padding(
                  padding: const EdgeInsets.all(25.0),
                  child: Column(
                    children: [
                      GestureDetector(
                        onTap: _pickImage,
                        child: Stack(
                          alignment: Alignment.bottomRight,
                          children: [
                            AnimatedContainer(
                              duration: const Duration(milliseconds: 220),
                              curve: Curves.easeOutCubic,
                              decoration: BoxDecoration(
                                shape: BoxShape.circle,
                                border: Border.all(
                                    color: const Color(0xFFE65100).withValues(
                                        alpha: _isEditing ? 0.65 : 0.3),
                                    width: _isEditing ? 4 : 3),
                                boxShadow: _isEditing
                                    ? [
                                        BoxShadow(
                                          color: const Color(0xFFE65100)
                                              .withValues(alpha: 0.2),
                                          blurRadius: 18,
                                          spreadRadius: 1,
                                        )
                                      ]
                                    : null,
                              ),
                              child: CircleAvatar(
                                radius: 50,
                                backgroundColor: const Color(0xFFE65100)
                                    .withValues(alpha: 0.1),
                                backgroundImage: backgroundImage,
                                onBackgroundImageError: backgroundImage != null
                                    ? (e, s) => debugPrint(
                                        'Profile image load error: $e')
                                    : null,
                                child: backgroundImage == null
                                    ? const Icon(Icons.store,
                                        size: 50, color: Color(0xFFE65100))
                                    : null,
                              ),
                            ),
                            if (_isEditing)
                              AnimatedScale(
                                duration: const Duration(milliseconds: 180),
                                scale: _hasChanges ? 1.08 : 1,
                                child: Container(
                                  padding: const EdgeInsets.all(6),
                                  decoration: const BoxDecoration(
                                    color: Color(0xFFE65100),
                                    shape: BoxShape.circle,
                                  ),
                                  child: const Icon(Icons.camera_alt,
                                      size: 16, color: Colors.white),
                                ),
                              ),
                          ],
                        ),
                      ),
                      const SizedBox(height: 15),
                      if (_isEditing)
                        TextField(
                          controller: _nameController,
                          textAlign: TextAlign.center,
                          style: const TextStyle(
                              fontSize: 18,
                              fontWeight: FontWeight.bold,
                              color: Color(0xFF37474F)),
                          decoration: InputDecoration(
                            labelText: "Manager Name",
                            labelStyle: TextStyle(color: Colors.grey[600]),
                            enabledBorder: UnderlineInputBorder(
                                borderSide: BorderSide(
                                    color: const Color(0xFFE65100)
                                        .withValues(alpha: 0.3))),
                            focusedBorder: const UnderlineInputBorder(
                                borderSide:
                                    BorderSide(color: Color(0xFFE65100))),
                          ),
                        )
                      else
                        Text(
                          _userData['name'] ?? "Manager Name",
                          textAlign: TextAlign.center,
                          style: const TextStyle(
                              fontSize: 22,
                              fontWeight: FontWeight.bold,
                              color: Color(0xFF37474F)),
                        ),
                      const SizedBox(height: 5),
                      Text("Retail Partner",
                          style: TextStyle(color: Colors.grey[600])),
                    ],
                  ),
                ),
              ),
              const SizedBox(height: 25),
              _buildSectionLabel("Store Details"),
              GlassCard(
                child: Column(
                  children: [
                    _buildInfoTile(
                        icon: Icons.store_mall_directory,
                        label: "Store Name",
                        value: storeName,
                        isEditable: _isEditing,
                        controller: _storeNameController),
                    Divider(
                        height: 1, color: Colors.grey.withValues(alpha: 0.2)),
                    _buildInfoTile(
                        icon: Icons.confirmation_number,
                        label: "Business Reg No (SSM)",
                        value: regNo,
                        isEditable: _isEditing,
                        controller: _regNoController),
                    Divider(
                        height: 1, color: Colors.grey.withValues(alpha: 0.2)),
                    _buildInfoTile(
                        icon: Icons.location_on,
                        label: "Outlet Address",
                        value: address,
                        isEditable: _isEditing,
                        controller: _addressController),
                  ],
                ),
              ),
              const SizedBox(height: 25),
              _buildSectionLabel("Contact Info"),
              GlassCard(
                child: Column(
                  children: [
                    _buildInfoTile(
                        icon: Icons.phone,
                        label: "Phone",
                        value: _userData['phone_number'] ?? "N/A",
                        isEditable: _isEditing,
                        controller: _phoneController),
                    Divider(
                        height: 1, color: Colors.grey.withValues(alpha: 0.2)),
                    _buildInfoTile(
                        icon: Icons.email,
                        label: "Email",
                        value: _userData['email'] ?? "N/A"),
                  ],
                ),
              ),
              const SizedBox(height: 100),
            ],
          ),
        ),
      ),
      floatingActionButton: AnimatedSaveFab(
        isVisible: _isEditing,
        isSaving: _isSaving,
        hasChanges: _hasChanges,
        color: const Color(0xFFE65100),
        heroTag: 'retailer-profile-save',
        onPressed: _updateProfile,
      ),
    );
  }

  Widget _buildSectionLabel(String text) {
    return Padding(
      padding: const EdgeInsets.only(left: 10, bottom: 10),
      child: Align(
        alignment: Alignment.centerLeft,
        child: Text(text,
            style: const TextStyle(
                fontSize: 14,
                fontWeight: FontWeight.w700,
                color: Color(0xFFBF360C),
                letterSpacing: 0.5)),
      ),
    );
  }

  Widget _buildInfoTile(
      {required IconData icon,
      required String label,
      required String value,
      bool isEditable = false,
      TextEditingController? controller}) {
    return ListTile(
      contentPadding: const EdgeInsets.symmetric(horizontal: 20, vertical: 4),
      leading: Container(
        padding: const EdgeInsets.all(10),
        decoration: BoxDecoration(
          color: const Color(0xFFE65100).withValues(alpha: 0.1),
          borderRadius: BorderRadius.circular(12),
        ),
        child: Icon(icon, color: const Color(0xFFE65100), size: 22),
      ),
      title:
          Text(label, style: TextStyle(fontSize: 12, color: Colors.grey[600])),
      subtitle: isEditable && controller != null
          ? TextField(
              controller: controller,
              style: const TextStyle(
                  fontWeight: FontWeight.bold, color: Color(0xFF37474F)),
              decoration: InputDecoration(
                isDense: true,
                contentPadding: const EdgeInsets.symmetric(vertical: 8),
                enabledBorder: UnderlineInputBorder(
                    borderSide: BorderSide(
                        color: const Color(0xFFE65100).withValues(alpha: 0.3))),
                focusedBorder: const UnderlineInputBorder(
                    borderSide: BorderSide(color: Color(0xFFE65100))),
              ),
            )
          : Text(value,
              style: const TextStyle(
                  fontWeight: FontWeight.bold,
                  fontSize: 15,
                  color: Color(0xFF37474F))),
    );
  }
}
