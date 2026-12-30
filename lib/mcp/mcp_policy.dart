// mcp_policy.dart — pure configuration, read-only SQL guard, secret redaction,
// and MCP protocol metadata for the local Locus MCP server.
//
// Zero dart:io server sockets and zero Flutter widget dependencies so all
// policy logic is unit-testable in isolation.

import 'dart:convert';
import 'dart:math';

/// Default localhost port for the on-device MCP server.
const int kMcpDefaultPort = 8765;

/// Maximum incoming HTTP request body size (bytes) for MCP JSON-RPC calls.
const int kMcpMaxBodyBytes = 1024 * 1024; // 1 MB

/// Default and maximum row counts returned by SQL / table queries.
const int kMcpDefaultRowLimit = 500;
const int kMcpMaxRowLimit = 5000;

/// Supported MCP protocol versions (newest first).
const List<String> kMcpProtocolVersions = [
  '2025-03-26',
  '2024-11-05',
];

/// Keys in SharedPreferences whose values must always be redacted when
/// `get_settings` returns settings over MCP.
const List<String> _kSecretKeySubstrings = [
  'api_key',
  'apikey',
  'password',
  'passwd',
  'secret',
  'access_token',
  'refresh_token',
  'auth_token',
  'bearer',
  'private_key',
  'credential',
  'session_token',
  'supabase.auth',
  'mcp.token',
  'strava.token',
  'strava.access',
  'strava.refresh',
  'strava.secret',
  'coach.key',
  'account.auth',
  'account.pass',
  'account.token',
  'helio_key',
];

/// Returns true if a settings key likely stores a secret/credential and should
/// be redacted in MCP responses.
bool isSensitiveSettingKey(String key) {
  final lower = key.toLowerCase();
  if (lower.endsWith('_token') || lower.endsWith('.token')) return true;
  for (final sub in _kSecretKeySubstrings) {
    if (lower.contains(sub)) return true;
  }
  return false;
}

/// Returns a copy of [settings] with sensitive keys masked.
Map<String, Object?> redactSettings(Map<String, Object?> settings) {
  final out = <String, Object?>{};
  final keys = settings.keys.toList()..sort();
  for (final k in keys) {
    out[k] = isSensitiveSettingKey(k) ? '[redacted]' : settings[k];
  }
  return out;
}

/// Generates a cryptographically secure 32-byte hex Bearer token.
String generateMcpToken() {
  final rng = Random.secure();
  final bytes = List<int>.generate(32, (_) => rng.nextInt(256));
  final buf = StringBuffer();
  for (final b in bytes) {
    buf.write(b.toRadixString(16).padLeft(2, '0'));
  }
  return buf.toString();
}

/// Constant-time string comparison to avoid timing leaks on Bearer token checks.
bool constantTimeEquals(String a, String b) {
  final ba = utf8.encode(a);
  final bb = utf8.encode(b);
  if (ba.length != bb.length) return false;
  var diff = 0;
  for (var i = 0; i < ba.length; i++) {
    diff |= ba[i] ^ bb[i];
  }
  return diff == 0;
}

/// Extracts and verifies an `Authorization: Bearer <token>` header.
bool verifyBearerHeader(String? header, String expectedToken) {
  if (header == null || expectedToken.isEmpty) return false;
  final trimmed = header.trim();
  const prefix = 'bearer ';
  if (trimmed.length <= prefix.length) return false;
  if (trimmed.substring(0, prefix.length).toLowerCase() != prefix) return false;
  final candidate = trimmed.substring(prefix.length).trim();
  return constantTimeEquals(candidate, expectedToken);
}

/// Immutable configuration for the local MCP server.
class McpConfig {
  final bool enabled;
  final int port;
  final bool allowLan;
  final bool allowRawTables;
  final String token;

  const McpConfig({
    this.enabled = false,
    this.port = kMcpDefaultPort,
    this.allowLan = false,
    this.allowRawTables = true,
    this.token = '',
  });

  String get bindAddress => allowLan ? '0.0.0.0' : '127.0.0.1';

  String get endpointUrl =>
      'http://${allowLan ? '127.0.0.1' : '127.0.0.1'}:$port/mcp';

  String endpointForHost(String host) => 'http://$host:$port/mcp';

  /// Validates that [value] is an unprivileged TCP port.
  static bool isValidPort(int value) => value >= 1024 && value <= 65535;

  McpConfig copyWith({
    bool? enabled,
    int? port,
    bool? allowLan,
    bool? allowRawTables,
    String? token,
  }) =>
      McpConfig(
        enabled: enabled ?? this.enabled,
        port: port ?? this.port,
        allowLan: allowLan ?? this.allowLan,
        allowRawTables: allowRawTables ?? this.allowRawTables,
        token: token ?? this.token,
      );

  /// Ready-to-paste client configuration JSON for Claude Desktop / Cursor / etc.
  String clientConfigJson({String? host}) {
    final url = endpointForHost(host ?? '127.0.0.1');
    final map = {
      'mcpServers': {
        'locus': {
          'url': url,
          'headers': {
            'Authorization': 'Bearer $token',
          },
        },
      },
    };
    return const JsonEncoder.withIndent('  ').convert(map);
  }
}

/// Exception thrown when an MCP SQL query violates the read-only guard.
class McpSqlError implements Exception {
  final String reason;
  const McpSqlError(this.reason);
  @override
  String toString() => reason;
}

const Set<String> _kBannedSqlKeywords = {
  'insert',
  'update',
  'delete',
  'drop',
  'alter',
  'create',
  'replace',
  'truncate',
  'attach',
  'detach',
  'pragma',
  'vacuum',
  'reindex',
  'analyze',
  'begin',
  'commit',
  'rollback',
  'savepoint',
  'release',
  'grant',
  'revoke',
  'trigger',
  'load_extension',
};

/// High-frequency / raw archive tables hidden when `allowRawTables` is false.
const Set<String> kMcpRawTables = {
  'decoded_onehz',
  'decoded_rr',
  'raw_archive',
  'raw_records',
  'samples',
  'events',
  'band_events',
  'ecg_raw_packet',
  'ecg_reading_packet',
  'substrate_archive',
};

/// Validates a SQL identifier (`[A-Za-z_][A-Za-z0-9_]*`).
bool isValidSqlIdentifier(String name) =>
    RegExp(r'^[A-Za-z_][A-Za-z0-9_]*$').hasMatch(name);

/// Strips SQL string literals and identifiers carefully, rejects comments,
/// multi-statements, and mutating/DDL keywords, and enforces a row limit.
String guardReadOnlySql(
  String rawSql, {
  int maxRows = kMcpDefaultRowLimit,
  bool allowRawTables = true,
}) {
  final trimmed = rawSql.trim();
  if (trimmed.isEmpty) {
    throw const McpSqlError('Query is empty.');
  }
  if (trimmed.contains('--') || trimmed.contains('/*') || trimmed.contains('*/')) {
    throw const McpSqlError('SQL comments are not allowed.');
  }
  // Allow one trailing semicolon only.
  final noTrail = trimmed.endsWith(';')
      ? trimmed.substring(0, trimmed.length - 1).trim()
      : trimmed;
  if (noTrail.isEmpty) {
    throw const McpSqlError('Query is empty.');
  }
  // Tokenize outside single-quoted string literals.
  final words = <String>[];
  var i = 0;
  while (i < noTrail.length) {
    final ch = noTrail[i];
    if (ch == "'") {
      i++;
      while (i < noTrail.length) {
        if (noTrail[i] == "'") {
          if (i + 1 < noTrail.length && noTrail[i + 1] == "'") {
            i += 2;
            continue;
          }
          i++;
          break;
        }
        i++;
      }
      continue;
    }
    if (ch == ';') {
      throw const McpSqlError('Only a single SQL statement is allowed.');
    }
    if (ch == '"') {
      final start = i + 1;
      i++;
      while (i < noTrail.length && noTrail[i] != '"') {
        i++;
      }
      words.add(noTrail.substring(start, i).toLowerCase());
      i++;
      continue;
    }
    if (RegExp(r'[A-Za-z_]').hasMatch(ch)) {
      final start = i;
      i++;
      while (i < noTrail.length && RegExp(r'[A-Za-z0-9_]').hasMatch(noTrail[i])) {
        i++;
      }
      words.add(noTrail.substring(start, i).toLowerCase());
      continue;
    }
    i++;
  }
  if (words.isEmpty) {
    throw const McpSqlError('Query contains no SQL keywords.');
  }
  final first = words.first;
  if (first != 'select' && first != 'with') {
    throw const McpSqlError('Only read-only SELECT or WITH queries are allowed.');
  }
  for (final w in words) {
    if (_kBannedSqlKeywords.contains(w)) {
      throw McpSqlError('Keyword "$w" is not allowed in read-only MCP queries.');
    }
    if (!allowRawTables && kMcpRawTables.contains(w)) {
      throw McpSqlError(
        'Raw table "$w" is blocked. Enable "Include raw sensor tables" in Integrations › MCP.',
      );
    }
  }
  final clamped = maxRows.clamp(1, kMcpMaxRowLimit);
  final hasLimit = words.contains('limit');
  return hasLimit ? noTrail : 'SELECT * FROM ($noTrail) LIMIT $clamped';
}

/// Complete MCP tool catalog exposed by the local Locus MCP server.
List<Map<String, Object?>> mcpToolDefinitions() => [
      {
        'name': 'get_overview',
        'description':
            'Returns a snapshot of the user profile, latest recovery/sleep/strain/readiness metrics, vitals, paired device status, and active alarms.',
        'inputSchema': {
          'type': 'object',
          'properties': {},
          'additionalProperties': false,
        },
      },
      {
        'name': 'list_tables',
        'description':
            'Lists all SQLite tables and views available in the Locus database along with their columns and row counts.',
        'inputSchema': {
          'type': 'object',
          'properties': {
            'include_counts': {
              'type': 'boolean',
              'description': 'Include exact row counts per table (default true).',
            },
          },
        },
      },
      {
        'name': 'query_sql',
        'description':
            'Runs a read-only SELECT or WITH SQL query against the Locus SQLite database. Supports querying any table or view (including history, workouts, routes, sleep, labs, journal, and raw sensor tables when enabled).',
        'inputSchema': {
          'type': 'object',
          'properties': {
            'sql': {
              'type': 'string',
              'description': 'A single read-only SELECT or WITH SQLite query.',
            },
            'limit': {
              'type': 'integer',
              'description':
                  'Row cap (1-$kMcpMaxRowLimit, default $kMcpDefaultRowLimit).',
            },
          },
          'required': ['sql'],
        },
      },
      {
        'name': 'get_table_rows',
        'description':
            'Reads paginated rows from any single table or view in the Locus database.',
        'inputSchema': {
          'type': 'object',
          'properties': {
            'table': {
              'type': 'string',
              'description': 'Table or view name from list_tables.',
            },
            'limit': {'type': 'integer'},
            'offset': {'type': 'integer'},
            'order_by': {
              'type': 'string',
              'description': 'Optional column name to sort by.',
            },
            'descending': {
              'type': 'boolean',
              'description': 'Sort descending when order_by is set.',
            },
          },
          'required': ['table'],
        },
      },
      {
        'name': 'get_settings',
        'description':
            'Returns all Locus app settings (SharedPreferences with secrets redacted), alarm configuration, units, clock format, and profile settings.',
        'inputSchema': {
          'type': 'object',
          'properties': {},
          'additionalProperties': false,
        },
      },
      {
        'name': 'get_history',
        'description':
            'Returns daily metrics history (metric_series and day_result summaries) for a date range or trailing number of days.',
        'inputSchema': {
          'type': 'object',
          'properties': {
            'from': {
              'type': 'string',
              'description': 'Start date YYYY-MM-DD (inclusive).',
            },
            'to': {
              'type': 'string',
              'description': 'End date YYYY-MM-DD (inclusive).',
            },
            'days': {
              'type': 'integer',
              'description': 'Trailing days to fetch if from is omitted (default 30).',
            },
            'keys': {
              'type': 'array',
              'items': {'type': 'string'},
              'description': 'Optional filter list of metric_series keys.',
            },
            'include_payload': {
              'type': 'boolean',
              'description': 'Include parsed day_result JSON payload (default false).',
            },
          },
        },
      },
      {
        'name': 'get_workouts',
        'description':
            'Returns workout sessions with strain, HR, duration, distance, calories, splits, strength sets, and optional GPS route points.',
        'inputSchema': {
          'type': 'object',
          'properties': {
            'from': {'type': 'string', 'description': 'Start date YYYY-MM-DD.'},
            'to': {'type': 'string', 'description': 'End date YYYY-MM-DD.'},
            'limit': {'type': 'integer', 'description': 'Max sessions (default 100).'},
            'include_routes': {
              'type': 'boolean',
              'description': 'Include workout_route GPS coordinates (default false).',
            },
            'include_splits': {'type': 'boolean'},
            'include_strength_sets': {'type': 'boolean'},
          },
        },
      },
      {
        'name': 'get_sleep_history',
        'description':
            'Returns sleep sessions, hypnogram/stage summaries, naps, and manual sleep window overrides.',
        'inputSchema': {
          'type': 'object',
          'properties': {
            'from': {'type': 'string'},
            'to': {'type': 'string'},
            'days': {'type': 'integer', 'description': 'Default 30.'},
          },
        },
      },
      {
        'name': 'get_journal',
        'description':
            'Returns journal tags, numeric journal metrics, and field definitions.',
        'inputSchema': {
          'type': 'object',
          'properties': {
            'from': {'type': 'string'},
            'to': {'type': 'string'},
            'limit': {'type': 'integer'},
          },
        },
      },
      {
        'name': 'get_labs',
        'description': 'Returns all stored lab results and biomarker definitions.',
        'inputSchema': {
          'type': 'object',
          'properties': {},
          'additionalProperties': false,
        },
      },
      {
        'name': 'get_health_events',
        'description':
            'Returns cycle logs, cycle symptoms, ECG reading metadata, breathing sessions, and nutrition entries.',
        'inputSchema': {
          'type': 'object',
          'properties': {
            'days': {'type': 'integer', 'description': 'Default 90.'},
          },
        },
      },
      {
        'name': 'get_alarms',
        'description':
            'Returns all configured alarms, schedule entries, smart wake/dismiss settings, and recent alarm shake/recheck telemetry.',
        'inputSchema': {
          'type': 'object',
          'properties': {},
          'additionalProperties': false,
        },
      },
    ];

/// Static MCP resource catalog exposed by `resources/list`.
List<Map<String, Object?>> mcpResourceDefinitions() => const [
      {
        'uri': 'locus://overview',
        'name': 'Locus Overview',
        'description': 'Profile, latest metrics, device info, and alarms.',
        'mimeType': 'application/json',
      },
      {
        'uri': 'locus://settings',
        'name': 'Locus Settings',
        'description': 'All app settings (secrets redacted).',
        'mimeType': 'application/json',
      },
      {
        'uri': 'locus://schema',
        'name': 'Database Schema',
        'description': 'All SQLite tables, views, columns, and row counts.',
        'mimeType': 'application/json',
      },
      {
        'uri': 'locus://alarms',
        'name': 'Alarms',
        'description': 'All alarms, schedules, and wake-guard settings.',
        'mimeType': 'application/json',
      },
    ];
