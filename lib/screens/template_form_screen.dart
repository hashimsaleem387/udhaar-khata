import 'package:flutter/material.dart';

import '../core/utils/safe_log.dart';

import '../core/theme/app_colors.dart';
import '../core/theme/app_spacing.dart';
import '../core/theme/app_text_styles.dart';
import '../data/template_repository.dart';
import '../models/message_language.dart';
import '../models/reminder_template.dart';
import '../services/reminder_messages.dart';
import '../services/settings_controller.dart';
import '../services/template_renderer.dart';
import '../widgets/confirm_dialog.dart';
import '../widgets/try_or_tell.dart';
import '../core/utils/save_problem.dart';

/// Add or edit one reminder template. Tap a {placeholder} chip to put it
/// where the cursor is; the preview below shows the message for a sample
/// customer as you type.
class TemplateFormScreen extends StatefulWidget {
  /// The template to edit, or null for a new one.
  final ReminderTemplate? template;

  const TemplateFormScreen({super.key, this.template});

  @override
  State<TemplateFormScreen> createState() => _TemplateFormScreenState();
}

class _TemplateFormScreenState extends State<TemplateFormScreen> {
  final _formKey = GlobalKey<FormState>();
  late final TextEditingController _name;
  late final TextEditingController _body;
  late MessageLanguage _language;
  late TemplateTone _tone;
  bool _saving = false;

  bool get _isEditing => widget.template != null;

  @override
  void initState() {
    super.initState();
    final ReminderTemplate? t = widget.template;
    _name = TextEditingController(text: t?.name);
    _body = TextEditingController(text: t?.body);
    _language = t?.language ?? MessageLanguage.romanUrdu;
    _tone = t?.tone ?? TemplateTone.friendly;
  }

  @override
  void dispose() {
    _name.dispose();
    _body.dispose();
    super.dispose();
  }

  /// Puts "{key}" where the cursor is (or at the end).
  void _insert(String key) {
    final String text = _body.text;
    final TextSelection sel = _body.selection;
    final int start = sel.isValid ? sel.start : text.length;
    final int end = sel.isValid ? sel.end : text.length;
    final String insert = '{$key}';
    _body.value = TextEditingValue(
      text: text.replaceRange(start, end, insert),
      selection: TextSelection.collapsed(offset: start + insert.length),
    );
    setState(() {});
  }

  Future<void> _save() async {
    if (_saving || !_formKey.currentState!.validate()) return;
    setState(() => _saving = true);
    final ReminderTemplate template = ReminderTemplate(
      id: widget.template?.id,
      name: _name.text.trim(),
      language: _language,
      tone: _tone,
      body: _body.text.trim(),
      isDefault: widget.template?.isDefault ?? false,
    );
    try {
      final TemplateRepository repo = TemplateRepository.instance;
      _isEditing
          ? await repo.updateTemplate(template)
          : await repo.addTemplate(template);
      if (mounted) Navigator.pop(context);
    } catch (error, stack) {
      logError('Could not save template', error, stack);
      if (!mounted) return;
      setState(() => _saving = false);
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(SnackBar(content: Text(saveProblem(error))));
    }
  }

  Future<void> _delete() async {
    final bool sure = await showConfirmDialog(
      context,
      title: 'Delete template?',
      message:
          'Reminders already made from it keep their text. This cannot be '
          'undone.',
      confirmText: 'Delete',
      isDanger: true,
    );
    if (!sure || !mounted) return;
    await tryOrTell(
      ScaffoldMessenger.of(context),
      () async {
        await TemplateRepository.instance.deleteTemplate(widget.template!.id!);
        if (mounted) Navigator.pop(context);
      },
      problem: 'Could not delete. The template is still there.',
    );
  }

  @override
  Widget build(BuildContext context) {
    final DateTime now = DateTime.now();
    final String preview = renderTemplate(
      _body.text,
      customerValues(
        sampleCustomer(now),
        SettingsController.instance.settings,
        now,
      ),
    );

    return Scaffold(
      appBar: AppBar(
        title: Text(_isEditing ? 'Edit template' : 'New template'),
        actions: [
          if (_isEditing)
            IconButton(
              icon: const Icon(Icons.delete_outline),
              tooltip: 'Delete',
              onPressed: _delete,
            ),
        ],
      ),
      body: Form(
        key: _formKey,
        child: ListView(
          padding: const EdgeInsets.all(AppSpacing.md),
          children: [
            TextFormField(
              controller: _name,
              decoration: const InputDecoration(labelText: 'Name'),
              validator: (v) =>
                  (v?.trim().isEmpty ?? true) ? 'Give it a name' : null,
            ),
            const SizedBox(height: AppSpacing.md),
            DropdownButtonFormField<MessageLanguage>(
              // Long choices end with "…" instead of running off the screen.
              isExpanded: true,
              initialValue: _language,
              decoration: const InputDecoration(labelText: 'Language'),
              items: [
                for (final MessageLanguage l in MessageLanguage.values)
                  DropdownMenuItem(value: l, child: Text(l.label)),
              ],
              onChanged: (l) => setState(() => _language = l ?? _language),
            ),
            const SizedBox(height: AppSpacing.md),
            SegmentedButton<TemplateTone>(
              segments: [
                for (final TemplateTone t in TemplateTone.values)
                  ButtonSegment(value: t, label: Text(t.label)),
              ],
              selected: {_tone},
              onSelectionChanged: (s) => setState(() => _tone = s.first),
            ),
            const SizedBox(height: AppSpacing.md),
            TextFormField(
              controller: _body,
              decoration: const InputDecoration(
                labelText: 'Message',
                alignLabelWithHint: true,
              ),
              minLines: 4,
              maxLines: 8,
              onChanged: (_) => setState(() {}),
              validator: (v) =>
                  (v?.trim().isEmpty ?? true) ? 'Write the message' : null,
            ),
            const SizedBox(height: AppSpacing.sm),
            Text('Tap to add:', style: AppTextStyles.label),
            Wrap(
              spacing: AppSpacing.xs,
              children: [
                for (final MapEntry<String, String> p
                    in templatePlaceholders.entries)
                  Tooltip(
                    message: p.value,
                    child: ActionChip(
                      label: Text('{${p.key}}'),
                      onPressed: () => _insert(p.key),
                    ),
                  ),
              ],
            ),
            const SizedBox(height: AppSpacing.md),
            Text('Preview (sample customer)', style: AppTextStyles.label),
            const SizedBox(height: AppSpacing.xs),
            Container(
              padding: const EdgeInsets.all(AppSpacing.md),
              decoration: BoxDecoration(
                color: AppColors.primaryLight,
                borderRadius: BorderRadius.circular(AppSpacing.radiusMd),
              ),
              child: Text(
                preview.isEmpty ? '…' : preview,
                style: AppTextStyles.body,
              ),
            ),
            const SizedBox(height: AppSpacing.sm),
            Text(
              'Keep it polite: no threats, no shaming, and only ever sent '
              'to the customer.',
              style: AppTextStyles.small,
            ),
            const SizedBox(height: AppSpacing.lg),
            ElevatedButton(
              onPressed: _saving ? null : _save,
              child: const Text('Save'),
            ),
          ],
        ),
      ),
    );
  }
}
