import 'package:flutter/material.dart';

import '../app_controller.dart';
import '../services/importer.dart';

/// Lets the user add one of their own projects or an `.ipa`.
Future<void> showAddAppDialog(BuildContext context, AppController c) {
  return showDialog<void>(
    context: context,
    builder: (context) => _AddAppDialog(controller: c),
  );
}

class _AddAppDialog extends StatefulWidget {
  const _AddAppDialog({required this.controller});

  final AppController controller;

  @override
  State<_AddAppDialog> createState() => _AddAppDialogState();
}

class _AddAppDialogState extends State<_AddAppDialog> {
  late final Future<List<ProjectInfo>> _projects = widget.controller
      .listProjects();
  bool _keepExtensions = false;

  @override
  Widget build(BuildContext context) {
    final c = widget.controller;
    final theme = Theme.of(context);
    final existing = {for (final a in c.apps) a.bundleId};
    return AlertDialog(
      title: const Text('加入 app'),
      content: SizedBox(
        width: 460,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              '自己的 app（~/Developer/apps）',
              style: theme.textTheme.titleSmall,
            ),
            Text(
              '會先用 flutter build ios --release 建置（1–3 分鐘），再裝到目前接著的裝置。',
              style: theme.textTheme.bodySmall,
            ),
            const SizedBox(height: 8),
            FutureBuilder(
              future: _projects,
              builder: (context, snap) {
                if (!snap.hasData) return const LinearProgressIndicator();
                final projects = snap.data!;
                if (projects.isEmpty) {
                  return const Text('找不到有 iOS 版的 Flutter 專案');
                }
                return Column(
                  children: [
                    for (final p in projects)
                      ListTile(
                        dense: true,
                        leading: const Icon(Icons.folder_outlined),
                        title: Text(p.name),
                        subtitle: Text(p.bundleId),
                        enabled: !existing.contains(p.bundleId),
                        trailing: existing.contains(p.bundleId)
                            ? const Text('已加入')
                            : null,
                        onTap: () {
                          Navigator.pop(context);
                          c.addProject(p);
                        },
                      ),
                  ],
                );
              },
            ),
            const Divider(height: 24),
            Text('外部 .ipa', style: theme.textTheme.titleSmall),
            Text(
              'bundle ID 會改成「原本的 ID.你的 Team ID」；推播、iCloud 等免費帳號不支援的功能會失效。'
              'App Store 加密過的 .ipa 不能用。',
              style: theme.textTheme.bodySmall,
            ),
            CheckboxListTile(
              contentPadding: EdgeInsets.zero,
              dense: true,
              value: _keepExtensions,
              onChanged: (v) => setState(() => _keepExtensions = v ?? false),
              title: const Text('保留擴充功能（小工具、分享選單…）'),
              subtitle: const Text('每個擴充功能會多用掉一個 App ID'),
            ),
            Align(
              alignment: Alignment.centerLeft,
              child: OutlinedButton.icon(
                icon: const Icon(Icons.file_open_outlined),
                label: const Text('選擇 .ipa 檔…'),
                onPressed: () async {
                  final path = await c.pickIpa();
                  if (path == null || !context.mounted) return;
                  Navigator.pop(context);
                  c.addIpa(path, keepExtensions: _keepExtensions);
                },
              ),
            ),
          ],
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(context),
          child: const Text('取消'),
        ),
      ],
    );
  }
}
