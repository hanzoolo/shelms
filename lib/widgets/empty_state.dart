import 'package:flutter/material.dart';

import 'glass.dart';

/// Shown instead of an empty list, with the obvious next step (SPEC §6).
class EmptyState extends StatelessWidget {
  const EmptyState({
    super.key,
    required this.icon,
    required this.title,
    this.message,
    this.actionLabel,
    this.onAction,
  });

  final IconData icon;
  final String title;
  final String? message;
  final String? actionLabel;
  final VoidCallback? onAction;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Center(
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 32, vertical: 24),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            GlassPanel(
              radius: 30,
              child: SizedBox(
                width: 84,
                height: 84,
                child: Icon(icon, size: 40, color: theme.colorScheme.primary),
              ),
            ),
            const SizedBox(height: 20),
            Text(
              title,
              style: theme.textTheme.titleLarge,
              textAlign: TextAlign.center,
            ),
            if (message != null) ...[
              const SizedBox(height: 6),
              Text(
                message!,
                style: theme.textTheme.bodyMedium?.copyWith(
                  color: theme.colorScheme.onSurfaceVariant,
                ),
                textAlign: TextAlign.center,
              ),
            ],
            if (actionLabel != null && onAction != null) ...[
              const SizedBox(height: 24),
              FilledButton.icon(
                onPressed: onAction,
                icon: const Icon(Icons.add_rounded),
                label: Text(actionLabel!),
              ),
            ],
          ],
        ),
      ),
    );
  }
}

/// An empty screen that still scrolls with its large title on top, so the
/// title looks the same whether or not the list has items.
class EmptyList extends StatelessWidget {
  const EmptyList({
    super.key,
    required this.scroll,
    required this.padding,
    required this.header,
    required this.child,
  });
  final ScrollController scroll;
  final EdgeInsets padding;
  final Widget header;
  final Widget child;

  @override
  Widget build(BuildContext context) => ListView(
    controller: scroll,
    padding: padding,
    children: [header, const SizedBox(height: 48), child],
  );
}
