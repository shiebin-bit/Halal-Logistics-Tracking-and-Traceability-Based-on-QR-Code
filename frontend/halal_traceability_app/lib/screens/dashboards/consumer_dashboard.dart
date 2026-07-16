import 'dart:async';
import 'dart:convert';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:http/http.dart' as http;
import 'package:intl/intl.dart';
import 'package:mobile_scanner/mobile_scanner.dart';
import 'package:image_picker/image_picker.dart';

import '../../config.dart';
import '../../services/batch_route_mapper.dart';
import '../../services/consumer_verification_service.dart';
import '../../services/qr_payload_service.dart';
import '../../widgets/route_map_card.dart';
import 'widgets/dashboard_widgets.dart';

/// Public consumer screen for batch lookup and authenticity verification.
class ConsumerDashboard extends StatefulWidget {
  const ConsumerDashboard({super.key});

  @override
  State<ConsumerDashboard> createState() => _ConsumerDashboardState();
}

class _ConsumerDashboardState extends State<ConsumerDashboard> {
  // --- CONTROLLERS ---
  final TextEditingController _searchController = TextEditingController();
  final ScrollController _scrollController = ScrollController();
  Timer? _searchDebounce;

  // --- STATE VARIABLES ---
  final List<dynamic> _batches = [];
  bool _isInitialLoading = false;
  bool _isLoadingMore = false;
  bool _hasMore = true;
  int _page = 1;
  String _searchQuery = "";
  String? _loadError;
  DateTime? _updatedAt;
  int _requestGeneration = 0;

  @override
  void initState() {
    super.initState();
    _fetchBatches(refresh: true);

    // Pagination Listener
    _scrollController.addListener(() {
      if (_scrollController.position.extentAfter < 240) {
        _fetchBatches();
      }
    });
  }

  @override
  void dispose() {
    _searchController.dispose();
    _scrollController.dispose();
    _searchDebounce?.cancel();
    super.dispose();
  }

  // --- FETCH DATA ---
  Future<void> _fetchBatches({bool refresh = false}) async {
    if (!refresh && (_isLoadingMore || !_hasMore)) return;

    final generation = refresh ? ++_requestGeneration : _requestGeneration;
    final requestedPage = refresh ? 1 : _page;
    if (refresh) {
      setState(() {
        _page = 1;
        _hasMore = true;
        _isInitialLoading = _batches.isEmpty;
        _loadError = null;
      });
    } else {
      setState(() => _isLoadingMore = true);
    }

    try {
      final uri = Uri.parse('$baseUrl/public/batches').replace(
        queryParameters: {
          'page': '$requestedPage',
          if (_searchQuery.trim().isNotEmpty) 'search': _searchQuery.trim(),
        },
      );
      final response =
          await http.get(uri, headers: {'Accept': 'application/json'});

      if (generation != _requestGeneration || !mounted) return;
      if (response.statusCode != 200) {
        throw Exception('The verification service returned an error.');
      }

      final data = jsonDecode(response.body) as Map<String, dynamic>;
      final newItems = (data['data'] as List?) ?? const [];
      final currentPage = (data['current_page'] as num?)?.toInt();
      final lastPage = (data['last_page'] as num?)?.toInt();
      setState(() {
        if (refresh) {
          _batches
            ..clear()
            ..addAll(newItems);
        } else {
          final existingIds = _batches.map((item) => item['id']).toSet();
          _batches.addAll(
            newItems.where((item) => !existingIds.contains(item['id'])),
          );
        }
        _page = requestedPage + 1;
        _hasMore = currentPage != null && lastPage != null
            ? currentPage < lastPage
            : newItems.length >= 10;
        _loadError = null;
        _updatedAt = DateTime.now();
      });
    } catch (_) {
      if (generation != _requestGeneration || !mounted) return;
      setState(() {
        _loadError =
            'Unable to load public verification data. Check your connection and try again.';
      });
    } finally {
      if (generation == _requestGeneration && mounted) {
        setState(() {
          _isInitialLoading = false;
          _isLoadingMore = false;
        });
      }
    }
  }

  // --- ACTIONS ---
  void _onSearchChanged(String value) {
    setState(() => _searchQuery = value);
    _searchDebounce?.cancel();
    _searchDebounce = Timer(
      const Duration(milliseconds: 400),
      () => _fetchBatches(refresh: true),
    );
  }

  void _submitSearch() {
    _searchDebounce?.cancel();
    _fetchBatches(refresh: true);
  }

  Future<void> _scanQR() async {
    final result = await Navigator.push(
      context,
      MaterialPageRoute(builder: (context) => const QRScannerPage()),
    );

    final batchId = QrPayloadService.extractBatchId(result?.toString());
    if (batchId == null) {
      if (!mounted || result == null) return;
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Invalid batch QR code format.')),
      );
      return;
    }

    if (mounted) {
      _searchController.text = batchId;
      setState(() => _searchQuery = batchId);
      _submitSearch();
    }
  }

  void _openBatchDetails(Map<String, dynamic> batch) {
    Navigator.push(
      context,
      MaterialPageRoute(
        builder: (context) => ConsumerBatchDetailScreen(batchData: batch),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      extendBodyBehindAppBar: true,
      appBar: AppBar(
        backgroundColor: Colors.transparent,
        elevation: 0,
        leading: IconButton(
          tooltip: 'Back to sign in',
          icon: const Icon(Icons.arrow_back_ios, color: Colors.white),
          onPressed: () => Navigator.pop(context),
        ),
        title: const Text("Public Verification",
            style: TextStyle(color: Colors.white, fontWeight: FontWeight.bold)),
        centerTitle: true,
        actions: [
          IconButton(
            tooltip: 'Refresh public batches',
            icon: const Icon(Icons.refresh, color: Colors.white),
            onPressed: () => _fetchBatches(refresh: true),
          )
        ],
      ),
      body: Stack(
        children: [
          // 1. GREEN GRADIENT BACKGROUND
          Container(
            height: double.infinity,
            width: double.infinity,
            decoration: const BoxDecoration(
              gradient: LinearGradient(
                colors: [Color(0xFF1B5E20), Color(0xFF43A047)],
                begin: Alignment.topLeft,
                end: Alignment.bottomRight,
              ),
            ),
          ),
          Positioned(
              top: -50,
              right: -50,
              child: Container(
                  height: 200,
                  width: 200,
                  decoration: BoxDecoration(
                      color: Colors.white.withValues(alpha: 0.05),
                      shape: BoxShape.circle))),
          Positioned(
              bottom: 100,
              left: -30,
              child: Container(
                  height: 150,
                  width: 150,
                  decoration: BoxDecoration(
                      color: Colors.white.withValues(alpha: 0.05),
                      shape: BoxShape.circle))),

          // 2. MAIN CONTENT
          SafeArea(
            child: Column(
              children: [
                const SizedBox(height: 10),
                const Icon(Icons.verified_user_outlined,
                    size: 58, color: Colors.white),
                const SizedBox(height: 8),
                const Text("Trace Your Food Journey",
                    style: TextStyle(
                        fontSize: 23,
                        fontWeight: FontWeight.bold,
                        color: Colors.white)),
                const Text("Verify Halal Authenticity & Logistics Safety",
                    style: TextStyle(color: Colors.white70, fontSize: 14)),
                const SizedBox(height: 20),

                // --- SEARCH BAR ---
                Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 24.0),
                  child: Container(
                    decoration: BoxDecoration(
                      color: Colors.white,
                      borderRadius: BorderRadius.circular(30), // pill shape
                      boxShadow: [
                        BoxShadow(
                            color: Colors.black.withValues(alpha: 0.1),
                            blurRadius: 25,
                            spreadRadius: 2,
                            offset: const Offset(0, 10))
                      ],
                    ),
                    child: TextField(
                      controller: _searchController,
                      onChanged: _onSearchChanged,
                      onSubmitted: (_) => _submitSearch(),
                      textInputAction: TextInputAction.search,
                      autocorrect: false,
                      decoration: InputDecoration(
                        hintText: "Enter Batch ID (e.g., B-2025-001)",
                        hintStyle: TextStyle(color: Colors.grey[400]),
                        border: InputBorder.none,
                        contentPadding: const EdgeInsets.all(20),
                        suffixIcon: Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            IconButton(
                              tooltip: 'Scan batch QR code',
                              icon: const Icon(Icons.qr_code_scanner,
                                  color: Color(0xFF1B5E20)),
                              onPressed: _scanQR,
                            ),
                            Container(
                                height: 30, width: 1, color: Colors.grey[300]),
                            IconButton(
                              tooltip: 'Search batches',
                              icon: const Icon(Icons.search,
                                  color: Color(0xFF1B5E20)),
                              onPressed: _submitSearch,
                            ),
                            const SizedBox(width: 8),
                          ],
                        ),
                      ),
                    ),
                  ),
                ),

                const SizedBox(height: 20),

                // --- LIVE BATCH LIST ---
                Expanded(
                  child: Container(
                    margin: const EdgeInsets.only(top: 10),
                    decoration: const BoxDecoration(
                      color: Colors.white,
                      borderRadius: BorderRadius.only(
                          topLeft: Radius.circular(30),
                          topRight: Radius.circular(30)),
                    ),
                    child: _buildBatchResults(),
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildBatchResults() {
    if (_isInitialLoading && _batches.isEmpty) {
      return const ShimmerLoader(itemCount: 4);
    }

    if (_loadError != null && _batches.isEmpty) {
      return OperationalStateCard(
        icon: Icons.cloud_off_rounded,
        title: 'Verification service unavailable',
        message: _loadError!,
        onRetry: () => _fetchBatches(refresh: true),
      );
    }

    if (_batches.isEmpty) {
      final hasQuery = _searchQuery.trim().isNotEmpty;
      return Center(
        child: SingleChildScrollView(
          physics: const AlwaysScrollableScrollPhysics(),
          padding: const EdgeInsets.all(28),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(
                hasQuery ? Icons.search_off_rounded : Icons.qr_code_rounded,
                size: 58,
                color: Colors.grey[350],
              ),
              const SizedBox(height: 14),
              Text(
                hasQuery ? 'No matching batch found' : 'No public batches yet',
                style: Theme.of(context).textTheme.titleMedium,
              ),
              const SizedBox(height: 8),
              Text(
                hasQuery
                    ? 'Check the batch ID or scan the QR code on the package.'
                    : 'Scan a HalalTrack QR code to verify a product.',
                textAlign: TextAlign.center,
                style: TextStyle(color: Colors.grey[600]),
              ),
              const SizedBox(height: 20),
              FilledButton.icon(
                onPressed: _scanQR,
                icon: const Icon(Icons.qr_code_scanner_rounded),
                label: const Text('Scan QR code'),
              ),
            ],
          ),
        ),
      );
    }

    final reduceMotion = MediaQuery.disableAnimationsOf(context);
    return RefreshIndicator(
      onRefresh: () => _fetchBatches(refresh: true),
      child: ListView.builder(
        controller: _scrollController,
        physics: const AlwaysScrollableScrollPhysics(),
        padding: const EdgeInsets.fromLTRB(20, 14, 20, 24),
        itemCount: _batches.length + 1 + (_isLoadingMore ? 1 : 0),
        itemBuilder: (context, index) {
          if (index == 0) {
            if (_loadError == null) {
              return Padding(
                padding: const EdgeInsets.only(bottom: 12),
                child: DataFreshnessLabel(updatedAt: _updatedAt),
              );
            }
            return Container(
              margin: const EdgeInsets.only(bottom: 12),
              padding: const EdgeInsets.all(12),
              decoration: BoxDecoration(
                color: const Color(0xFFFFF7ED),
                borderRadius: BorderRadius.circular(12),
              ),
              child: Row(
                children: [
                  const Icon(Icons.warning_amber_rounded,
                      color: Color(0xFFB45309)),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Text(
                      _loadError!,
                      style: const TextStyle(
                        color: Color(0xFF92400E),
                        fontSize: 12,
                      ),
                    ),
                  ),
                  TextButton(
                    onPressed: () => _fetchBatches(refresh: true),
                    child: const Text('Retry'),
                  ),
                ],
              ),
            );
          }

          final batchIndex = index - 1;
          if (batchIndex == _batches.length) {
            return const Center(
              child: Padding(
                padding: EdgeInsets.all(12),
                child: CircularProgressIndicator(),
              ),
            );
          }

          final card = _buildBatchCard(_batches[batchIndex]);
          if (reduceMotion) return card;
          return TweenAnimationBuilder<double>(
            key: ValueKey(_batches[batchIndex]['id']),
            tween: Tween(begin: 0, end: 1),
            duration: const Duration(milliseconds: 220),
            curve: Curves.easeOutCubic,
            builder: (context, value, child) => Opacity(
              opacity: value,
              child: Transform.translate(
                offset: Offset(0, 18 * (1 - value)),
                child: child,
              ),
            ),
            child: card,
          );
        },
      ),
    );
  }

  // --- WIDGET: BATCH CARD ---
  Widget _buildBatchCard(Map<String, dynamic> item) {
    final status = (item['status'] ?? 'Unknown').toString();
    final normalizedStatus = status.toLowerCase();
    final statusColor = normalizedStatus.contains('revoked') ||
            normalizedStatus.contains('invalid') ||
            normalizedStatus.contains('rejected')
        ? const Color(0xFFC62828)
        : normalizedStatus.contains('delivered')
            ? const Color(0xFF2E7D32)
            : normalizedStatus.contains('transit')
                ? const Color(0xFF1565C0)
                : normalizedStatus.contains('qr')
                    ? const Color(0xFF6C63FF)
                    : const Color(0xFFEF6C00);

    return Container(
      margin: const EdgeInsets.only(bottom: 12),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(15),
        boxShadow: [
          BoxShadow(
            color: Colors.black.withValues(alpha: 0.04),
            blurRadius: 12,
            offset: const Offset(0, 4),
          )
        ],
      ),
      child: Material(
        color: Colors.transparent,
        child: InkWell(
          borderRadius: BorderRadius.circular(15),
          splashColor: statusColor.withValues(alpha: 0.1),
          highlightColor: statusColor.withValues(alpha: 0.05),
          onTap: () => _openBatchDetails(item),
          child: Padding(
            padding: const EdgeInsets.all(16.0),
            child: Row(
              children: [
                Container(
                  padding: const EdgeInsets.all(12),
                  decoration: BoxDecoration(
                      color: statusColor.withValues(alpha: 0.1),
                      borderRadius: BorderRadius.circular(12)),
                  child: Icon(Icons.inventory_2, color: statusColor),
                ),
                const SizedBox(width: 15),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(item['batch_id'] ?? 'Unknown ID',
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: const TextStyle(
                              fontWeight: FontWeight.bold, fontSize: 16)),
                      Text("${item['product_type'] ?? ''}",
                          maxLines: 2,
                          overflow: TextOverflow.ellipsis,
                          style:
                              TextStyle(color: Colors.grey[600], fontSize: 12)),
                      const SizedBox(height: 5),
                      Container(
                        padding: const EdgeInsets.symmetric(
                            horizontal: 8, vertical: 2),
                        decoration: BoxDecoration(
                            color: statusColor.withValues(alpha: 0.1),
                            borderRadius: BorderRadius.circular(4)),
                        child: Text(status.toUpperCase(),
                            style: TextStyle(
                                fontSize: 10,
                                fontWeight: FontWeight.bold,
                                color: statusColor)),
                      ),
                    ],
                  ),
                ),
                const Icon(Icons.arrow_forward_ios,
                    size: 14, color: Colors.grey),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

// --- NEW PAGE: BATCH DETAILS (WITH TABS) ---
/// Consumer-facing batch details with product and route timeline tabs.
class ConsumerBatchDetailScreen extends StatefulWidget {
  final Map<String, dynamic> batchData;

  const ConsumerBatchDetailScreen({super.key, required this.batchData});

  @override
  State<ConsumerBatchDetailScreen> createState() =>
      _ConsumerBatchDetailScreenState();
}

class _ConsumerBatchDetailScreenState extends State<ConsumerBatchDetailScreen> {
  late Map<String, dynamic> _batchData;
  bool _isLoadingDetail = true;
  bool _hasCurrentDetail = false;
  String? _detailError;

  @override
  void initState() {
    super.initState();
    _batchData = Map<String, dynamic>.from(widget.batchData);
    _fetchBatchDetail();
  }

  Future<void> _fetchBatchDetail() async {
    final batchId = (_batchData['batch_id'] ?? '').toString();
    if (batchId.isEmpty) {
      setState(() {
        _isLoadingDetail = false;
        _hasCurrentDetail = false;
        _detailError = 'This batch does not contain a valid batch ID.';
      });
      return;
    }

    if (mounted) {
      setState(() {
        _isLoadingDetail = true;
        _detailError = null;
      });
    }

    try {
      final response = await http.get(
        Uri.parse('$baseUrl/public/batches/$batchId'),
        headers: {'Accept': 'application/json'},
      );

      if (response.statusCode == 200) {
        final data = jsonDecode(response.body) as Map<String, dynamic>;
        final batch = (data['batch'] as Map?)?.cast<String, dynamic>();
        if (batch != null && mounted) {
          setState(() {
            _batchData = batch;
            _hasCurrentDetail = true;
          });
        }
      } else {
        throw Exception('Unable to confirm current batch details.');
      }
    } catch (_) {
      if (mounted) {
        setState(() {
          _hasCurrentDetail = false;
          _detailError =
              'Current verification details are unavailable. The list snapshot below may be out of date.';
        });
      }
    } finally {
      if (mounted) {
        setState(() => _isLoadingDetail = false);
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    return DefaultTabController(
      length: 2,
      child: Scaffold(
        appBar: AppBar(
          title: Text(_batchData['batch_id'] ?? "Batch Details"),
          backgroundColor: const Color(0xFF1B5E20),
          foregroundColor: Colors.white,
          bottom: const TabBar(
            indicatorColor: Colors.white,
            labelColor: Colors.white,
            unselectedLabelColor: Colors.white70,
            tabs: [
              Tab(icon: Icon(Icons.info_outline), text: "Product Details"),
              Tab(icon: Icon(Icons.timeline), text: "Supply Chain"),
            ],
          ),
        ),
        body: Column(
          children: [
            if (_detailError != null)
              Container(
                width: double.infinity,
                padding: const EdgeInsets.fromLTRB(16, 10, 10, 10),
                color: const Color(0xFFFFF7ED),
                child: Row(
                  children: [
                    const Icon(Icons.warning_amber_rounded,
                        color: Color(0xFFB45309)),
                    const SizedBox(width: 8),
                    Expanded(
                      child: Text(
                        _detailError!,
                        style: const TextStyle(
                          color: Color(0xFF92400E),
                          fontSize: 12,
                        ),
                      ),
                    ),
                    TextButton(
                      onPressed: _isLoadingDetail ? null : _fetchBatchDetail,
                      child: const Text('Retry'),
                    ),
                  ],
                ),
              ),
            Expanded(
              child: TabBarView(
                children: [
                  _buildDetailsTab(context),
                  _buildTimelineTab(),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }

  // --- TAB 1: PRODUCT DETAILS ---
  Widget _buildDetailsTab(BuildContext context) {
    final verification = ConsumerVerificationService.evaluate(
      _batchData,
      hasCurrentDetail: _hasCurrentDetail,
    );
    final verificationColor = _verificationColor(verification.level);
    final verificationIcon = _verificationIcon(verification.level);
    final reduceMotion = MediaQuery.disableAnimationsOf(context);
    final verificationMark = Container(
      padding: const EdgeInsets.all(15),
      decoration: BoxDecoration(
        color: verificationColor.withValues(alpha: 0.1),
        shape: BoxShape.circle,
      ),
      child: Icon(verificationIcon, color: verificationColor, size: 60),
    );

    return SingleChildScrollView(
      padding: const EdgeInsets.all(20),
      child: Column(
        children: [
          Card(
            elevation: 3,
            shape:
                RoundedRectangleBorder(borderRadius: BorderRadius.circular(15)),
            child: Padding(
              padding: const EdgeInsets.all(20),
              child: Column(
                children: [
                  if (reduceMotion)
                    verificationMark
                  else
                    TweenAnimationBuilder<double>(
                      tween: Tween(begin: 0.9, end: 1.0),
                      duration: const Duration(milliseconds: 220),
                      curve: Curves.easeOutCubic,
                      builder: (context, scale, child) =>
                          Transform.scale(scale: scale, child: child),
                      child: verificationMark,
                    ),
                  const SizedBox(height: 15),
                  Text(
                    verification.title.toUpperCase(),
                    textAlign: TextAlign.center,
                    style: TextStyle(
                      color: verificationColor,
                      fontWeight: FontWeight.bold,
                      fontSize: 16,
                    ),
                  ),
                  const SizedBox(height: 8),
                  Text(
                    verification.message,
                    textAlign: TextAlign.center,
                    style: TextStyle(color: Colors.grey[700], height: 1.4),
                  ),
                  const SizedBox(height: 20),
                  Wrap(
                    alignment: WrapAlignment.center,
                    spacing: 10,
                    runSpacing: 10,
                    children: [
                      _buildTrustBadge(
                        _batchData['certificate_active'] == true
                            ? "Certificate active"
                            : "Certificate not confirmed",
                        Icons.verified,
                        _batchData['certificate_active'] == true
                            ? Colors.green
                            : Colors.orange,
                      ),
                      _buildTrustBadge(
                        "Halal: ${_batchData['halal_status'] ?? 'unknown'}",
                        Icons.fact_check_outlined,
                        _batchData['halal_status'] == 'compliant'
                            ? Colors.green
                            : Colors.orange,
                      ),
                      _buildTrustBadge(
                        _batchData['freshness_score'] == null
                            ? "Freshness: N/A"
                            : "Freshness: ${_batchData['freshness_score']}%",
                        Icons.eco,
                        Colors.teal,
                      ),
                    ],
                  ),
                  const Divider(height: 30),
                  _buildDetailRow(
                      "Product", _batchData['product_type'] ?? "N/A"),
                  const Divider(),
                  _buildDetailRow(
                      "Weight", "${_batchData['weight'] ?? "N/A"} kg"),
                  const Divider(),
                  _buildDetailRow(
                      "Farm Origin", _batchData['origin_farm'] ?? "N/A"),
                  const Divider(),
                  _buildDetailRow(
                      "Processor", _batchData['processing_factory'] ?? "N/A"),
                  const Divider(),
                  _buildDetailRow(
                      "Current Status", _batchData['status'] ?? "N/A"),
                  const Divider(),
                  _buildDetailRow(
                      "Certificate No", _batchData['certificate_no'] ?? "N/A"),
                  const Divider(),
                  _buildDetailRow("Issuing Authority",
                      _batchData['certificate_authority'] ?? "N/A"),
                ],
              ),
            ),
          ),
          const SizedBox(height: 20),
          SizedBox(
            width: double.infinity,
            child: OutlinedButton.icon(
              icon: const Icon(Icons.copy_rounded),
              label: const Text("Copy batch ID"),
              style: OutlinedButton.styleFrom(
                padding: const EdgeInsets.symmetric(vertical: 14),
                shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(12)),
              ),
              onPressed: () async {
                final batchId = (_batchData['batch_id'] ?? '').toString();
                await Clipboard.setData(ClipboardData(text: batchId));
                if (!context.mounted) return;
                ScaffoldMessenger.of(context).showSnackBar(
                  const SnackBar(content: Text("Batch ID copied")),
                );
              },
            ),
          ),
          const SizedBox(height: 12),
          Text(
            "If the package does not match these details, keep the batch ID "
            "and contact the retailer or relevant halal authority.",
            textAlign: TextAlign.center,
            style: TextStyle(color: Colors.grey[600], height: 1.4),
          ),
        ],
      ),
    );
  }

  Color _verificationColor(ConsumerVerificationLevel level) {
    return switch (level) {
      ConsumerVerificationLevel.verified => Colors.green,
      ConsumerVerificationLevel.attention => Colors.orange,
      ConsumerVerificationLevel.investigation => Colors.redAccent,
      ConsumerVerificationLevel.unavailable => Colors.blueGrey,
    };
  }

  IconData _verificationIcon(ConsumerVerificationLevel level) {
    return switch (level) {
      ConsumerVerificationLevel.verified => Icons.verified_rounded,
      ConsumerVerificationLevel.attention => Icons.info_rounded,
      ConsumerVerificationLevel.investigation => Icons.warning_rounded,
      ConsumerVerificationLevel.unavailable => Icons.cloud_off_rounded,
    };
  }

  Widget _buildTrustBadge(String label, IconData icon, Color color) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
      decoration: BoxDecoration(
        color: color.withValues(alpha: 0.1),
        borderRadius: BorderRadius.circular(20),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(icon, color: color, size: 18),
          const SizedBox(width: 8),
          Text(label,
              style: TextStyle(
                  color: color, fontWeight: FontWeight.bold, fontSize: 12)),
        ],
      ),
    );
  }

  Widget _buildDetailRow(String title, String value) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 8.0),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Expanded(
            flex: 3,
            child: Text(title, style: const TextStyle(color: Colors.grey)),
          ),
          const SizedBox(width: 16),
          Expanded(
            flex: 5,
            child: Text(
              value,
              textAlign: TextAlign.right,
              maxLines: 3,
              overflow: TextOverflow.ellipsis,
              style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 16),
            ),
          ),
        ],
      ),
    );
  }

  // --- TAB 2: ROUTE TIMELINE ---
  Widget _buildTimelineTab() {
    final checkpoints = (_batchData['checkpoints'] as List?) ?? const [];
    final routePoints = BatchRouteMapper.toMapPoints(checkpoints);

    if (_isLoadingDetail) {
      return const Center(child: CircularProgressIndicator());
    }

    if (checkpoints.isEmpty) {
      return ListView(
        padding: const EdgeInsets.all(20),
        children: [
          RouteMapCard(
            title: 'Transit Route',
            points: routePoints,
            totalCheckpoints: checkpoints.length,
          ),
          const SizedBox(height: 20),
          const Text("Traceability Journey",
              style: TextStyle(fontSize: 18, fontWeight: FontWeight.bold)),
          const SizedBox(height: 16),
          Container(
            padding: const EdgeInsets.all(18),
            decoration: BoxDecoration(
              color: Colors.white,
              borderRadius: BorderRadius.circular(14),
              boxShadow: [
                BoxShadow(
                  color: Colors.black.withValues(alpha: 0.04),
                  blurRadius: 12,
                  offset: const Offset(0, 4),
                ),
              ],
            ),
            child: const Text(
              "No checkpoint timeline is available for this batch yet.",
              style: TextStyle(fontSize: 14),
            ),
          ),
        ],
      );
    }

    return ListView(
      padding: const EdgeInsets.all(20),
      children: [
        RouteMapCard(
          title: 'Transit Route',
          points: routePoints,
          totalCheckpoints: checkpoints.length,
        ),
        const SizedBox(height: 20),
        const Text("Traceability Journey",
            style: TextStyle(fontSize: 18, fontWeight: FontWeight.bold)),
        const SizedBox(height: 20),
        ...checkpoints.asMap().entries.map((entry) {
          final checkpoint = (entry.value as Map).cast<String, dynamic>();
          final isFirst = entry.key == 0;
          final isLast = entry.key == checkpoints.length - 1;

          return _buildTimelineItem(
            title: _timelineTitleFor(checkpoint),
            desc: _timelineDescriptionFor(checkpoint),
            date: _timelineDateFor(checkpoint),
            icon: _timelineIconFor(checkpoint['action_type']?.toString()),
            isCompleted: true,
            isFirst: isFirst,
            isLast: isLast,
          );
        }),
        const SizedBox(height: 30),
        Center(
          child: Text(
              "Verified against the signed QR and recorded checkpoints.",
              style: TextStyle(color: Colors.grey[400], fontSize: 11)),
        ),
      ],
    );
  }

  String _timelineTitleFor(Map<String, dynamic> checkpoint) {
    switch ((checkpoint['action_type'] ?? '').toString()) {
      case 'arrival':
        return 'Arrival Recorded';
      case 'handover':
        return 'Custody Transfer';
      case 'departure':
        return 'Departure Logged';
      case 'transit_update':
        return 'Transit Update';
      default:
        return 'Checkpoint Recorded';
    }
  }

  String _timelineDescriptionFor(Map<String, dynamic> checkpoint) {
    final location =
        (checkpoint['location_name'] ?? 'Unknown location').toString();
    final summary = (checkpoint['summary'] ?? '').toString().trim();
    final temperature = checkpoint['temperature']?.toString();

    final parts = <String>[location];

    if (temperature != null && temperature.isNotEmpty) {
      parts.add('Temp: $temperature°C');
    }

    if (summary.isNotEmpty) {
      parts.add(summary);
    }

    return parts.join(' • ');
  }

  String _timelineDateFor(Map<String, dynamic> checkpoint) {
    final raw = checkpoint['created_at']?.toString();
    if (raw == null || raw.isEmpty) {
      return 'Unknown time';
    }

    try {
      final parsed = DateTime.parse(raw).toLocal();
      return DateFormat('dd MMM yyyy, hh:mm a').format(parsed);
    } catch (_) {
      return raw;
    }
  }

  IconData _timelineIconFor(String? actionType) {
    switch (actionType) {
      case 'arrival':
        return Icons.store;
      case 'handover':
        return Icons.handshake;
      case 'departure':
        return Icons.logout_rounded;
      case 'transit_update':
        return Icons.local_shipping;
      default:
        return Icons.timeline;
    }
  }

  Widget _buildTimelineItem(
      {required String title,
      required String desc,
      required String date,
      required IconData icon,
      bool isCompleted = false,
      bool isFirst = false,
      bool isLast = false}) {
    Color color = isCompleted ? const Color(0xFF1B5E20) : Colors.grey[400]!;
    return IntrinsicHeight(
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          SizedBox(
            width: 50,
            child: Column(
              children: [
                if (!isFirst)
                  Expanded(child: Container(width: 2, color: color)),
                Container(
                  padding: const EdgeInsets.all(8),
                  decoration: BoxDecoration(
                    color: isCompleted ? color : color.withValues(alpha: 0.1),
                    shape: BoxShape.circle,
                    border: Border.all(color: color, width: 2),
                    boxShadow: isCompleted
                        ? [
                            BoxShadow(
                              color: color.withValues(alpha: 0.4),
                              blurRadius: 8,
                              spreadRadius: 1,
                              offset: const Offset(0, 2),
                            )
                          ]
                        : null,
                  ),
                  child: Icon(icon,
                      color: isCompleted ? Colors.white : color, size: 20),
                ),
                if (!isLast)
                  Expanded(
                      child: Container(
                          width: 2,
                          color: isCompleted ? color : Colors.grey[300])),
              ],
            ),
          ),
          const SizedBox(width: 15),
          Expanded(
            child: Padding(
              padding: const EdgeInsets.only(bottom: 30, top: 12),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(title,
                      style: TextStyle(
                          fontWeight: FontWeight.bold,
                          fontSize: 16,
                          color: isCompleted ? Colors.black87 : Colors.grey)),
                  const SizedBox(height: 4),
                  Text(desc,
                      style: TextStyle(color: Colors.grey[700], fontSize: 14)),
                  const SizedBox(height: 2),
                  Text(date,
                      style: TextStyle(
                          color: isCompleted
                              ? Colors.green[700]
                              : Colors.grey[500],
                          fontSize: 12,
                          fontWeight: FontWeight.w500)),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }
}

/// QR Scanner page with camera scanning and gallery upload support.
class QRScannerPage extends StatefulWidget {
  const QRScannerPage({super.key});

  @override
  State<QRScannerPage> createState() => _QRScannerPageState();
}

class _QRScannerPageState extends State<QRScannerPage> {
  final MobileScannerController controller = MobileScannerController();
  bool _hasCompletedScan = false;

  @override
  void dispose() {
    controller.dispose();
    super.dispose();
  }

  Future<void> _completeWithCode(String code) async {
    if (_hasCompletedScan || !mounted) return;
    _hasCompletedScan = true;
    try {
      await controller.stop();
    } catch (_) {
      // The controller may already be stopped while leaving the scanner.
    }
    if (mounted) Navigator.pop(context, code);
  }

  Future<void> _pickImageFromGallery() async {
    final ImagePicker picker = ImagePicker();
    final XFile? image = await picker.pickImage(source: ImageSource.gallery);

    if (image != null) {
      final BarcodeCapture? capture = await controller.analyzeImage(image.path);
      if (capture != null && capture.barcodes.isNotEmpty) {
        String? code;
        for (final barcode in capture.barcodes) {
          if (barcode.rawValue != null) {
            code = barcode.rawValue;
            break;
          }
        }
        if (code != null) {
          await _completeWithCode(code);
          return;
        }
      }
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text("No QR code found in image")),
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    // Define the size of the scanning area
    final double scanArea = (MediaQuery.of(context).size.width < 400 ||
            MediaQuery.of(context).size.height < 400)
        ? 250.0
        : 300.0;

    return Scaffold(
      extendBodyBehindAppBar: true,
      appBar: AppBar(
        title: const Text("Scan QR Code",
            style: TextStyle(fontWeight: FontWeight.bold)),
        backgroundColor: Colors.transparent,
        foregroundColor: Colors.white,
        elevation: 0,
        actions: [
          // Gallery Button
          Container(
            margin: const EdgeInsets.only(right: 10),
            decoration: const BoxDecoration(
                color: Colors.black45, shape: BoxShape.circle),
            child: IconButton(
              icon: const Icon(Icons.image, color: Colors.white),
              tooltip: "Upload from Gallery",
              onPressed: _hasCompletedScan ? null : _pickImageFromGallery,
            ),
          ),
          // Flashlight Button (FIXED)
          Container(
            margin: const EdgeInsets.only(right: 16),
            decoration: const BoxDecoration(
                color: Colors.black45, shape: BoxShape.circle),
            child: IconButton(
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
              tooltip: "Toggle flashlight",
              onPressed:
                  _hasCompletedScan ? null : () => controller.toggleTorch(),
            ),
          ),
        ],
      ),
      body: Stack(
        children: [
          MobileScanner(
            controller: controller,
            onDetect: (capture) {
              for (final barcode in capture.barcodes) {
                final code = barcode.rawValue;
                if (code != null) {
                  unawaited(_completeWithCode(code));
                  break;
                }
              }
            },
          ),
          CustomPaint(
            size: Size.infinite,
            painter: ScannerOverlayPainter(
              borderColor: Colors.white,
              borderRadius: 10,
              borderLength: 30,
              borderWidth: 10,
              cutoutSize: scanArea,
            ),
          ),
          Positioned(
            bottom: 100,
            left: 0,
            right: 0,
            child: Center(
              child: Container(
                padding:
                    const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
                decoration: BoxDecoration(
                    color: Colors.black54,
                    borderRadius: BorderRadius.circular(20)),
                child: const Text("Align QR code within the frame",
                    style: TextStyle(color: Colors.white, fontSize: 14)),
              ),
            ),
          ),
        ],
      ),
    );
  }
}

/// Custom painter for the QR scanner overlay frame with corner brackets.
class ScannerOverlayPainter extends CustomPainter {
  final Color borderColor;
  final double borderRadius;
  final double borderLength;
  final double borderWidth;
  final double cutoutSize;

  ScannerOverlayPainter({
    required this.borderColor,
    required this.borderRadius,
    required this.borderLength,
    required this.borderWidth,
    required this.cutoutSize,
  });

  @override
  void paint(Canvas canvas, Size size) {
    final double scanAreaSize = cutoutSize;
    final double left = (size.width - scanAreaSize) / 2;
    final double top = (size.height - scanAreaSize) / 2;
    final Rect cutoutRect =
        Rect.fromLTWH(left, top, scanAreaSize, scanAreaSize);

    // 1. Draw Semi-Transparent Background (Darkens everything except the hole)
    final Paint backgroundPaint = Paint()
      ..color = Colors.black.withValues(alpha: 0.6);
    final Path backgroundPath = Path()
      ..addRect(Rect.fromLTWH(0, 0, size.width, size.height))
      ..addRect(cutoutRect)
      ..fillType = PathFillType.evenOdd;

    canvas.drawPath(backgroundPath, backgroundPaint);

    // 2. Draw the White Corners (Bracket Look)
    final Paint borderPaint = Paint()
      ..color = borderColor
      ..style = PaintingStyle.stroke
      ..strokeWidth = 5 // Thickness of the white line
      ..strokeCap = StrokeCap.round; // Rounded line ends

    // Top-Left Corner
    canvas.drawPath(
      Path()
        ..moveTo(left, top + borderLength)
        ..lineTo(left, top + borderRadius)
        ..quadraticBezierTo(left, top, left + borderRadius, top)
        ..lineTo(left + borderLength, top),
      borderPaint,
    );

    // Top-Right Corner
    canvas.drawPath(
      Path()
        ..moveTo(left + scanAreaSize - borderLength, top)
        ..lineTo(left + scanAreaSize - borderRadius, top)
        ..quadraticBezierTo(
            left + scanAreaSize, top, left + scanAreaSize, top + borderRadius)
        ..lineTo(left + scanAreaSize, top + borderLength),
      borderPaint,
    );

    // Bottom-Right Corner
    canvas.drawPath(
      Path()
        ..moveTo(left + scanAreaSize, top + scanAreaSize - borderLength)
        ..lineTo(left + scanAreaSize, top + scanAreaSize - borderRadius)
        ..quadraticBezierTo(left + scanAreaSize, top + scanAreaSize,
            left + scanAreaSize - borderRadius, top + scanAreaSize)
        ..lineTo(left + scanAreaSize - borderLength, top + scanAreaSize),
      borderPaint,
    );

    // Bottom-Left Corner
    canvas.drawPath(
      Path()
        ..moveTo(left + borderLength, top + scanAreaSize)
        ..lineTo(left + borderRadius, top + scanAreaSize)
        ..quadraticBezierTo(
            left, top + scanAreaSize, left, top + scanAreaSize - borderRadius)
        ..lineTo(left, top + scanAreaSize - borderLength),
      borderPaint,
    );
  }

  @override
  bool shouldRepaint(covariant CustomPainter oldDelegate) => false;
}
