// mcp_screen.dart — Integrations › MCP: local-first, read-only Model Context
// Protocol server exposing Locus data, settings (secrets redacted), history,
// workouts/routes, sleep, journal, labs, health events, and alarms over HTTP.

import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../mcp/mcp_server.dart';
import '../ui2.dart';
import 'profile.dart' show SetRow, settingsGroup;
import 'settings.dart' show settingsPage;

/// Settings › Integrations › MCP.
class McpScreen extends StatefulWidget {
  const McpScreen({super.key});

  @override
  State<McpScreen> createState() => _McpScreenState();
}

class _McpScreenState extends State<McpScreen> {
  final _server = McpServer.instance;
  final _portCtrl = TextEditingController();
  bool _loaded = false;
  bool _revealToken = false;
  String? _lanIp;

  @override
  void initState() {
    super.initState();
    _server.addListener(_onServerChanged);
    _init();
  }

  @override
  void dispose() {
    _server.removeListener(_onServerChanged);
    _portCtrl.dispose();
    super.dispose();
  }

  void _onServerChanged() {
    if (mounted) setState(() {});
  }

  Future<void> _init() async {
    await _server.initFromPrefs();
    final ip = await _server.localLanIp();
    if (!mounted) return;
    _portCtrl.text = '${_server.config.port}';
    setState(() {
      _lanIp = ip;
      _loaded = true;
    });
  }

  Future<void> _copy(String label, String value) async {
    await Clipboard.setData(ClipboardData(text: value));
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(content: Text('$label copied')),
    );
  }

  Future<void> _apply(McpConfig next) async {
    await _server.applyConfig(next);
    if (!mounted) return;
    _portCtrl.text = '${_server.config.port}';
    setState(() {});
  }

  Future<void> _editPort() async {
    final ctrl = TextEditingController(text: '${_server.config.port}');
    final res = await AppSheet.show<int>(
      context,
      title: 'MCP PORT',
      child: Builder(builder: (c) {
        final p = P.of(c);
        return Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text(
              'Choose an unprivileged port between 1024 and 65535.',
              style: F.body.copyWith(color: p.ink2),
            ),
            const SizedBox(height: S.x4),
            AppField(
              controller: ctrl,
              keyboardType: TextInputType.number,
              autofocus: true,
              hint: '$kMcpDefaultPort',
              label: 'Port',
              bare: true,
              textAlign: TextAlign.center,
              textStyle: F.body.copyWith(color: p.ink),
            ),
            const SizedBox(height: S.x5),
            BigButton(
              'Save port',
              color: C.dialStrain,
              onTap: () {
                final v = int.tryParse(ctrl.text.trim());
                if (v == null || !McpConfig.isValidPort(v)) {
                  ScaffoldMessenger.of(c).showSnackBar(
                    const SnackBar(
                      content: Text('Enter a port between 1024 and 65535.'),
                    ),
                  );
                  return;
                }
                Navigator.of(c).pop(v);
              },
            ),
          ],
        );
      }),
    );
    ctrl.dispose();
    if (res != null && mounted) {
      await _apply(_server.config.copyWith(port: res));
    }
  }

  String _masked(String token) {
    if (token.isEmpty) return '—';
    if (_revealToken || token.length <= 12) return token;
    return '${token.substring(0, 6)}••••••••••••${token.substring(token.length - 6)}';
  }

  @override
  Widget build(BuildContext c) {
    final p = P.of(c);
    final cfg = _server.config;
    final running = _server.isRunning;
    final displayHost = cfg.allowLan && _lanIp != null ? _lanIp! : '127.0.0.1';
    final endpoint = cfg.endpointForHost(displayHost);
    final lastReq = _server.lastRequestAt;
    final statusSub = _server.lastError != null
        ? _server.lastError!
        : running
            ? 'Listening on ${cfg.bindAddress}:${_server.activePort}'
                '${lastReq == null ? '' : ' · ${_server.requestCount} requests'}'
            : 'Stopped — enable to allow local MCP clients to read your data';

    return settingsPage(c, 'MCP Server', [
      if (!_loaded)
        const Padding(
          padding: EdgeInsets.all(S.x8),
          child: Center(child: CircularProgressIndicator()),
        )
      else ...[
        settingsGroup(c, 'Server', [
          SetRow(
            LucideIcons.server,
            running ? C.optimal : p.ink2,
            'Enable MCP server',
            sub: statusSub,
            switchValue: cfg.enabled,
            onTap: () => unawaited(_apply(cfg.copyWith(enabled: !cfg.enabled))),
          ),
          SetRow(
            LucideIcons.link,
            C.dialStrain,
            'Endpoint URL',
            sub: endpoint,
            onTap: () => unawaited(_copy('Endpoint URL', endpoint)),
          ),
          SetRow(
            LucideIcons.sliders,
            p.ink2,
            'Port',
            sub: '${cfg.port}',
            onTap: _editPort,
          ),
        ]),
        const SizedBox(height: S.x5),
        settingsGroup(c, 'Access & Security', [
          SetRow(
            LucideIcons.keyRound,
            C.dialStrain,
            'Bearer token',
            sub: _masked(cfg.token),
            onTap: () => unawaited(_copy('Bearer token', cfg.token)),
          ),
          SetRow(
            _revealToken ? LucideIcons.eyeOff : LucideIcons.eye,
            p.ink2,
            _revealToken ? 'Hide token' : 'Reveal token',
            onTap: () => setState(() => _revealToken = !_revealToken),
          ),
          SetRow(
            LucideIcons.refreshCw,
            p.ink2,
            'Regenerate token',
            sub: 'Invalidates existing MCP client connections',
            onTap: () => unawaited(_server.regenerateToken()),
          ),
          SetRow(
            LucideIcons.radio,
            cfg.allowLan ? C.amber : p.ink2,
            'Allow LAN access',
            sub: cfg.allowLan
                ? 'Bound to 0.0.0.0 — reachable on your local Wi-Fi with the token'
                : 'Localhost only (127.0.0.1)',
            switchValue: cfg.allowLan,
            onTap: () => unawaited(_apply(cfg.copyWith(allowLan: !cfg.allowLan))),
          ),
          SetRow(
            LucideIcons.database,
            p.ink2,
            'Include raw sensor tables',
            sub: cfg.allowRawTables
                ? 'Expose decoded_onehz, decoded_rr, raw_archive and packet tables'
                : 'Derived, user, workout, sleep, journal and settings data only',
            switchValue: cfg.allowRawTables,
            onTap: () => unawaited(
                _apply(cfg.copyWith(allowRawTables: !cfg.allowRawTables))),
          ),
        ]),
        const SizedBox(height: S.x5),
        settingsGroup(c, 'Client Config', [
          SetRow(
            LucideIcons.copy,
            C.dialStrain,
            'Copy MCP JSON config',
            sub: 'Ready for Claude Desktop, Cursor, or any Streamable HTTP MCP client',
            onTap: () => unawaited(
              _copy('MCP config', cfg.clientConfigJson(host: displayHost)),
            ),
          ),
        ]),
        const SizedBox(height: S.x4),
        Container(
          padding: const EdgeInsets.all(S.x4),
          decoration: BoxDecoration(
            color: p.card,
            borderRadius: R.rMd,
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                'READ-ONLY TOOLS (${mcpToolDefinitions().length})',
                style: F.over.copyWith(color: p.ink3),
              ),
              const SizedBox(height: S.x2),
              Text(
                [for (final t in mcpToolDefinitions()) t['name']].join(' · '),
                style: F.cap.copyWith(color: p.ink2, height: 1.5),
              ),
              const SizedBox(height: S.x3),
              Text(
                'Read-only SQLite handle. Secrets (API keys, passwords, auth tokens) are always redacted from get_settings.',
                style: F.cap.copyWith(color: p.ink3, height: 1.4),
              ),
            ],
          ),
        ),
      ],
    ]);
  }
}
