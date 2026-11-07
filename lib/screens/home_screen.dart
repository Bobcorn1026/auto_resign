import 'package:flutter/material.dart';

import '../app_controller.dart';
import '../models/device.dart';
import '../models/library_app.dart';
import 'add_app_dialog.dart';

class HomeScreen extends StatelessWidget {
  const HomeScreen({super.key, required this.controller});

  final AppController controller;

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: controller,
      builder: (context, _) {
        final c = controller;
        return Scaffold(
          appBar: AppBar(
            title: const Text('自動續簽'),
            actions: [
              if (c.busy)
                Padding(
                  padding: const EdgeInsets.only(right: 12),
                  child: Row(
                    children: [
                      const SizedBox.square(
                        dimension: 16,
                        child: CircularProgressIndicator(strokeWidth: 2),
                      ),
                      const SizedBox(width: 8),
                      ConstrainedBox(
                        constraints: const BoxConstraints(maxWidth: 260),
                        child: Text(
                          c.activity ?? '處理中…',
                          overflow: TextOverflow.ellipsis,
                        ),
                      ),
                    ],
                  ),
                ),
              Padding(
                padding: const EdgeInsets.only(right: 12),
                child: FilledButton.tonalIcon(
                  onPressed: c.apps.isEmpty ? null : () => c.resignAll(),
                  icon: const Icon(Icons.autorenew),
                  label: const Text('立即續簽全部'),
                ),
              ),
            ],
          ),
          body: ListView(
            padding: const EdgeInsets.all(16),
            children: [
              if (c.initialized && c.setupProblem != null)
                _SetupBanner(controller: c),
              _SectionTitle('裝置'),
              _DevicesRow(controller: c),
              const SizedBox(height: 20),
              Row(
                children: [
                  const Expanded(child: _SectionTitle('App')),
                  FilledButton.icon(
                    onPressed: () => showAddAppDialog(context, c),
                    icon: const Icon(Icons.add),
                    label: const Text('加入 app'),
                  ),
                ],
              ),
              const SizedBox(height: 8),
              if (c.apps.isEmpty)
                const _EmptyApps()
              else
                for (final app in c.apps) _AppCard(controller: c, app: app),
              const SizedBox(height: 20),
              _Settings(controller: c),
              _LogPanel(lines: c.log),
              const SizedBox(height: 8),
              Text(
                '免費 Apple ID 的限制：每台裝置最多 3 個自簽 app；7 天內最多新建 10 個 App ID'
                '（同一個 app 續簽不會再用掉）。',
                style: Theme.of(context).textTheme.bodySmall,
              ),
            ],
          ),
        );
      },
    );
  }
}

class _SectionTitle extends StatelessWidget {
  const _SectionTitle(this.text);

  final String text;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.only(bottom: 8),
    child: Text(text, style: Theme.of(context).textTheme.titleMedium),
  );
}

class _SetupBanner extends StatelessWidget {
  const _SetupBanner({required this.controller});

  final AppController controller;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Card(
      color: scheme.errorContainer,
      margin: const EdgeInsets.only(bottom: 16),
      child: ListTile(
        leading: Icon(Icons.error_outline, color: scheme.onErrorContainer),
        title: Text(
          controller.setupProblem!,
          style: TextStyle(color: scheme.onErrorContainer),
        ),
        trailing: TextButton(
          onPressed: controller.reloadAccount,
          child: const Text('重新檢查'),
        ),
      ),
    );
  }
}

class _DevicesRow extends StatelessWidget {
  const _DevicesRow({required this.controller});

  final AppController controller;

  @override
  Widget build(BuildContext context) {
    final devices = controller.connectedDevices;
    if (devices.isEmpty) {
      return Text(
        '沒有接著的 iPhone / iPad。插上 USB 線就會自動檢查並續簽快到期的 app。',
        style: Theme.of(context).textTheme.bodyMedium,
      );
    }
    return Wrap(
      spacing: 8,
      runSpacing: 8,
      children: [
        for (final d in devices)
          Chip(
            avatar: Icon(
              d.model.contains('iPad') ? Icons.tablet_mac : Icons.phone_iphone,
              size: 18,
            ),
            label: Text(
              d.developerModeEnabled
                  ? '${d.name}（${d.model}）'
                  : '${d.name}：未開啟開發者模式',
            ),
          ),
      ],
    );
  }
}

class _EmptyApps extends StatelessWidget {
  const _EmptyApps();

  @override
  Widget build(BuildContext context) => Card(
    child: Padding(
      padding: const EdgeInsets.all(24),
      child: Text(
        '還沒有 app。按「加入 app」把你自己做的 app 或 .ipa 加進來，'
        '之後每次插上手機就會自動續簽。',
        textAlign: TextAlign.center,
        style: Theme.of(context).textTheme.bodyMedium,
      ),
    ),
  );
}

class _AppCard extends StatelessWidget {
  const _AppCard({required this.controller, required this.app});

  final AppController controller;
  final LibraryApp app;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final status = controller.statusOf(app);
    final now = controller.now();
    return Card(
      child: Padding(
        padding: const EdgeInsets.fromLTRB(16, 12, 4, 12),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Padding(
              padding: const EdgeInsets.only(top: 2, right: 12),
              child: Icon(
                app.source == AppSource.project
                    ? Icons.folder_outlined
                    : Icons.inventory_2_outlined,
              ),
            ),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(app.name, style: theme.textTheme.titleSmall),
                  Text(app.bundleId, style: theme.textTheme.bodySmall),
                  const SizedBox(height: 4),
                  if (app.installs.isEmpty)
                    Text('還沒用這個工具裝過', style: theme.textTheme.bodySmall)
                  else
                    for (final e in app.installs.entries)
                      _ExpiryLine(
                        deviceName: _deviceName(e.key),
                        record: e.value,
                        now: now,
                      ),
                  if (status.phase != AppPhase.idle) ...[
                    const SizedBox(height: 4),
                    _StatusLine(status: status),
                  ],
                ],
              ),
            ),
            PopupMenuButton<VoidCallback>(
              tooltip: '更多',
              onSelected: (action) => action(),
              itemBuilder: (context) => [
                for (final d in controller.connectedDevices)
                  PopupMenuItem(
                    value: () => controller.resignOne(app, d),
                    child: Text('簽名並安裝到 ${d.name}'),
                  ),
                if (app.source == AppSource.project)
                  PopupMenuItem(
                    value: () => controller.rebuild(app),
                    child: const Text('從原始碼重新建置並安裝'),
                  ),
                PopupMenuItem(
                  value: () => _confirmRemove(context),
                  child: const Text('從清單移除'),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }

  String _deviceName(String udid) {
    for (final Device d in controller.allDevices) {
      if (d.udid == udid) return d.name;
    }
    return udid.substring(0, 8);
  }

  Future<void> _confirmRemove(BuildContext context) async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: Text('移除 ${app.name}？'),
        content: const Text('只會從這個清單移除，不會刪掉裝置上的 app（它到期後就打不開了）。'),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: const Text('取消'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(context, true),
            child: const Text('移除'),
          ),
        ],
      ),
    );
    if (ok == true) await controller.remove(app);
  }
}

class _ExpiryLine extends StatelessWidget {
  const _ExpiryLine({
    required this.deviceName,
    required this.record,
    required this.now,
  });

  final String deviceName;
  final InstallRecord record;
  final DateTime now;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final left = record.expiresAt.difference(now);
    final expired = left.isNegative;
    final text = expired
        ? '$deviceName：已過期，插上手機就會續簽'
        : '$deviceName：剩 ${_remaining(left)}（${formatDate(record.expiresAt)} 到期）';
    return Text(
      text,
      style: theme.textTheme.bodySmall?.copyWith(
        color: expired || left.inDays < 2 ? theme.colorScheme.error : null,
      ),
    );
  }

  static String _remaining(Duration d) {
    if (d.inDays >= 1) return '${d.inDays} 天';
    if (d.inHours >= 1) return '${d.inHours} 小時';
    return '${d.inMinutes} 分鐘';
  }
}

class _StatusLine extends StatelessWidget {
  const _StatusLine({required this.status});

  final AppStatus status;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final (icon, color) = switch (status.phase) {
      AppPhase.working => (null, theme.colorScheme.primary),
      AppPhase.ok => (Icons.check_circle, Colors.green.shade600),
      AppPhase.error => (Icons.error, theme.colorScheme.error),
      AppPhase.idle => (null, null),
    };
    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        if (status.phase == AppPhase.working)
          const Padding(
            padding: EdgeInsets.only(top: 2),
            child: SizedBox.square(
              dimension: 12,
              child: CircularProgressIndicator(strokeWidth: 2),
            ),
          )
        else if (icon != null)
          Icon(icon, size: 14, color: color),
        const SizedBox(width: 6),
        Expanded(
          child: Text(
            status.message,
            style: theme.textTheme.bodySmall?.copyWith(color: color),
          ),
        ),
      ],
    );
  }
}

class _Settings extends StatelessWidget {
  const _Settings({required this.controller});

  final AppController controller;

  @override
  Widget build(BuildContext context) {
    return Card(
      child: Column(
        children: [
          SwitchListTile(
            title: const Text('登入 Mac 時自動啟動'),
            subtitle: const Text('要開著才能在插上手機時自動續簽'),
            value: controller.launchAtLogin,
            onChanged: controller.setLaunchAtLogin,
          ),
          ListTile(
            title: const Text('剩幾天內就續簽'),
            subtitle: const Text('插上手機時，只續簽快到期的 app'),
            trailing: DropdownButton<int>(
              value: controller.data.thresholdDays,
              onChanged: (v) {
                if (v != null) controller.setThresholdDays(v);
              },
              items: [
                for (final d in [1, 2, 3, 4, 5, 6, 7])
                  DropdownMenuItem(
                    value: d,
                    child: Text(d == 7 ? '每次都續簽' : '$d 天'),
                  ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

class _LogPanel extends StatelessWidget {
  const _LogPanel({required this.lines});

  final List<String> lines;

  @override
  Widget build(BuildContext context) {
    return Card(
      child: ExpansionTile(
        title: const Text('紀錄'),
        subtitle: Text(
          lines.isEmpty ? '還沒有紀錄' : lines.last,
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
        ),
        children: [
          SizedBox(
            height: 220,
            child: ListView(
              reverse: true,
              padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
              children: [
                for (final l in lines.reversed.take(300))
                  SelectableText(
                    l,
                    style: const TextStyle(fontFamily: 'Menlo', fontSize: 11),
                  ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}
