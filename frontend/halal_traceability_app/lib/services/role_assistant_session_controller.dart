import 'package:flutter/foundation.dart';

import '../models/assistant_message.dart';
import 'role_assistant_service.dart';

class RoleAssistantSessionController extends ChangeNotifier {
  RoleAssistantSessionController._(this.role);

  static const int maxMessages = 30;
  static final Map<String, RoleAssistantSessionController> _sessions = {};

  static RoleAssistantSessionController forRole(String role) {
    return _sessions.putIfAbsent(
      role,
      () => RoleAssistantSessionController._(role),
    );
  }

  static void clearAll() {
    for (final session in _sessions.values) {
      session._operation?.cancel();
      session._messages.clear();
      session._isSending = false;
      session._errorMessage = null;
      session.notifyListeners();
    }
    _sessions.clear();
  }

  final String role;
  final List<AssistantMessage> _messages = [];
  List<String> _suggestions = const [];
  String _disclaimer =
      'AI guidance supports operations only. Confirm final decisions in the official workflow.';
  bool _isSending = false;
  String? _errorMessage;
  RoleAssistantOperation? _operation;
  int _requestGeneration = 0;
  String? _lastScreen;
  String? _lastPrompt;
  Map<String, dynamic> _lastUiDraft = const {};
  Map<String, dynamic>? _lastActiveEntity;

  List<AssistantMessage> get messages => List.unmodifiable(_messages);
  List<String> get suggestions => List.unmodifiable(_suggestions);
  String get disclaimer => _disclaimer;
  bool get isSending => _isSending;
  String? get errorMessage => _errorMessage;

  void prepare(String screen) {
    _suggestions = RoleAssistantService.starterPromptsFor(role, screen);
    if (_messages.isEmpty) {
      _messages.add(
        AssistantMessage.assistant(
            RoleAssistantService.welcomeFor(role, screen)),
      );
    }
  }

  void newChat(String screen) {
    cancel();
    _messages
      ..clear()
      ..add(
        AssistantMessage.assistant(
            RoleAssistantService.welcomeFor(role, screen)),
      );
    _suggestions = RoleAssistantService.starterPromptsFor(role, screen);
    _errorMessage = null;
    _lastPrompt = null;
    notifyListeners();
  }

  Future<void> send({
    required String screen,
    required String prompt,
    required Map<String, dynamic> uiDraft,
    Map<String, dynamic>? activeEntity,
  }) async {
    if (_isSending || prompt.trim().isEmpty) return;

    _lastScreen = screen;
    _lastPrompt = prompt.trim();
    _lastUiDraft = Map<String, dynamic>.from(uiDraft);
    _lastActiveEntity =
        activeEntity == null ? null : Map<String, dynamic>.from(activeEntity);

    await _performRequest(addUserMessage: true);
  }

  Future<void> retry() async {
    if (_isSending || _lastPrompt == null || _lastScreen == null) return;
    await _performRequest(addUserMessage: false);
  }

  Future<void> _performRequest({required bool addUserMessage}) async {
    final history = List<AssistantMessage>.from(_messages);
    if (addUserMessage) {
      _messages.add(AssistantMessage.user(_lastPrompt!));
      _trimMessages();
    }

    _isSending = true;
    _errorMessage = null;
    final generation = ++_requestGeneration;
    notifyListeners();

    _operation = RoleAssistantService.startMessage(
      screen: _lastScreen!,
      prompt: _lastPrompt!,
      uiDraft: _lastUiDraft,
      activeEntity: _lastActiveEntity,
      history: history,
    );

    try {
      final reply = await _operation!.result;
      if (generation != _requestGeneration) return;

      _messages.add(
        AssistantMessage.assistant(
          reply.message,
          sources: reply.sources,
          refreshedAt: reply.refreshedAt,
        ),
      );
      _trimMessages();
      _suggestions = reply.suggestions;
      _disclaimer = reply.disclaimer;
    } catch (error) {
      if (generation != _requestGeneration) return;
      _errorMessage = error.toString().replaceFirst('Exception: ', '');
    } finally {
      if (generation == _requestGeneration) {
        _isSending = false;
        _operation = null;
        notifyListeners();
      }
    }
  }

  void cancel() {
    if (!_isSending) return;
    _requestGeneration++;
    _operation?.cancel();
    _operation = null;
    _isSending = false;
    _errorMessage = null;
    notifyListeners();
  }

  void _trimMessages() {
    if (_messages.length <= maxMessages) return;
    _messages.removeRange(0, _messages.length - maxMessages);
  }
}
