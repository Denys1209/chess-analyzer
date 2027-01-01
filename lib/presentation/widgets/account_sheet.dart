import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../domain/coach/piper_voice_manager.dart';
import '../providers/voice_coach_provider.dart';
import '../theme/app_palette.dart';

/// Opens a clean modal bottom sheet allowing the user to switch their
/// connected Chess.com username and configure the offline Voice Coach.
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

class _AccountSheet extends ConsumerStatefulWidget {
  const _AccountSheet({required this.currentUsername});

  final String currentUsername;

  @override
  ConsumerState<_AccountSheet> createState() => _AccountSheetState();
}

class _AccountSheetState extends ConsumerState<_AccountSheet> {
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
    final voiceState = ref.watch(voiceCoachProvider);
    final voiceController = ref.read(voiceCoachProvider.notifier);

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
              const SizedBox(height: 20),
              Divider(height: 1, color: palette.border),
              const SizedBox(height: 16),
              _VoiceCoachSettingsSection(
                state: voiceState,
                onDownload: () => unawaited(voiceController.downloadVoice()),
                onCancelDownload: voiceController.cancelDownload,
                onDelete: () => unawaited(voiceController.deleteVoice()),
                onToggleAutoSpeak: voiceController.toggleAutoSpeak,
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _VoiceCoachSettingsSection extends StatelessWidget {
  const _VoiceCoachSettingsSection({
    required this.state,
    required this.onDownload,
    required this.onCancelDownload,
    required this.onDelete,
    required this.onToggleAutoSpeak,
  });

  final VoiceCoachState state;
  final VoidCallback onDownload;
  final VoidCallback onCancelDownload;
  final VoidCallback onDelete;
  final VoidCallback onToggleAutoSpeak;

  @override
  Widget build(BuildContext context) {
    final palette = AppPalette.of(context);
    final pct = (state.downloadProgress * 100).round().clamp(0, 100);

    return Column(
      key: const Key('account_sheet_voice_coach_section'),
      crossAxisAlignment: CrossAxisAlignment.start,
      mainAxisSize: MainAxisSize.min,
      children: [
        Row(
          children: [
            Icon(
              Icons.record_voice_over_rounded,
              size: 18,
              color: palette.emeraldLight,
            ),
            const SizedBox(width: 8),
            Text(
              'Voice Coach',
              style: TextStyle(
                fontSize: 16,
                fontWeight: FontWeight.w700,
                color: palette.textPrimary,
              ),
            ),
          ],
        ),
        const SizedBox(height: 10),
        Container(
          width: double.infinity,
          padding: const EdgeInsets.all(12),
          decoration: BoxDecoration(
            color: palette.surfaceDeep,
            borderRadius: BorderRadius.circular(12),
            border: Border.all(color: palette.border),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          PiperVoiceManager.voiceDisplayName,
                          style: TextStyle(
                            fontSize: 13.5,
                            fontWeight: FontWeight.w700,
                            color: palette.textPrimary,
                          ),
                        ),
                        const SizedBox(height: 2),
                        Text(
                          PiperVoiceManager.voiceId,
                          style: TextStyle(
                            fontSize: 11.5,
                            color: palette.textMuted,
                          ),
                        ),
                      ],
                    ),
                  ),
                  if (state.isInstalled)
                    Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Container(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 8,
                            vertical: 4,
                          ),
                          decoration: BoxDecoration(
                            color: palette.emeraldDarkBg.withValues(alpha: 0.6),
                            borderRadius: BorderRadius.circular(999),
                            border: Border.all(
                              color: palette.emerald.withValues(alpha: 0.5),
                            ),
                          ),
                          child: Text(
                            'Ready',
                            style: TextStyle(
                              fontSize: 11.5,
                              fontWeight: FontWeight.w700,
                              color: palette.emeraldText,
                            ),
                          ),
                        ),
                        const SizedBox(width: 6),
                        TextButton(
                          key: const Key('voice_remove_button'),
                          onPressed: onDelete,
                          style: TextButton.styleFrom(
                            foregroundColor: palette.errorText,
                            minimumSize: const Size(44, 44),
                            padding: const EdgeInsets.symmetric(horizontal: 8),
                          ),
                          child: const Text(
                            'Remove',
                            style: TextStyle(
                              fontSize: 12.5,
                              fontWeight: FontWeight.w600,
                            ),
                          ),
                        ),
                      ],
                    )
                  else if (state.isBusyDownload)
                    TextButton(
                      key: const Key('voice_cancel_download_button'),
                      onPressed: onCancelDownload,
                      style: TextButton.styleFrom(
                        foregroundColor: palette.textSecondary,
                        minimumSize: const Size(44, 44),
                        padding: const EdgeInsets.symmetric(horizontal: 8),
                      ),
                      child: const Text(
                        'Cancel',
                        style: TextStyle(
                          fontSize: 12.5,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                    )
                  else
                    FilledButton.tonal(
                      key: const Key('voice_download_button'),
                      onPressed: onDownload,
                      style: FilledButton.styleFrom(
                        backgroundColor: palette.emerald.withValues(alpha: 0.18),
                        foregroundColor: palette.emeraldLight,
                        minimumSize: const Size(44, 40),
                        padding: const EdgeInsets.symmetric(horizontal: 12),
                      ),
                      child: const Text(
                        'Download (~83 MB)',
                        style: TextStyle(
                          fontSize: 12,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                    ),
                ],
              ),
              if (state.isBusyDownload) ...[
                const SizedBox(height: 10),
                ClipRRect(
                  borderRadius: BorderRadius.circular(999),
                  child: LinearProgressIndicator(
                    value: state.status == VoiceCoachStatus.extracting
                        ? null
                        : state.downloadProgress,
                    minHeight: 6,
                    backgroundColor: palette.border,
                    valueColor: AlwaysStoppedAnimation<Color>(palette.emerald),
                  ),
                ),
                const SizedBox(height: 6),
                Text(
                  state.status == VoiceCoachStatus.extracting
                      ? 'Extracting offline voice model...'
                      : 'Downloading voice pack... $pct%',
                  style: TextStyle(
                    fontSize: 11.5,
                    color: palette.textMuted,
                  ),
                ),
              ],
              if (state.status == VoiceCoachStatus.error &&
                  state.errorMessage != null) ...[
                const SizedBox(height: 8),
                Text(
                  state.errorMessage!,
                  style: TextStyle(
                    fontSize: 12,
                    color: palette.errorText,
                  ),
                ),
              ],
            ],
          ),
        ),
        const SizedBox(height: 8),
        SwitchListTile.adaptive(
          key: const Key('voice_auto_speak_switch'),
          contentPadding: EdgeInsets.zero,
          title: Text(
            'Auto-speak in Game Review',
            style: TextStyle(
              fontSize: 13.5,
              fontWeight: FontWeight.w600,
              color: palette.textPrimary,
            ),
          ),
          subtitle: Text(
            'Automatically read Coach explanations when stepping through moves.',
            style: TextStyle(
              fontSize: 12,
              color: palette.textMuted,
            ),
          ),
          value: state.autoSpeak,
          activeColor: palette.emerald,
          onChanged: (_) => onToggleAutoSpeak(),
        ),
      ],
    );
  }
}
