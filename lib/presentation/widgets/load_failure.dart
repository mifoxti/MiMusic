import 'package:flutter/material.dart';

import '../../core/l10n/app_localization.dart';
import '../../core/theme/app_theme.dart';

/// Inline recovery that keeps navigation available when a request fails.
class LoadFailure extends StatelessWidget {
  const LoadFailure({super.key, required this.onRetry, this.message});

  final VoidCallback onRetry;
  final String? message;

  @override
  Widget build(BuildContext context) {
    final palette = AppPaletteExtension.of(context).palette;
    return Padding(
      padding: const EdgeInsets.all(16),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Text(
            message ?? context.t('common.errorLoading'),
            textAlign: TextAlign.center,
            style: TextStyle(color: palette.textSecondary),
          ),
          const SizedBox(height: 8),
          TextButton.icon(
            onPressed: onRetry,
            icon: const Icon(Icons.refresh_rounded),
            label: Text(context.t('common.retry')),
          ),
        ],
      ),
    );
  }
}
