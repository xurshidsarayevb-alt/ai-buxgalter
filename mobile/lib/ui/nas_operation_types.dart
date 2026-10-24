import 'package:flutter/material.dart';

import '../core/command.dart';
import '../core/controller.dart';
import '../core/nas_operation_type.dart';
import 'app.dart';
import 'nas_activity_page.dart';

String operationBaseName(AppController c, String kind) =>
    kind == 'MANUAL' ? 'Qo‘lda provodka' : kindName(c, kind);

class NasOperationTypePicker extends StatelessWidget {
  const NasOperationTypePicker(
    this.c, {
    required this.baseKind,
    required this.value,
    required this.onChanged,
    super.key,
  });
  final AppController c;
  final String baseKind;
  final String? value;
  final ValueChanged<Json?> onChanged;
  @override
  Widget build(BuildContext context) {
    final rows = c
        .rows('operation_types')
        .where((r) => r['base_kind'] == baseKind && r['is_active'] != false)
        .toList();
    final valid = rows.any((r) => r['id'] == value) ? value : '';
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        DropdownButtonFormField<String>(
          key: ValueKey('operation-type:$baseKind:$valid'),
          initialValue: valid,
          isExpanded: true,
          decoration: const InputDecoration(
            labelText: 'Operatsiya turi (ixtiyoriy)',
          ),
          items: [
            const DropdownMenuItem(value: '', child: Text('Standart nom')),
            for (final r in rows)
              DropdownMenuItem(
                value: r['id'] as String,
                child: Text(
                  r['name'] as String,
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                ),
              ),
          ],
          onChanged: (v) =>
              onChanged(rows.where((r) => r['id'] == v).firstOrNull),
        ),
        TextButton.icon(
          icon: const Icon(Icons.playlist_add),
          label: const Text('Operatsiya turi qo‘shish / tahrirlash'),
          onPressed: () async {
            final id = await Navigator.push<String>(
              context,
              MaterialPageRoute(
                builder: (_) => NasOperationTypesPage(c, baseKind: baseKind),
              ),
            );
            if (id != null) {
              onChanged(
                c
                    .rows('operation_types')
                    .where((r) => r['id'] == id)
                    .firstOrNull,
              );
            }
          },
        ),
        const SizedBox(height: 8),
      ],
    );
  }
}

class NasOperationTypesPage extends StatelessWidget {
  const NasOperationTypesPage(this.c, {this.baseKind, super.key});
  final AppController c;
  final String? baseKind;
  @override
  Widget build(BuildContext context) => AnimatedBuilder(
    animation: c,
    builder: (context, _) => Scaffold(
      appBar: AppBar(title: const Text('Operatsiya turlari')),
      body: ListView(
        padding: const EdgeInsets.all(16),
        children: [
          const Text(
            'Turga o‘zingiz nom va mazmun bering. Asosiy amal hisoblash qoidalarini belgilaydi.',
          ),
          FilledButton.icon(
            icon: const Icon(Icons.add),
            label: const Text('Yangi operatsiya turi'),
            onPressed: () async {
              final id = await Navigator.push<String>(
                context,
                MaterialPageRoute(
                  builder: (_) =>
                      NasOperationTypeEditPage(c, baseKind: baseKind),
                ),
              );
              if (id != null && baseKind != null && context.mounted) {
                Navigator.pop(context, id);
              }
            },
          ),
          for (final r
              in c
                  .rows('operation_types')
                  .where((r) => baseKind == null || r['base_kind'] == baseKind))
            ListTile(
              title: Text(r['name'] as String),
              subtitle: Text(
                '${operationBaseName(c, r['base_kind'] as String)} · ${r['is_active'] == false ? 'Faol emas' : 'Faol'}\n${r['description'] ?? ''}',
              ),
              trailing: const Icon(Icons.edit_outlined),
              onTap: () async {
                final id = await Navigator.push<String>(
                  context,
                  MaterialPageRoute(
                    builder: (_) => NasOperationTypeEditPage(
                      c,
                      record: r,
                      baseKind: baseKind,
                    ),
                  ),
                );
                if (id != null && baseKind != null && context.mounted) {
                  Navigator.pop(context, id);
                }
              },
            ),
        ],
      ),
    ),
  );
}

class NasOperationTypeEditPage extends StatefulWidget {
  const NasOperationTypeEditPage(
    this.c, {
    this.record,
    this.baseKind,
    super.key,
  });
  final AppController c;
  final Json? record;
  final String? baseKind;
  @override
  State<NasOperationTypeEditPage> createState() =>
      _NasOperationTypeEditPageState();
}

class _NasOperationTypeEditPageState extends State<NasOperationTypeEditPage> {
  final name = TextEditingController(), description = TextEditingController();
  late String base;
  bool active = true, busy = false;
  @override
  void initState() {
    super.initState();
    name.text = widget.record?['name'] as String? ?? '';
    description.text = widget.record?['description'] as String? ?? '';
    base =
        widget.record?['base_kind'] as String? ?? widget.baseKind ?? 'MANUAL';
    active = widget.record?['is_active'] != false;
  }

  @override
  void dispose() {
    name.dispose();
    description.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(
      title: Text(
        widget.record == null
            ? 'Operatsiya turi qo‘shish'
            : 'Operatsiya turini tahrirlash',
      ),
    ),
    body: ListView(
      padding: const EdgeInsets.all(16),
      children: [
        field(name, 'Operatsiya turi nomi'),
        field(description, 'Tur mazmuni / odatiy izoh'),
        DropdownButtonFormField<String>(
          initialValue: base,
          isExpanded: true,
          decoration: const InputDecoration(labelText: 'Asosiy amal'),
          items: [
            for (final kind in nasOperationBaseKinds.where(
              (k) => widget.baseKind == null || k == widget.baseKind,
            ))
              DropdownMenuItem(
                value: kind,
                child: Text(operationBaseName(widget.c, kind)),
              ),
          ],
          onChanged: busy ? null : (v) => setState(() => base = v!),
        ),
        CheckboxListTile(
          value: active,
          title: const Text('Yangi hujjatlarda tanlash mumkin'),
          onChanged: busy ? null : (v) => setState(() => active = v!),
        ),
        FilledButton(
          onPressed: busy ? null : save,
          child: const Text('Turni saqlash'),
        ),
        if (widget.record != null)
          NasObjectVersions(
            widget.c,
            'operation_types',
            widget.record!['id'] as String,
          ),
      ],
    ),
  );
  Future<void> save() async {
    setState(() => busy = true);
    try {
      final r = await widget.c.saveNasOperationType(
        {
          'name': name.text,
          'description': description.text,
          'base_kind': base,
          'is_active': active,
        },
        id: widget.record?['id'] as String?,
        expectedVersion: widget.record?['version'] as int?,
      );
      if (mounted) Navigator.pop(context, r['id']);
    } catch (e) {
      if (mounted) showError(context, widget.c, e);
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }
}
