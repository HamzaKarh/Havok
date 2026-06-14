import 'package:flutter/material.dart';
import 'package:flutter_markdown/flutter_markdown.dart';
import 'package:url_launcher/url_launcher.dart';
import '../main.dart';

class MarkdownMessageBody extends StatelessWidget {
  final String message;
  final bool compact;
  final bool isNotice;

  const MarkdownMessageBody({
    super.key,
    required this.message,
    this.compact = false,
    this.isNotice = false,
  });

  @override
  Widget build(BuildContext context) {
    final fontSize = compact ? 13.0 : 14.0;
    final textColor = isNotice ? AppColors.textSecondary : AppColors.textPrimary;

    // Preserve whitespace: convert tabs to spaces and ensure single
    // newlines render as Markdown line breaks (two trailing spaces).
    final processed = message
        .replaceAll('\t', '\u00A0\u00A0\u00A0\u00A0')
        .replaceAll('\r\n', '\n')
        .replaceAllMapped(
          RegExp(r'(?<!\n)\n(?!\n)'),
          (m) => '  \n',
        );

    return MarkdownBody(
      data: processed,
      selectable: false,
      onTapLink: (text, href, title) {
        if (href != null) {
          launchUrl(Uri.parse(href));
        }
      },
      styleSheet: MarkdownStyleSheet(
        p: TextStyle(
          color: textColor,
          fontSize: fontSize,
          height: 1.4,
        ),
        code: TextStyle(
          color: textColor,
          backgroundColor: AppColors.inputField,
          fontFamily: 'monospace',
          fontSize: fontSize - 1,
        ),
        codeblockDecoration: BoxDecoration(
          color: AppColors.surfaceDark,
          borderRadius: BorderRadius.circular(6),
        ),
        codeblockPadding: const EdgeInsets.all(12),
        blockquoteDecoration: BoxDecoration(
          border: Border(
            left: BorderSide(
              color: Colors.grey.shade600,
              width: 3,
            ),
          ),
        ),
        blockquotePadding: const EdgeInsets.only(left: 12, top: 4, bottom: 4),
        a: const TextStyle(
          color: Color(0xFF5B9BD5),
          decoration: TextDecoration.underline,
        ),
        h1: const TextStyle(
          color: Colors.white,
          fontWeight: FontWeight.bold,
          fontSize: 24,
        ),
        h2: const TextStyle(
          color: Colors.white,
          fontWeight: FontWeight.bold,
          fontSize: 20,
        ),
        h3: const TextStyle(
          color: Colors.white,
          fontWeight: FontWeight.bold,
          fontSize: 17,
        ),
        listBullet: TextStyle(
          color: textColor,
          fontSize: fontSize,
        ),
        tableHead: TextStyle(color: textColor),
        tableBody: TextStyle(color: textColor),
      ),
    );
  }
}
