import 'package:flutter/material.dart';

/// Show a SnackBar via the nearest [ScaffoldMessenger]. Internally guards on
/// [BuildContext.mounted] so callers don't need to repeat the check before
/// every show.
void notify(BuildContext context, String message) {
  if (!context.mounted) return;
  ScaffoldMessenger.of(context).showSnackBar(
    SnackBar(content: Text(message)),
  );
}
