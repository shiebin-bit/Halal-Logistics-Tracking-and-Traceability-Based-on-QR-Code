import 'dart:convert';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:http/http.dart' as http;
import 'package:image_picker/image_picker.dart';

import '../../config.dart';
import '../../services/auth_session_service.dart';
import '../../services/profile_image_service.dart';
import '../../widgets/profile_avatar.dart';
import 'widgets/dashboard_widgets.dart';

class AdminProfileScreen extends StatefulWidget {
  const AdminProfileScreen({
    super.key,
    required this.userData,
    required this.onProfileUpdate,
  });

  final Map<String, dynamic> userData;
  final Future<void> Function() onProfileUpdate;

  @override
  State<AdminProfileScreen> createState() => _AdminProfileScreenState();
}

class _AdminProfileScreenState extends State<AdminProfileScreen> {
  final _formKey = GlobalKey<FormState>();
  late final TextEditingController _nameController;
  late final TextEditingController _phoneController;
  late Map<String, dynamic> _userData;
  File? _profileImage;
  bool _editing = false;
  bool _saving = false;
  int _imageVersion = DateTime.now().millisecondsSinceEpoch;

  @override
  void initState() {
    super.initState();
    _userData = Map<String, dynamic>.from(widget.userData);
    _nameController = TextEditingController(text: _userData['name'] ?? '');
    _phoneController =
        TextEditingController(text: _userData['phone_number'] ?? '');
  }

  @override
  void dispose() {
    _nameController.dispose();
    _phoneController.dispose();
    super.dispose();
  }

  bool get _hasChanges {
    return _profileImage != null ||
        _nameController.text.trim() != (_userData['name'] ?? '').toString() ||
        _phoneController.text.trim() !=
            (_userData['phone_number'] ?? '').toString();
  }

  Future<void> _pickImage() async {
    if (!_editing || _saving) return;
    final image = await ImagePicker().pickImage(
      source: ImageSource.gallery,
      imageQuality: 82,
      maxWidth: 1400,
    );
    if (image == null || !mounted) return;

    final file = File(image.path);
    if (await file.length() > 5 * 1024 * 1024) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Profile image must be 5MB or smaller.')),
      );
      return;
    }
    setState(() => _profileImage = file);
  }

  Future<void> _save() async {
    if (_saving || !_hasChanges || !_formKey.currentState!.validate()) return;
    setState(() => _saving = true);

    try {
      final token = await AuthSessionService.getToken();
      final request = http.MultipartRequest(
        'POST',
        Uri.parse('$baseUrl/user/update'),
      )
        ..headers.addAll({
          'Accept': 'application/json',
          'Authorization': 'Bearer $token',
        })
        ..fields['name'] = _nameController.text.trim()
        ..fields['phone_number'] = _phoneController.text.trim();

      if (_profileImage != null) {
        request.files.add(
          await http.MultipartFile.fromPath(
            'profile_image',
            _profileImage!.path,
          ),
        );
      }

      final response = await http.Response.fromStream(await request.send());
      final body = jsonDecode(response.body) as Map<String, dynamic>;
      if (response.statusCode != 200) {
        throw Exception(body['message'] ?? 'Unable to update profile.');
      }

      final updated = (body['user'] as Map).cast<String, dynamic>();
      final nextVersion = DateTime.now().millisecondsSinceEpoch;
      await ProfileImageService.evict(
        previousPath: _userData['profile_image'],
        nextPath: updated['profile_image'],
        currentVersion: _imageVersion,
        nextVersion: nextVersion,
      );
      if (!mounted) return;

      setState(() {
        _userData = updated;
        _profileImage = null;
        _imageVersion = nextVersion;
        _editing = false;
      });
      await widget.onProfileUpdate();
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Admin profile updated.')),
      );
    } catch (error) {
      if (!mounted) return;
      final message = error.toString().replaceFirst('Exception: ', '');
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(message)),
      );
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final imageUrl = ProfileImageService.buildUrl(
      _userData['profile_image'],
      version: _imageVersion,
    );
    final imageProvider = _profileImage != null
        ? FileImage(_profileImage!) as ImageProvider
        : imageUrl == null
            ? null
            : NetworkImage(imageUrl);

    return Scaffold(
      backgroundColor: const Color(0xFFF3F4F8),
      appBar: GradientAppBar(
        title: 'Admin Profile',
        gradientColors: const [
          Color(0xFF1A1A2E),
          Color(0xFF16213E),
          Color(0xFF0F3460),
        ],
        actions: [
          IconButton(
            tooltip: _editing ? 'Cancel editing' : 'Edit profile',
            onPressed: _saving
                ? null
                : () => setState(() {
                      _editing = !_editing;
                      if (!_editing) {
                        _nameController.text =
                            (_userData['name'] ?? '').toString();
                        _phoneController.text =
                            (_userData['phone_number'] ?? '').toString();
                        _profileImage = null;
                      }
                    }),
            icon: Icon(_editing ? Icons.close_rounded : Icons.edit_rounded),
          ),
          const SizedBox(width: 8),
        ],
      ),
      body: Form(
        key: _formKey,
        onChanged: () => setState(() {}),
        child: ListView(
          padding: const EdgeInsets.all(20),
          children: [
            GlassCard(
              padding: const EdgeInsets.all(24),
              child: Column(
                children: [
                  Semantics(
                    button: _editing,
                    label: _editing
                        ? 'Change admin profile photo'
                        : 'Admin profile photo',
                    child: InkWell(
                      customBorder: const CircleBorder(),
                      onTap: _editing ? _pickImage : null,
                      child: Stack(
                        alignment: Alignment.bottomRight,
                        children: [
                          ProfileAvatar(
                            displayName: (_userData['name'] ?? 'Administrator')
                                .toString(),
                            accentColor: const Color(0xFF0F3460),
                            imageProvider: imageProvider,
                            size: 104,
                          ),
                          if (_editing)
                            Container(
                              padding: const EdgeInsets.all(8),
                              decoration: const BoxDecoration(
                                color: Color(0xFF0F3460),
                                shape: BoxShape.circle,
                              ),
                              child: const Icon(
                                Icons.camera_alt_rounded,
                                color: Colors.white,
                                size: 18,
                              ),
                            ),
                        ],
                      ),
                    ),
                  ),
                  const SizedBox(height: 22),
                  TextFormField(
                    controller: _nameController,
                    enabled: _editing && !_saving,
                    textInputAction: TextInputAction.next,
                    validator: (value) => (value?.trim().length ?? 0) < 2
                        ? 'Enter your full name.'
                        : null,
                    decoration: const InputDecoration(
                      labelText: 'Name',
                      prefixIcon: Icon(Icons.person_outline_rounded),
                    ),
                  ),
                  const SizedBox(height: 14),
                  TextFormField(
                    initialValue: (_userData['email'] ?? '').toString(),
                    enabled: false,
                    decoration: const InputDecoration(
                      labelText: 'Email',
                      prefixIcon: Icon(Icons.mail_outline_rounded),
                    ),
                  ),
                  const SizedBox(height: 14),
                  TextFormField(
                    controller: _phoneController,
                    enabled: _editing && !_saving,
                    keyboardType: TextInputType.phone,
                    decoration: const InputDecoration(
                      labelText: 'Phone number',
                      prefixIcon: Icon(Icons.phone_outlined),
                    ),
                  ),
                  const SizedBox(height: 14),
                  const ListTile(
                    contentPadding: EdgeInsets.zero,
                    leading: Icon(Icons.admin_panel_settings_outlined),
                    title: Text('Administrator access'),
                    subtitle: Text(
                      'Can review approvals, batches, incidents, and certificates.',
                    ),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
      floatingActionButton: AnimatedSaveFab(
        isVisible: _editing,
        isSaving: _saving,
        hasChanges: _hasChanges,
        color: const Color(0xFF0F3460),
        heroTag: 'admin-profile-save',
        onPressed: _save,
      ),
    );
  }
}
