import 'package:material_ui/material_ui.dart';

import '../chat/pending_action.dart';

/// Shown above the composer while a reply waits for tool approval.
class ToolApprovalPanel extends StatelessWidget {
  const ToolApprovalPanel({
    super.key,
    required this.action,
    required this.agentName,
    required this.busy,
    required this.onDecide,
  });

  final PendingAction action;
  final String agentName;

  /// A decision is being sent; buttons are disabled.
  final bool busy;
  final void Function({required bool approve, bool always}) onDecide;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final n = action.tools.length;
    return _PanelFrame(
      icon: Icons.shield_outlined,
      title: n == 1
          ? '$agentName wants to use a tool'
          : '$agentName wants to use $n tools',
      busy: busy,
      children: [
        for (final t in action.tools) _ToolRequest(tool: t),
        const SizedBox(height: 4),
        Row(
          children: [
            if (action.canAllowAlways)
              Flexible(
                child: TextButton(
                  onPressed: busy
                      ? null
                      : () => onDecide(approve: true, always: true),
                  child: const Text(
                    'Always allow in this chat',
                    overflow: TextOverflow.ellipsis,
                  ),
                ),
              ),
            const Spacer(),
            if (action.canReject)
              OutlinedButton(
                onPressed: busy ? null : () => onDecide(approve: false),
                style: OutlinedButton.styleFrom(foregroundColor: scheme.error),
                child: const Text('Deny'),
              ),
            const SizedBox(width: 8),
            if (action.canApprove)
              FilledButton(
                onPressed: busy ? null : () => onDecide(approve: true),
                child: const Text('Approve'),
              ),
          ],
        ),
      ],
    );
  }
}

class _ToolRequest extends StatefulWidget {
  const _ToolRequest({required this.tool});
  final ToolApprovalRequest tool;

  @override
  State<_ToolRequest> createState() => _ToolRequestState();
}

class _ToolRequestState extends State<_ToolRequest> {
  bool _open = false;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final t = widget.tool;
    final hasArgs = t.arguments.isNotEmpty && t.arguments != '{}';
    return Padding(
      padding: const EdgeInsets.only(bottom: 6),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          InkWell(
            borderRadius: BorderRadius.circular(8),
            onTap: hasArgs ? () => setState(() => _open = !_open) : null,
            child: ConstrainedBox(
              constraints: const BoxConstraints(minHeight: 40),
              child: Row(
                children: [
                  Expanded(
                    child: Text(
                      t.displayName,
                      style: const TextStyle(
                        fontSize: 14,
                        fontFamily: 'monospace',
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  ),
                  if (hasArgs)
                    Text(
                      _open ? 'Hide details' : 'Details',
                      style: TextStyle(fontSize: 13, color: scheme.primary),
                    ),
                ],
              ),
            ),
          ),
          if (t.description != null && t.description!.isNotEmpty)
            Text(
              t.description!,
              style: TextStyle(fontSize: 13, color: scheme.onSurfaceVariant),
            ),
          if (_open)
            Container(
              margin: const EdgeInsets.only(top: 6),
              padding: const EdgeInsets.all(10),
              constraints: const BoxConstraints(maxHeight: 220),
              decoration: BoxDecoration(
                color: scheme.surfaceContainerHigh,
                borderRadius: BorderRadius.circular(10),
              ),
              child: SingleChildScrollView(
                child: SelectableText(
                  t.arguments,
                  style: const TextStyle(fontSize: 12, fontFamily: 'monospace'),
                ),
              ),
            ),
        ],
      ),
    );
  }
}

/// Shown above the composer while the agent waits for an answer. Options
/// answer in one tap; a free answer is typed in the composer.
class QuestionPanel extends StatefulWidget {
  const QuestionPanel({
    super.key,
    required this.question,
    required this.busy,
    required this.onAnswer,
    this.step,
    this.steps,
  });

  final AgentQuestion question;
  final bool busy;
  final void Function(String answer) onAnswer;

  /// Position in a batch of questions, 1-based.
  final int? step;
  final int? steps;

  @override
  State<QuestionPanel> createState() => _QuestionPanelState();
}

class _QuestionPanelState extends State<QuestionPanel> {
  final Set<String> _picked = {};

  @override
  void didUpdateWidget(QuestionPanel old) {
    super.didUpdateWidget(old);
    if (!identical(old.question, widget.question)) _picked.clear();
  }

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final q = widget.question;
    final multi = q.multiSelect;
    final counter = (widget.steps ?? 1) > 1
        ? ' · ${widget.step} of ${widget.steps}'
        : '';
    return _PanelFrame(
      icon: Icons.help_outline,
      title: '${q.header ?? 'Question'}$counter',
      busy: widget.busy,
      children: [
        Text(q.question, style: const TextStyle(fontSize: 15)),
        if (q.description != null && q.description!.isNotEmpty) ...[
          const SizedBox(height: 4),
          Text(
            q.description!,
            style: TextStyle(fontSize: 13, color: scheme.onSurfaceVariant),
          ),
        ],
        if (q.options.isNotEmpty) ...[
          const SizedBox(height: 10),
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [
              for (final o in q.options)
                multi
                    ? FilterChip(
                        label: Text(o.label),
                        selected: _picked.contains(o.value),
                        onSelected: widget.busy
                            ? null
                            : (on) => setState(
                                () => on
                                    ? _picked.add(o.value)
                                    : _picked.remove(o.value),
                              ),
                      )
                    : ActionChip(
                        label: Text(o.label),
                        onPressed: widget.busy
                            ? null
                            : () => widget.onAnswer(o.value),
                      ),
            ],
          ),
          if (multi)
            Align(
              alignment: Alignment.centerRight,
              child: FilledButton(
                onPressed: widget.busy || _picked.isEmpty
                    ? null
                    : () => widget.onAnswer(
                        [
                          for (final o in q.options)
                            if (_picked.contains(o.value)) o.value,
                        ].join(', '),
                      ),
                child: const Text('Send'),
              ),
            ),
        ],
        const SizedBox(height: 6),
        Text(
          q.options.isEmpty
              ? 'Type your answer below.'
              : 'Or type your own answer below.',
          style: TextStyle(fontSize: 12, color: scheme.onSurfaceVariant),
        ),
      ],
    );
  }
}

class _PanelFrame extends StatelessWidget {
  const _PanelFrame({
    required this.icon,
    required this.title,
    required this.busy,
    required this.children,
  });

  final IconData icon;
  final String title;
  final bool busy;
  final List<Widget> children;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Container(
      width: double.infinity,
      decoration: BoxDecoration(
        color: scheme.surfaceContainer,
        border: Border(top: BorderSide(color: scheme.outlineVariant)),
      ),
      padding: const EdgeInsets.fromLTRB(16, 12, 16, 8),
      child: ConstrainedBox(
        // Keep the chat visible on small phones; long requests scroll.
        constraints: BoxConstraints(
          maxHeight: MediaQuery.sizeOf(context).height * 0.45,
        ),
        child: SingleChildScrollView(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            mainAxisSize: MainAxisSize.min,
            children: [
              Row(
                children: [
                  Icon(icon, size: 18, color: scheme.primary),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Text(
                      title,
                      style: TextStyle(
                        fontSize: 13,
                        fontWeight: FontWeight.w600,
                        color: scheme.primary,
                      ),
                    ),
                  ),
                  if (busy)
                    const SizedBox.square(
                      dimension: 16,
                      child: CircularProgressIndicator(strokeWidth: 2),
                    ),
                ],
              ),
              const SizedBox(height: 8),
              ...children,
            ],
          ),
        ),
      ),
    );
  }
}
