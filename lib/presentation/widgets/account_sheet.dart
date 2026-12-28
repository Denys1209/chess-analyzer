import 'package:flutter/material.dart';

import '../theme/app_palette.dart';

/// Opens a clean modal bottom sheet allowing the user to switch their
/// connected Chess.com username.
///
/// Returns the newly entered trimmed username, or `null` if dismissed.
Future<String?> showAccountSheet(
  BuildContext context, {
  required String currentUsername,
}) {
  final palette = AppPalette.of(context);
  return showModalBottomSheet<String>(
    context: context,
    isScrollControlled: true,
    backgroundColor: palette.surface,
    barrierColor: Colors.black54,
    shape: const RoundedRectangleBorder(
      borderRadius: BorderRadius.vertical(top: Radius.circular(20)),
    ),
    builder: (_) => _AccountSheet(currentUsername: currentUsername),
  );
}

class _AccountSheet extends StatefulWidget {
  const _AccountSheet({required this.currentUsername});

  final String currentUsername;

  @override
  State<_AccountSheet> createState() => _AccountSheetState();
}

class _AccountSheetState extends State<_AccountSheet> {
  late final TextEditingController _controller;

  @override
  void initState() {
    super.initState();
    _controller = TextEditingController();
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  void _submit() {
    final trimmed = _controller.text.trim();
    if (trimmed.isEmpty) return;
    Navigator.of(context).pop(trimmed);
  }

  @override
  Widget build(BuildContext context) {
    final palette = AppPalette.of(context);
    final bottomInset = MediaQuery.of(context).viewInsets.bottom;
    final hasCurrent = widget.currentUsername.trim().isNotEmpty;
    final canSubmit = _controller.text.trim().isNotEmpty;

    return SafeArea(
      child: Padding(
        padding: EdgeInsets.fromLTRB(20, 12, 20, 20 + bottomInset),
        child: SingleChildScrollView(
          child: Column(
            key: const Key('account_sheet'),
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Center(
                child: Container(
                  width: 36,
                  height: 4,
                  decoration: BoxDecoration(
                    color: palette.border,
                    borderRadius: BorderRadius.circular(999),
                  ),
                ),
              ),
              const SizedBox(height: 16),
              Text(
                'Chess.com Account',
                style: TextStyle(
                  fontSize: 18,
                  fontWeight: FontWeight.w700,
                  color: palette.textPrimary,
                ),
              ),
              if (hasCurrent) ...[
                const SizedBox(height: 4),
                Text(
                  'Connected: ${widget.currentUsername.trim()}',
                  style: TextStyle(
                    fontSize: 13,
                    fontWeight: FontWeight.w500,
                    color: palette.textMuted,
                  ),
                ),
              ],
              const SizedBox(height: 16),
              ConstrainedBox(
                constraints: const BoxConstraints(minHeight: 48),
                child: TextField(
                  key: const Key('account_sheet_username_input'),
                  controller: _controller,
                  autofocus: true,
                  textInputAction: TextInputAction.done,
                  autocorrect: false,
                  enableSuggestions: false,
                  onChanged: (_) => setState(() {}),
                  onSubmitted: (_) => _submit(),
                  decoration: InputDecoration(
                    filled: true,
                    fillColor: palette.surfaceDeep,
                    labelText: 'Switch Chess.com Username',
                    hintText: 'e.g. hikaru',
                    prefixIcon: const Icon(
                      Icons.person_outline_rounded,
                      size: 20,
                    ),
                    contentPadding: const EdgeInsets.symmetric(
                      horizontal: 14,
                      vertical: 14,
                    ),
                  ),
                ),
              ),
              const SizedBox(height: 16),
              SizedBox(
                width: double.infinity,
                height: 48,
                child: FilledButton(
                  key: const Key('account_sheet_switch_button'),
                  onPressed: canSubmit ? _submit : null,
                  style: FilledButton.styleFrom(
                    backgroundColor: palette.emerald,
                    foregroundColor: const Color(0xFF022C22),
                    disabledBackgroundColor: palette.border,
                    disabledForegroundColor: palette.disabled,
                    minimumSize: const Size(double.infinity, 48),
                  ),
                  child: const Text(
                    'Switch',
                    style: TextStyle(
                      fontSize: 14,
                      fontWeight: FontWeight.w700,
                    ),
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
