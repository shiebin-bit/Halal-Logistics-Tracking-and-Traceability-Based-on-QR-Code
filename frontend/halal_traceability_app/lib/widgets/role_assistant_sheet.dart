import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../models/assistant_message.dart';
import '../services/role_assistant_session_controller.dart';

class RoleAssistantSheet extends StatefulWidget {
  const RoleAssistantSheet({
    super.key,
    required this.role,
    required this.screen,
    required this.title,
    required this.accentColor,
    required this.contextBuilder,
    this.activeEntityBuilder,
    this.showCloseButton = true,
  });

  final String role;
  final String screen;
  final String title;
  final Color accentColor;
  final Map<String, dynamic> Function() contextBuilder;
  final Map<String, dynamic>? Function()? activeEntityBuilder;
  final bool showCloseButton;

  @override
  State<RoleAssistantSheet> createState() => _RoleAssistantSheetState();
}

class _RoleAssistantSheetState extends State<RoleAssistantSheet> {
  final TextEditingController _promptController = TextEditingController();
  final ScrollController _scrollController = ScrollController();
  late RoleAssistantSessionController _session;

  @override
  void initState() {
    super.initState();
    _bindSession();
  }

  @override
  void didUpdateWidget(covariant RoleAssistantSheet oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.role != widget.role) {
      _session.removeListener(_onSessionChanged);
      _bindSession();
    } else if (oldWidget.screen != widget.screen) {
      _session.prepare(widget.screen);
    }
  }

  void _bindSession() {
    _session = RoleAssistantSessionController.forRole(widget.role);
    _session.prepare(widget.screen);
    _session.addListener(_onSessionChanged);
  }

  void _onSessionChanged() {
    if (!mounted) return;
    setState(() {});
    _scrollToBottom();
  }

  @override
  void dispose() {
    _session.removeListener(_onSessionChanged);
    _promptController.dispose();
    _scrollController.dispose();
    super.dispose();
  }

  Future<void> _sendPrompt([String? seededPrompt]) async {
    final prompt = (seededPrompt ?? _promptController.text).trim();
    if (prompt.isEmpty || _session.isSending) return;

    _promptController.clear();
    await _session.send(
      screen: widget.screen,
      prompt: prompt,
      uiDraft: widget.contextBuilder(),
      activeEntity: widget.activeEntityBuilder?.call(),
    );
  }

  void _scrollToBottom() {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!_scrollController.hasClients) return;
      final reduceMotion =
          MediaQuery.maybeOf(context)?.disableAnimations ?? false;
      final target = _scrollController.position.maxScrollExtent + 120;
      if (reduceMotion) {
        _scrollController.jumpTo(target);
      } else {
        _scrollController.animateTo(
          target,
          duration: const Duration(milliseconds: 220),
          curve: Curves.easeOutCubic,
        );
      }
    });
  }

  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;
    final surface = colorScheme.surface;
    final muted = colorScheme.onSurfaceVariant;
    final messages = _session.messages;

    return SafeArea(
      child: Padding(
        padding: const EdgeInsets.fromLTRB(12, 12, 12, 8),
        child: Material(
          color: Colors.transparent,
          child: Container(
            decoration: BoxDecoration(
              color: colorScheme.surfaceContainerLowest,
              borderRadius: BorderRadius.circular(24),
              border: Border.all(color: colorScheme.outlineVariant),
              boxShadow: [
                BoxShadow(
                  color: Colors.black.withValues(alpha: 0.10),
                  blurRadius: 24,
                  offset: const Offset(0, 12),
                ),
              ],
            ),
            child: Column(
              children: [
                Padding(
                  padding: const EdgeInsets.fromLTRB(18, 12, 8, 10),
                  child: Row(
                    children: [
                      Semantics(
                        label: 'HalalTrack read-only AI assistant',
                        child: Container(
                          width: 44,
                          height: 44,
                          decoration: BoxDecoration(
                            color: widget.accentColor,
                            borderRadius: BorderRadius.circular(14),
                          ),
                          child: const Icon(
                            Icons.auto_awesome_rounded,
                            color: Colors.white,
                          ),
                        ),
                      ),
                      const SizedBox(width: 12),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              widget.title,
                              style: Theme.of(context).textTheme.titleLarge,
                            ),
                            const SizedBox(height: 2),
                            Text(
                              _screenLabel(widget.screen),
                              style: Theme.of(context)
                                  .textTheme
                                  .bodySmall
                                  ?.copyWith(
                                    color: muted,
                                    fontWeight: FontWeight.w600,
                                  ),
                            ),
                          ],
                        ),
                      ),
                      Tooltip(
                        message: 'Start a new chat',
                        child: IconButton(
                          onPressed: () => _confirmNewChat(context),
                          icon: const Icon(Icons.add_comment_outlined),
                        ),
                      ),
                      if (widget.showCloseButton)
                        Tooltip(
                          message: 'Close assistant',
                          child: IconButton(
                            onPressed: () => Navigator.of(context).pop(),
                            icon: const Icon(Icons.close_rounded),
                          ),
                        ),
                    ],
                  ),
                ),
                Container(
                  margin: const EdgeInsets.symmetric(horizontal: 18),
                  padding: const EdgeInsets.all(12),
                  decoration: BoxDecoration(
                    color: widget.accentColor.withValues(alpha: 0.07),
                    borderRadius: BorderRadius.circular(16),
                    border: Border.all(
                      color: widget.accentColor.withValues(alpha: 0.18),
                    ),
                  ),
                  child: Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Icon(Icons.visibility_outlined,
                          size: 19, color: widget.accentColor),
                      const SizedBox(width: 10),
                      Expanded(
                        child: Text(
                          _session.disclaimer,
                          style:
                              Theme.of(context).textTheme.bodySmall?.copyWith(
                                    color: muted,
                                    height: 1.35,
                                  ),
                        ),
                      ),
                    ],
                  ),
                ),
                const SizedBox(height: 8),
                Expanded(
                  child: Semantics(
                    label: 'Assistant conversation',
                    child: ListView.builder(
                      controller: _scrollController,
                      padding: const EdgeInsets.fromLTRB(18, 8, 18, 14),
                      itemCount: messages.length + (_session.isSending ? 1 : 0),
                      itemBuilder: (context, index) {
                        if (_session.isSending && index == messages.length) {
                          return _TypingIndicator(
                              accentColor: widget.accentColor);
                        }

                        return _MessageBubble(
                          message: messages[index],
                          accentColor: widget.accentColor,
                          surface: surface,
                          onCopy: () => _copyMessage(messages[index].content),
                        );
                      },
                    ),
                  ),
                ),
                if (_session.errorMessage != null)
                  Container(
                    margin: const EdgeInsets.fromLTRB(18, 0, 18, 8),
                    padding: const EdgeInsets.all(12),
                    decoration: BoxDecoration(
                      color: colorScheme.errorContainer,
                      borderRadius: BorderRadius.circular(14),
                    ),
                    child: Row(
                      children: [
                        Icon(Icons.error_outline, color: colorScheme.error),
                        const SizedBox(width: 10),
                        Expanded(
                          child: Text(
                            _session.errorMessage!,
                            style:
                                TextStyle(color: colorScheme.onErrorContainer),
                          ),
                        ),
                        TextButton(
                          onPressed: _session.retry,
                          child: const Text('Retry'),
                        ),
                      ],
                    ),
                  ),
                if (_session.suggestions.isNotEmpty)
                  SizedBox(
                    height: 48,
                    child: ListView.separated(
                      padding: const EdgeInsets.symmetric(horizontal: 18),
                      scrollDirection: Axis.horizontal,
                      itemBuilder: (context, index) {
                        final suggestion = _session.suggestions[index];
                        return ActionChip(
                          tooltip: suggestion,
                          label: Text(suggestion),
                          labelStyle: TextStyle(
                            color: widget.accentColor,
                            fontWeight: FontWeight.w600,
                          ),
                          backgroundColor:
                              widget.accentColor.withValues(alpha: 0.07),
                          side: BorderSide(
                            color: widget.accentColor.withValues(alpha: 0.18),
                          ),
                          onPressed: _session.isSending
                              ? null
                              : () => _sendPrompt(suggestion),
                        );
                      },
                      separatorBuilder: (_, __) => const SizedBox(width: 8),
                      itemCount: _session.suggestions.length,
                    ),
                  ),
                Padding(
                  padding: const EdgeInsets.fromLTRB(16, 10, 16, 16),
                  child: Row(
                    crossAxisAlignment: CrossAxisAlignment.end,
                    children: [
                      Expanded(
                        child: TextField(
                          controller: _promptController,
                          minLines: 1,
                          maxLines: 4,
                          textInputAction: TextInputAction.send,
                          onSubmitted: (_) => _sendPrompt(),
                          decoration: const InputDecoration(
                            labelText: 'Ask the assistant',
                            hintText:
                                'Ask about any authorized workspace data...',
                          ),
                        ),
                      ),
                      const SizedBox(width: 10),
                      if (_session.isSending)
                        Tooltip(
                          message: 'Cancel response',
                          child: IconButton.filledTonal(
                            onPressed: _session.cancel,
                            icon: const Icon(Icons.stop_rounded),
                          ),
                        )
                      else
                        Tooltip(
                          message: 'Send message',
                          child: IconButton.filled(
                            style: IconButton.styleFrom(
                              backgroundColor: widget.accentColor,
                              foregroundColor: Colors.white,
                            ),
                            onPressed: _sendPrompt,
                            icon: const Icon(Icons.send_rounded),
                          ),
                        ),
                    ],
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  Future<void> _confirmNewChat(BuildContext context) async {
    if (_session.messages.length <= 1) {
      _session.newChat(widget.screen);
      return;
    }

    final confirmed = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: const Text('Start a new chat?'),
        content: const Text(
          'This clears the current in-memory conversation. Stored operational data is not changed.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(dialogContext, false),
            child: const Text('Keep chat'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(dialogContext, true),
            child: const Text('New chat'),
          ),
        ],
      ),
    );

    if (confirmed == true) {
      _session.newChat(widget.screen);
    }
  }

  Future<void> _copyMessage(String content) async {
    await Clipboard.setData(ClipboardData(text: content));
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      const SnackBar(content: Text('Assistant response copied.')),
    );
  }

  String _screenLabel(String screen) {
    const labels = <String, String>{
      'processor.create_batch': 'Current focus: batch creation',
      'processor.inventory': 'Current focus: batch inventory',
      'processor.reports': 'Current focus: reports and manifests',
      'processor.batch_detail': 'Current focus: batch detail',
      'logistics.routes': 'Current focus: assigned routes',
      'logistics.checkpoint_scanner': 'Current focus: checkpoint capture',
      'logistics.incidents': 'Current focus: incident reporting',
      'logistics.route_detail': 'Current focus: route detail',
      'retailer.incoming': 'Current focus: incoming shipments',
      'retailer.receive_inspect': 'Current focus: receiving and inspection',
      'retailer.inventory': 'Current focus: delivered inventory',
      'retailer.reports': 'Current focus: retail reports',
    };
    return labels[screen] ?? 'Current focus: operational support';
  }
}

class _MessageBubble extends StatelessWidget {
  const _MessageBubble({
    required this.message,
    required this.accentColor,
    required this.surface,
    required this.onCopy,
  });

  final AssistantMessage message;
  final Color accentColor;
  final Color surface;
  final VoidCallback onCopy;

  @override
  Widget build(BuildContext context) {
    final isAssistant = message.role == 'assistant';
    return Semantics(
      label: isAssistant ? 'Assistant message' : 'Your message',
      child: Align(
        alignment: isAssistant ? Alignment.centerLeft : Alignment.centerRight,
        child: Container(
          constraints: const BoxConstraints(maxWidth: 340),
          margin: const EdgeInsets.only(bottom: 12),
          padding: const EdgeInsets.fromLTRB(15, 12, 10, 10),
          decoration: BoxDecoration(
            color: isAssistant ? surface : accentColor,
            borderRadius: BorderRadius.circular(18),
            border: isAssistant
                ? Border.all(
                    color: Theme.of(context).colorScheme.outlineVariant)
                : null,
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              SelectableText(
                message.content,
                style: TextStyle(
                  height: 1.45,
                  color: isAssistant
                      ? Theme.of(context).colorScheme.onSurface
                      : Colors.white,
                  fontSize: 14,
                ),
              ),
              if (message.sources.isNotEmpty) ...[
                const SizedBox(height: 10),
                Wrap(
                  spacing: 6,
                  runSpacing: 6,
                  children: message.sources
                      .map(
                        (source) => Chip(
                          visualDensity: VisualDensity.compact,
                          avatar: const Icon(Icons.storage_outlined, size: 14),
                          label: Text(source.label),
                        ),
                      )
                      .toList(growable: false),
                ),
              ],
              if (message.refreshedAt != null) ...[
                const SizedBox(height: 8),
                Text(
                  'Data refreshed ${MaterialLocalizations.of(context).formatTimeOfDay(
                    TimeOfDay.fromDateTime(message.refreshedAt!.toLocal()),
                  )}',
                  style: Theme.of(context).textTheme.bodySmall?.copyWith(
                        color: Theme.of(context).colorScheme.onSurfaceVariant,
                      ),
                ),
              ],
              if (isAssistant)
                Align(
                  alignment: Alignment.centerRight,
                  child: Tooltip(
                    message: 'Copy response',
                    child: IconButton(
                      visualDensity: VisualDensity.compact,
                      onPressed: onCopy,
                      icon: const Icon(Icons.copy_rounded, size: 18),
                    ),
                  ),
                ),
            ],
          ),
        ),
      ),
    );
  }
}

class _TypingIndicator extends StatefulWidget {
  const _TypingIndicator({required this.accentColor});

  final Color accentColor;

  @override
  State<_TypingIndicator> createState() => _TypingIndicatorState();
}

class _TypingIndicatorState extends State<_TypingIndicator>
    with SingleTickerProviderStateMixin {
  late final AnimationController _controller;

  @override
  void initState() {
    super.initState();
    _controller = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 900),
    );
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (MediaQuery.disableAnimationsOf(context)) {
      _controller.stop();
      _controller.value = 0.5;
    } else if (!_controller.isAnimating) {
      _controller.repeat();
    }
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return Semantics(
      liveRegion: true,
      label: 'Assistant is preparing a response',
      child: Align(
        alignment: Alignment.centerLeft,
        child: Container(
          margin: const EdgeInsets.only(bottom: 12),
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
          decoration: BoxDecoration(
            color: Theme.of(context).colorScheme.surface,
            borderRadius: BorderRadius.circular(18),
          ),
          child: AnimatedBuilder(
            animation: _controller,
            builder: (context, _) => Row(
              mainAxisSize: MainAxisSize.min,
              children: List.generate(3, (index) {
                final phase = (_controller.value * 3 - index).abs();
                final opacity = (1 - phase.clamp(0.0, 0.65)).clamp(0.35, 1.0);
                return Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 3),
                  child: CircleAvatar(
                    radius: 4,
                    backgroundColor:
                        widget.accentColor.withValues(alpha: opacity),
                  ),
                );
              }),
            ),
          ),
        ),
      ),
    );
  }
}
