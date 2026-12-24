import 'package:flutter/material.dart';

import '../core/utils/safe_log.dart';

import '../core/theme/app_text_styles.dart';
import '../data/data_changes.dart';
import '../data/template_repository.dart';
import '../models/reminder_template.dart';
import '../widgets/empty_state.dart';
import 'template_form_screen.dart';
import '../widgets/load_failed.dart';

/// Template manager: every reminder message template, to add, edit or
/// delete. The app's own templates can be edited too.
class TemplatesScreen extends StatefulWidget {
  const TemplatesScreen({super.key});

  @override
  State<TemplatesScreen> createState() => _TemplatesScreenState();
}

class _TemplatesScreenState extends State<TemplatesScreen> {
  List<ReminderTemplate> _templates = [];
  bool _loading = true;
  bool _failed = false;

  @override
  void initState() {
    super.initState();
    DataChanges.instance.addListener(_load);
    _load();
  }

  @override
  void dispose() {
    DataChanges.instance.removeListener(_load);
    super.dispose();
  }

  Future<void> _load() async {
    try {
      final List<ReminderTemplate> templates = await TemplateRepository.instance
          .getTemplates();
      if (!mounted) return;
      setState(() {
        _templates = templates;
        _loading = false;
        _failed = false;
      });
    } catch (error, stack) {
      logError('Could not load templates', error, stack);
      if (!mounted) return;
      setState(() {
        _loading = false;
        _failed = true;
      });
    }
  }

  void _open([ReminderTemplate? template]) {
    Navigator.push(
      context,
      MaterialPageRoute<void>(
        builder: (context) => TemplateFormScreen(template: template),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('Message templates')),
      floatingActionButton: FloatingActionButton.extended(
        onPressed: _open,
        icon: const Icon(Icons.add),
        label: const Text('New template'),
      ),
      body: _loading
          ? const Center(child: CircularProgressIndicator())
          : _failed
          ? LoadFailed(title: 'Could not load the templates', onRetry: _load)
          : _templates.isEmpty
          ? const EmptyState(
              icon: Icons.message_outlined,
              title: 'No templates',
              message: 'Tap "New template" to write one.',
            )
          : ListView(
              padding: const EdgeInsets.only(bottom: 88),
              children: [
                for (final ReminderTemplate t in _templates)
                  ListTile(
                    title: Text(t.name, style: AppTextStyles.bodyBold),
                    subtitle: Text(
                      '${t.language.label} · ${t.tone.label}\n${t.body}',
                      maxLines: 3,
                      overflow: TextOverflow.ellipsis,
                    ),
                    isThreeLine: true,
                    trailing: const Icon(Icons.chevron_right),
                    onTap: () => _open(t),
                  ),
              ],
            ),
    );
  }
}
