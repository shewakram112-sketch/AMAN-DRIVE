import 'package:flutter/material.dart';

class RideFeedback extends StatelessWidget {
  const RideFeedback(
    this.message, {
    super.key,
    this.retry,
    this.loading = false,
  });
  final String message;
  final VoidCallback? retry;
  final bool loading;

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    return Semantics(
      liveRegion: true,
      child: Card(
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
          child: Row(
            children: [
              if (loading)
                const SizedBox.square(
                  dimension: 22,
                  child: CircularProgressIndicator(strokeWidth: 2.4),
                )
              else
                Icon(
                  retry == null
                      ? Icons.route_outlined
                      : Icons.cloud_off_outlined,
                  color: retry == null ? colors.primary : colors.error,
                ),
              const SizedBox(width: 12),
              Expanded(child: Text(message)),
              if (retry != null)
                IconButton(
                  tooltip: 'Try again',
                  onPressed: retry,
                  icon: const Icon(Icons.refresh_rounded),
                ),
            ],
          ),
        ),
      ),
    );
  }
}
