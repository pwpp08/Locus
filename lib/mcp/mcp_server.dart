// mcp_server.dart — local-first, read-only Model Context Protocol (MCP) server
// over Streamable HTTP (JSON-RPC 2.0 on POST /mcp).
//
// Everything stays on-device: bound to 127.0.0.1 by default (optional LAN
// toggle to 0.0.0.0), protected by a random Bearer token stored in
// FlutterSecureStorage, and backed by a separate read-only SQLite handle so
// MCP clients can never mutate or corrupt app data.
//
// Unlike the built-in Coach (which stays restricted to allow-listed v_* views
// via CoachDb), this user-enabled local server exposes any table, setting
// (secrets redacted), workout/route, sleep night, journal, lab, health event,
// and alarm configuration when enabled in Integrations › MCP.

import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data' show BytesBuilder;

import 'package:flutter/foundation.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:path/path.dart' as p;
import 'package:shared_preferences/shared_preferences.dart';
import 'package:sqflite/sqflite.dart';

import '../data/day_label.dart';
import '../data/db.dart';
import 'mcp_policy.dart';

export 'mcp_policy.dart';

class McpPrefs {
  McpPrefs._();

  static const _kEnabled = 'mcp.enabled';
  static const _kPort = 'mcp.port';
  static const _kAllowLan = 'mcp.allow_lan';
  static const _kAllowRaw = 'mcp.allow_raw_tables';
  static const _kTokenKey = 'mcp.token';

  static const _secure = FlutterSecureStorage();

  static Future<McpConfig> load() async {
    final prefs = await SharedPreferences.getInstance();
    final enabled = prefs.getBool(_kEnabled) ?? false;
    final rawPort = prefs.getInt(_kPort) ?? kMcpDefaultPort;
    final port = McpConfig.isValidPort(rawPort) ? rawPort : kMcpDefaultPort;
    final allowLan = prefs.getBool(_kAllowLan) ?? false;
    final allowRaw = prefs.getBool(_kAllowRaw) ?? true;
    var token = '';
    try {
      token = await _secure.read(key: _kTokenKey) ?? '';
    } catch (_) {
      token = prefs.getString(_kTokenKey) ?? '';
    }
    if (token.isEmpty) {
      token = generateMcpToken();
      await _writeToken(token, prefs);
    }
    return McpConfig(
      enabled: enabled,
      port: port,
      allowLan: allowLan,
      allowRawTables: allowRaw,
      token: token,
    );
  }

  static Future<void> save(McpConfig cfg) async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setBool(_kEnabled, cfg.enabled);
    await prefs.setInt(
      _kPort,
      McpConfig.isValidPort(cfg.port) ? cfg.port : kMcpDefaultPort,
    );
    await prefs.setBool(_kAllowLan, cfg.allowLan);
    await prefs.setBool(_kAllowRaw, cfg.allowRawTables);
    if (cfg.token.isNotEmpty) {
      await _writeToken(cfg.token, prefs);
    }
  }

  static Future<void> _writeToken(String token, SharedPreferences prefs) async {
    try {
      await _secure.write(key: _kTokenKey, value: token);
      await prefs.remove(_kTokenKey);
    } catch (_) {
      await prefs.setString(_kTokenKey, token);
    }
  }
}

/// Singleton local HTTP MCP server.
class McpServer extends ChangeNotifier {
  McpServer._();

  static final McpServer instance = McpServer._();

  HttpServer? _server;
  Database? _ro;
  McpConfig _config = const McpConfig();
  bool _busy = false;
  String? _lastError;
  DateTime? _lastRequestAt;
  int _requestCount = 0;

  McpConfig get config => _config;
  bool get isRunning => _server != null;
  String? get lastError => _lastError;
  DateTime? get lastRequestAt => _lastRequestAt;
  int get requestCount => _requestCount;
  int get activePort => _server?.port ?? _config.port;

  String get endpointUrl => 'http://127.0.0.1:$activePort/mcp';

  /// Best-effort local LAN IPv4 address for display when `allowLan` is enabled.
  Future<String?> localLanIp() async {
    try {
      final ifaces = await NetworkInterface.list(
        type: InternetAddressType.IPv4,
        includeLoopback: false,
      );
      for (final iface in ifaces) {
        for (final addr in iface.addresses) {
          if (!addr.isLoopback) return addr.address;
        }
      }
    } catch (_) {}
    return null;
  }

  /// Loads persisted settings and starts the server if enabled. Safe to call
  /// unawaited at app startup; never throws.
  Future<void> initFromPrefs() async {
    try {
      _config = await McpPrefs.load();
      notifyListeners();
      if (_config.enabled) {
        await start(_config);
      }
    } catch (e) {
      _lastError = '$e';
      notifyListeners();
    }
  }

  /// Applies [next], persists it, and starts/stops/restarts the socket.
  Future<void> applyConfig(McpConfig next) async {
    final normalized = next.copyWith(
      port: McpConfig.isValidPort(next.port) ? next.port : kMcpDefaultPort,
      token: next.token.isEmpty ? generateMcpToken() : next.token,
    );
    _config = normalized;
    await McpPrefs.save(normalized);
    if (normalized.enabled) {
      await start(normalized);
    } else {
      await stop();
    }
    notifyListeners();
  }

  /// Generates and persists a fresh Bearer token (restarting if running).
  Future<String> regenerateToken() async {
    final next = _config.copyWith(token: generateMcpToken());
    await applyConfig(next);
    return next.token;
  }

  /// Starts (or restarts) the local HTTP listener with [cfg].
  Future<void> start([McpConfig? cfg]) async {
    if (_busy) return;
    _busy = true;
    try {
      await _closeSocketOnly();
      if (cfg != null) _config = cfg;
      if (_config.token.isEmpty) {
        _config = _config.copyWith(token: generateMcpToken());
        await McpPrefs.save(_config);
      }
      final addr = _config.allowLan
          ? InternetAddress.anyIPv4
          : InternetAddress.loopbackIPv4;
      final server = await HttpServer.bind(addr, _config.port, shared: false);
      _server = server;
      _lastError = null;
      unawaited(_serveLoop(server));
      debugPrint('[mcp] listening on ${addr.address}:${server.port}/mcp');
    } catch (e) {
      _lastError = 'Failed to bind port ${_config.port}: $e';
      debugPrint('[mcp] $_lastError');
    } finally {
      _busy = false;
      notifyListeners();
    }
  }

  /// Stops the HTTP listener and closes the read-only DB handle.
  Future<void> stop() async {
    await _closeSocketOnly();
    await _closeRoDb();
    _lastError = null;
    notifyListeners();
  }

  Future<void> _closeSocketOnly() async {
    final s = _server;
    _server = null;
    if (s != null) {
      try {
        await s.close(force: true);
      } catch (_) {}
    }
  }

  Future<void> _closeRoDb() async {
    final db = _ro;
    _ro = null;
    if (db != null) {
      try {
        await db.close();
      } catch (_) {}
    }
  }

  Future<Database> _readonlyDb() async {
    final existing = _ro;
    if (existing != null && existing.isOpen) return existing;
    _ro = null;
    await LocalDb.instance; // Ensure schema & views exist before RO open.
    final dir = await getDatabasesPath();
    final db = await openDatabase(p.join(dir, LocalDb.dbName), readOnly: true);
    _ro = db;
    return db;
  }

  Future<void> _serveLoop(HttpServer server) async {
    await for (final req in server) {
      unawaited(_handleRequest(req));
    }
  }

  Future<void> _handleRequest(HttpRequest req) async {
    final res = req.response;
    try {
      res.headers.contentType = ContentType.json;
      final path = req.uri.path;

      // Health check (unauthenticated, returns no personal data).
      if (req.method == 'GET' && path == '/health') {
        res.statusCode = HttpStatus.ok;
        res.write(jsonEncode({
          'ok': true,
          'server': 'locus-mcp',
          'protocolVersions': kMcpProtocolVersions,
        }));
        return;
      }

      // Authenticate all MCP endpoints.
      final auth = req.headers.value(HttpHeaders.authorizationHeader);
      if (!verifyBearerHeader(auth, _config.token)) {
        res.statusCode = HttpStatus.unauthorized;
        res.headers.set(HttpHeaders.wwwAuthenticateHeader, 'Bearer');
        res.write(jsonEncode({
          'jsonrpc': '2.0',
          'error': {'code': -32001, 'message': 'Unauthorized'},
          'id': null,
        }));
        return;
      }

      if (path != '/mcp') {
        res.statusCode = HttpStatus.notFound;
        res.write(jsonEncode({
          'jsonrpc': '2.0',
          'error': {'code': -32601, 'message': 'Use POST /mcp'},
          'id': null,
        }));
        return;
      }

      if (req.method == 'GET') {
        // Streamable HTTP servers may return 405 when SSE push is unused.
        res.statusCode = HttpStatus.methodNotAllowed;
        res.headers.set(HttpHeaders.allowHeader, 'POST');
        res.write(jsonEncode({
          'error': 'Use POST /mcp with JSON-RPC 2.0 body.',
        }));
        return;
      }

      if (req.method != 'POST') {
        res.statusCode = HttpStatus.methodNotAllowed;
        res.headers.set(HttpHeaders.allowHeader, 'POST');
        return;
      }

      final body = await _readBoundedBody(req, kMcpMaxBodyBytes);
      if (body == null) {
        res.statusCode = HttpStatus.requestEntityTooLarge;
        res.write(jsonEncode({
          'jsonrpc': '2.0',
          'error': {'code': -32600, 'message': 'Request body exceeds 1 MB'},
          'id': null,
        }));
        return;
      }

      _requestCount++;
      _lastRequestAt = DateTime.now();
      notifyListeners();

      final decoded = jsonDecode(body);
      if (decoded is List) {
        final replies = <Map<String, Object?>>[];
        for (final item in decoded) {
          if (item is Map<String, dynamic>) {
            final reply = await _dispatchRpc(item);
            if (reply != null) replies.add(reply);
          }
        }
        if (replies.isEmpty) {
          res.statusCode = HttpStatus.accepted;
        } else {
          res.statusCode = HttpStatus.ok;
          res.write(jsonEncode(replies));
        }
        return;
      }
      if (decoded is! Map<String, dynamic>) {
        res.statusCode = HttpStatus.badRequest;
        res.write(jsonEncode({
          'jsonrpc': '2.0',
          'error': {'code': -32600, 'message': 'Invalid JSON-RPC request'},
          'id': null,
        }));
        return;
      }
      final reply = await _dispatchRpc(decoded);
      if (reply == null) {
        res.statusCode = HttpStatus.accepted;
      } else {
        res.statusCode = HttpStatus.ok;
        res.write(jsonEncode(reply));
      }
    } on FormatException catch (e) {
      res.statusCode = HttpStatus.badRequest;
      res.write(jsonEncode({
        'jsonrpc': '2.0',
        'error': {'code': -32700, 'message': 'Parse error: ${e.message}'},
        'id': null,
      }));
    } catch (e) {
      res.statusCode = HttpStatus.internalServerError;
      res.write(jsonEncode({
        'jsonrpc': '2.0',
        'error': {'code': -32603, 'message': '$e'},
        'id': null,
      }));
    } finally {
      try {
        await res.close();
      } catch (_) {}
    }
  }

  Future<String?> _readBoundedBody(HttpRequest req, int maxBytes) async {
    final bb = BytesBuilder(copy: false);
    var total = 0;
    await for (final chunk in req) {
      total += chunk.length;
      if (total > maxBytes) return null;
      bb.add(chunk);
    }
    return utf8.decode(bb.takeBytes(), allowMalformed: true);
  }

  Future<Map<String, Object?>?> _dispatchRpc(Map<String, dynamic> rpc) async {
    final id = rpc['id'];
    final method = rpc['method'] as String?;
    final params = rpc['params'] is Map
        ? Map<String, dynamic>.from(rpc['params'] as Map)
        : const <String, dynamic>{};

    // Notifications (no id) require no response.
    if (method == 'notifications/initialized' || id == null && method != null && method.startsWith('notifications/')) {
      return null;
    }

    try {
      final result = switch (method) {
        'initialize' => _handleInitialize(params),
        'ping' => const <String, Object?>{},
        'tools/list' => {'tools': mcpToolDefinitions()},
        'tools/call' => await _handleToolCall(params),
        'resources/list' => {'resources': mcpResourceDefinitions()},
        'resources/read' => await _handleResourceRead(params),
        _ => throw _RpcError(-32601, 'Method not found: $method'),
      };
      return {
        'jsonrpc': '2.0',
        'id': id,
        'result': result,
      };
    } on _RpcError catch (e) {
      return {
        'jsonrpc': '2.0',
        'id': id,
        'error': {'code': e.code, 'message': e.message},
      };
    } catch (e) {
      return {
        'jsonrpc': '2.0',
        'id': id,
        'error': {'code': -32603, 'message': '$e'},
      };
    }
  }

  Map<String, Object?> _handleInitialize(Map<String, dynamic> params) {
    final requested = params['protocolVersion'] as String?;
    final version = kMcpProtocolVersions.contains(requested)
        ? requested!
        : kMcpProtocolVersions.first;
    return {
      'protocolVersion': version,
      'capabilities': {
        'tools': {'listChanged': false},
        'resources': {'subscribe': false, 'listChanged': false},
      },
      'serverInfo': {
        'name': 'locus-mcp',
        'version': '1.0.0',
      },
      'instructions':
          'Read-only access to the user\'s local Locus health database, history, workouts, sleep, journal, labs, alarms, and settings (secrets redacted).',
    };
  }

  Future<Map<String, Object?>> _handleResourceRead(
      Map<String, dynamic> params) async {
    final uri = params['uri'] as String?;
    final data = switch (uri) {
      'locus://overview' => await _toolOverview(),
      'locus://settings' => await _toolSettings(),
      'locus://schema' => await _toolListTables(const {'include_counts': true}),
      'locus://alarms' => await _toolAlarms(),
      _ => throw _RpcError(-32602, 'Unknown resource URI: $uri'),
    };
    return {
      'contents': [
        {
          'uri': uri,
          'mimeType': 'application/json',
          'text': jsonEncode(data),
        },
      ],
    };
  }

  Future<Map<String, Object?>> _handleToolCall(
      Map<String, dynamic> params) async {
    final name = params['name'] as String?;
    final args = params['arguments'] is Map
        ? Map<String, dynamic>.from(params['arguments'] as Map)
        : const <String, dynamic>{};
    try {
      final Object data = switch (name) {
        'get_overview' => await _toolOverview(),
        'list_tables' => await _toolListTables(args),
        'query_sql' => await _toolQuerySql(args),
        'get_table_rows' => await _toolGetTableRows(args),
        'get_settings' => await _toolSettings(),
        'get_history' => await _toolHistory(args),
        'get_workouts' => await _toolWorkouts(args),
        'get_sleep_history' => await _toolSleepHistory(args),
        'get_journal' => await _toolJournal(args),
        'get_labs' => await _toolLabs(),
        'get_health_events' => await _toolHealthEvents(args),
        'get_alarms' => await _toolAlarms(),
        _ => throw _RpcError(-32602, 'Unknown tool: $name'),
      };
      return {
        'content': [
          {'type': 'text', 'text': jsonEncode(data)},
        ],
        'isError': false,
      };
    } on McpSqlError catch (e) {
      return {
        'content': [
          {'type': 'text', 'text': e.reason},
        ],
        'isError': true,
      };
    }
  }

  Future<bool> _tableExists(Database db, String name) async {
    final rows = await db.rawQuery(
      "SELECT 1 FROM sqlite_master WHERE type IN ('table','view') AND name = ? LIMIT 1",
      [name],
    );
    return rows.isNotEmpty;
  }

  Future<List<Map<String, dynamic>>> _safeQuery(
    Database db,
    String table, {
    String? where,
    List<Object?>? whereArgs,
    String? orderBy,
    int? limit,
    int? offset,
  }) async {
    if (!await _tableExists(db, table)) return const [];
    return db.query(
      table,
      where: where,
      whereArgs: whereArgs,
      orderBy: orderBy,
      limit: limit,
      offset: offset,
    );
  }

  Future<Map<String, Object?>> _toolOverview() async {
    final db = await _readonlyDb();
    final today = todayLabel();
    final latestDaily = await _safeQuery(db, 'v_daily',
        orderBy: 'date DESC', limit: 7);
    final devices = await _safeQuery(db, 'device', limit: 10);
    final sessions = await _safeQuery(db, 'sessions',
        orderBy: 'start_ts DESC', limit: 10);
    final alarms = await _toolAlarms();
    final prefs = await SharedPreferences.getInstance();
    final profileRaw = prefs.getString('user_profile_json');
    return {
      'today': today,
      'generated_at': DateTime.now().toIso8601String(),
      'profile': profileRaw != null ? _tryDecode(profileRaw) : null,
      'recent_days': latestDaily,
      'recent_workouts': sessions,
      'devices': devices,
      'alarms': alarms,
    };
  }

  Future<Map<String, Object?>> _toolListTables(
      Map<String, dynamic> args) async {
    final db = await _readonlyDb();
    final includeCounts = args['include_counts'] as bool? ?? true;
    final masters = await db.rawQuery(
      "SELECT name, type FROM sqlite_master "
      "WHERE type IN ('table', 'view') AND name NOT LIKE 'sqlite_%' "
      "ORDER BY type, name",
    );
    final tables = <Map<String, Object?>>[];
    for (final m in masters) {
      final name = '${m['name']}';
      final type = '${m['type']}';
      if (!_config.allowRawTables && kMcpRawTables.contains(name)) continue;
      if (!isValidSqlIdentifier(name)) continue;
      final cols = await db.rawQuery('PRAGMA table_info("$name")');
      int? count;
      if (includeCounts && type == 'table') {
        try {
          final c = await db.rawQuery('SELECT COUNT(*) AS n FROM "$name"');
          count = (c.first['n'] as num?)?.toInt();
        } catch (_) {}
      }
      tables.add({
        'name': name,
        'type': type,
        if (count != null) 'row_count': count,
        'columns': [
          for (final col in cols)
            {'name': col['name'], 'type': col['type'], 'pk': col['pk']},
        ],
      });
    }
    return {
      'raw_tables_enabled': _config.allowRawTables,
      'count': tables.length,
      'tables': tables,
    };
  }

  Future<Map<String, Object?>> _toolQuerySql(Map<String, dynamic> args) async {
    final sql = args['sql'] as String? ?? '';
    final limit = (args['limit'] as num?)?.toInt() ?? kMcpDefaultRowLimit;
    final prepared = guardReadOnlySql(
      sql,
      maxRows: limit,
      allowRawTables: _config.allowRawTables,
    );
    final db = await _readonlyDb();
    final rows = await db.rawQuery(prepared);
    return {
      'row_count': rows.length,
      'rows': rows,
    };
  }

  Future<Map<String, Object?>> _toolGetTableRows(
      Map<String, dynamic> args) async {
    final table = args['table'] as String? ?? '';
    if (!isValidSqlIdentifier(table)) {
      throw const McpSqlError('Invalid table name.');
    }
    if (!_config.allowRawTables && kMcpRawTables.contains(table.toLowerCase())) {
      throw McpSqlError(
        'Raw table "$table" is blocked. Enable "Include raw sensor tables" in Integrations › MCP.',
      );
    }
    final db = await _readonlyDb();
    if (!await _tableExists(db, table)) {
      throw McpSqlError('Table or view "$table" does not exist.');
    }
    final limit =
        ((args['limit'] as num?)?.toInt() ?? 100).clamp(1, kMcpMaxRowLimit);
    final offset = ((args['offset'] as num?)?.toInt() ?? 0).clamp(0, 10000000);
    final orderCol = args['order_by'] as String?;
    final desc = args['descending'] as bool? ?? false;
    String? orderBy;
    if (orderCol != null && orderCol.isNotEmpty) {
      if (!isValidSqlIdentifier(orderCol)) {
        throw const McpSqlError('Invalid order_by column name.');
      }
      orderBy = '"$orderCol" ${desc ? 'DESC' : 'ASC'}';
    }
    final rows = await db.query(
      '"$table"',
      orderBy: orderBy,
      limit: limit,
      offset: offset,
    );
    return {
      'table': table,
      'offset': offset,
      'row_count': rows.length,
      'rows': rows,
    };
  }

  Future<Map<String, Object?>> _toolSettings() async {
    final prefs = await SharedPreferences.getInstance();
    final raw = <String, Object?>{};
    for (final k in prefs.getKeys()) {
      raw[k] = prefs.get(k);
    }
    return {
      'settings': redactSettings(raw),
      'mcp': {
        'enabled': _config.enabled,
        'port': activePort,
        'allow_lan': _config.allowLan,
        'allow_raw_tables': _config.allowRawTables,
      },
    };
  }

  Future<Map<String, Object?>> _toolHistory(Map<String, dynamic> args) async {
    final db = await _readonlyDb();
    final today = todayLabel();
    final days = ((args['days'] as num?)?.toInt() ?? 30).clamp(1, 3650);
    final from = args['from'] as String? ?? _shiftDate(today, -(days - 1));
    final to = args['to'] as String? ?? today;
    final keys = (args['keys'] as List?)?.whereType<String>().toList();
    final includePayload = args['include_payload'] as bool? ?? false;

    final seriesArgs = <Object?>[from, to];
    var seriesWhere = 'date >= ? AND date <= ?';
    if (keys != null && keys.isNotEmpty) {
      final placeholders = List.filled(keys.length, '?').join(',');
      seriesWhere += ' AND key IN ($placeholders)';
      seriesArgs.addAll(keys);
    }
    final seriesRows = await _safeQuery(
      db,
      'metric_series',
      where: seriesWhere,
      whereArgs: seriesArgs,
      orderBy: 'date ASC, key ASC',
      limit: kMcpMaxRowLimit,
    );

    final daily = includePayload
        ? [
            for (final r in await _safeQuery(
              db,
              'day_result',
              where: 'day_id >= ? AND day_id <= ?',
              whereArgs: [from, to],
              orderBy: 'day_id ASC, algo_version DESC',
              limit: 500,
            ))
              {
                'day_id': r['day_id'],
                'algo_version': r['algo_version'],
                'partial': r['partial'],
                'payload': _tryDecode(r['payload_json'] as String?),
              },
          ]
        : await _safeQuery(
            db,
            'v_daily',
            where: 'date >= ? AND date <= ?',
            whereArgs: [from, to],
            orderBy: 'date ASC',
            limit: 1000,
          );

    return {
      'from': from,
      'to': to,
      'days': daily,
      'metric_series': seriesRows,
    };
  }

  Future<Map<String, Object?>> _toolWorkouts(Map<String, dynamic> args) async {
    final db = await _readonlyDb();
    final limit = ((args['limit'] as num?)?.toInt() ?? 100).clamp(1, 1000);
    final includeRoutes = args['include_routes'] as bool? ?? false;
    final includeSplits = args['include_splits'] as bool? ?? true;
    final includeStrength = args['include_strength_sets'] as bool? ?? true;
    final from = args['from'] as String?;
    final to = args['to'] as String?;

    String? where;
    final whereArgs = <Object?>[];
    final clauses = <String>[];
    if (from != null) {
      final dt = DateTime.tryParse(from);
      if (dt != null) {
        clauses.add('start_ts >= ?');
        whereArgs.add(dt.millisecondsSinceEpoch ~/ 1000);
      }
    }
    if (to != null) {
      final dt = DateTime.tryParse(to);
      if (dt != null) {
        final end = DateTime(dt.year, dt.month, dt.day + 1);
        clauses.add('start_ts < ?');
        whereArgs.add(end.millisecondsSinceEpoch ~/ 1000);
      }
    }
    if (clauses.isNotEmpty) where = clauses.join(' AND ');

    final sessions = await _safeQuery(
      db,
      'sessions',
      where: where,
      whereArgs: whereArgs.isEmpty ? null : whereArgs,
      orderBy: 'start_ts DESC',
      limit: limit,
    );

    final out = <Map<String, Object?>>[];
    for (final s in sessions) {
      final id = '${s['id']}';
      final item = Map<String, Object?>.from(s);
      if (includeSplits) {
        item['splits'] = await _safeQuery(
          db,
          'workout_split',
          where: 'session_id = ?',
          whereArgs: [id],
          orderBy: 'km ASC',
        );
      }
      if (includeStrength) {
        item['strength_sets'] = await _safeQuery(
          db,
          'strength_set',
          where: 'session_id = ?',
          whereArgs: [id],
          orderBy: 'seq ASC',
        );
      }
      if (includeRoutes) {
        item['route'] = await _safeQuery(
          db,
          'workout_route',
          where: 'session_id = ?',
          whereArgs: [id],
          orderBy: 'seq ASC',
          limit: kMcpMaxRowLimit,
        );
      }
      out.add(item);
    }

    return {
      'count': out.length,
      'workouts': out,
    };
  }

  Future<Map<String, Object?>> _toolSleepHistory(
      Map<String, dynamic> args) async {
    final db = await _readonlyDb();
    final today = todayLabel();
    final days = ((args['days'] as num?)?.toInt() ?? 30).clamp(1, 3650);
    final from = args['from'] as String? ?? _shiftDate(today, -(days - 1));
    final to = args['to'] as String? ?? today;
    return {
      'from': from,
      'to': to,
      'daily': await _safeQuery(
        db,
        'v_daily',
        where: 'date >= ? AND date <= ?',
        whereArgs: [from, to],
        orderBy: 'date ASC',
        limit: 500,
      ),
      'hypnogram': await _safeQuery(
        db,
        'v_hypnogram',
        where: 'date >= ? AND date <= ?',
        whereArgs: [from, to],
        orderBy: 'date ASC',
        limit: kMcpMaxRowLimit,
      ),
      'naps': await _safeQuery(
        db,
        'sleep_nap',
        where: 'day_id >= ? AND day_id <= ?',
        whereArgs: [from, to],
        orderBy: 'start_ts ASC',
        limit: 500,
      ),
      'overrides': await _safeQuery(
        db,
        'sleep_override',
        where: 'day_id >= ? AND day_id <= ?',
        whereArgs: [from, to],
        orderBy: 'day_id ASC',
        limit: 500,
      ),
    };
  }

  Future<Map<String, Object?>> _toolJournal(Map<String, dynamic> args) async {
    final db = await _readonlyDb();
    final limit = ((args['limit'] as num?)?.toInt() ?? 200).clamp(1, 2000);
    final from = args['from'] as String?;
    final to = args['to'] as String?;
    String? where;
    final whereArgs = <Object?>[];
    if (from != null && to != null) {
      where = 'day_id >= ? AND day_id <= ?';
      whereArgs.addAll([from, to]);
    }
    return {
      'entries': await _safeQuery(
        db,
        'journal',
        where: where,
        whereArgs: whereArgs.isEmpty ? null : whereArgs,
        orderBy: 'day_id DESC',
        limit: limit,
      ),
      'metrics': await _safeQuery(
        db,
        'journal_metric',
        orderBy: 'day_id DESC',
        limit: limit,
      ),
      'field_definitions': await _safeQuery(db, 'journal_field_def', limit: 200),
    };
  }

  Future<Map<String, Object?>> _toolLabs() async {
    final db = await _readonlyDb();
    return {
      'results': await _safeQuery(db, 'lab_result', limit: 2000),
      'marker_definitions': await _safeQuery(db, 'lab_marker_def', limit: 500),
    };
  }

  Future<Map<String, Object?>> _toolHealthEvents(
      Map<String, dynamic> args) async {
    final db = await _readonlyDb();
    final limit = 500;
    return {
      'cycle_logs': await _safeQuery(db, 'cycle_log', limit: limit),
      'cycle_symptoms': await _safeQuery(db, 'cycle_symptom', limit: limit),
      'ecg_readings': await _safeQuery(db, 'v_ecg_readings', limit: limit),
      'breathing_sessions':
          await _safeQuery(db, 'breathing_session', limit: limit),
      'activity_suggestions':
          await _safeQuery(db, 'activity_suggestions', limit: limit),
      'workout_suggestions':
          await _safeQuery(db, 'workout_suggestions', limit: limit),
    };
  }

  Future<Map<String, Object?>> _toolAlarms() async {
    final prefs = await SharedPreferences.getInstance();
    final db = await _readonlyDb();
    final alarmsJson = prefs.getString('alarms_list_v2');
    return {
      'alarms': alarmsJson != null ? _tryDecode(alarmsJson) : const [],
      'sync_system': prefs.getBool('alarm_sync_system') ?? false,
      'shake_to_stop': prefs.getBool('alarm_shake_to_stop') ?? false,
      'hard_dismiss': prefs.getBool('alarm_hard_dismiss') ?? true,
      'recheck_no_movement': prefs.getBool('alarm_recheck_no_movement') ?? true,
      'last_shake_watch': prefs.getString('alarm_shake_last'),
      'last_recheck': prefs.getString('alarm_recheck_last'),
      'fired_at_epoch': prefs.getInt('alarm_fired_at'),
      'armed_epoch': prefs.getInt('alarm_epoch'),
      'schedule_table': await _safeQuery(db, 'alarm_schedule', limit: 50),
    };
  }

  static Object? _tryDecode(String? s) {
    if (s == null || s.isEmpty) return null;
    try {
      return jsonDecode(s);
    } catch (_) {
      return s;
    }
  }

  static String _shiftDate(String dayId, int deltaDays) {
    final d = DateTime.tryParse(dayId);
    if (d == null) return dayId;
    return dayLabelOf(DateTime(d.year, d.month, d.day + deltaDays, 12));
  }
}

class _RpcError implements Exception {
  final int code;
  final String message;
  const _RpcError(this.code, this.message);
}
