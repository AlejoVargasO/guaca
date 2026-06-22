import 'package:flutter/material.dart';

/// Estado de error amable y en español, compartido por las pantallas que cargan
/// datos (Dashboard, Presupuesto, …). Tono calmado, sin volcar la excepción
/// técnica al usuario.
class FriendlyErrorView extends StatelessWidget {
  final String title;
  final String message;

  const FriendlyErrorView({
    super.key,
    this.title = 'No pudimos cargar tu información.',
    this.message = 'Vuelve a abrir la app o inténtalo de nuevo en un momento.',
  });

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(32),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(Icons.cloud_off_outlined,
                size: 56, color: theme.colorScheme.onSurfaceVariant),
            const SizedBox(height: 16),
            Text(title,
                style: theme.textTheme.titleMedium, textAlign: TextAlign.center),
            const SizedBox(height: 8),
            Text(
              message,
              style: theme.textTheme.bodyMedium
                  ?.copyWith(color: theme.colorScheme.onSurfaceVariant),
              textAlign: TextAlign.center,
            ),
          ],
        ),
      ),
    );
  }
}
