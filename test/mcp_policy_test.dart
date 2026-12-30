import 'package:flutter_test/flutter_test.dart';
import 'package:openstrap_edge/mcp/mcp_policy.dart';

void main() {
  group('MCP bearer & redaction', () {
    test('generateMcpToken creates unique 64-char hex tokens', () {
      final a = generateMcpToken();
      final b = generateMcpToken();
      expect(a, hasLength(64));
      expect(b, hasLength(64));
      expect(a, isNot(equals(b)));
      expect(RegExp(r'^[0-9a-f]{64}$').hasMatch(a), isTrue);
    });

    test('verifyBearerHeader checks scheme and constant-time equality', () {
      final token = generateMcpToken();
      expect(verifyBearerHeader('Bearer $token', token), isTrue);
      expect(verifyBearerHeader('bearer $token', token), isTrue);
      expect(verifyBearerHeader('Bearer wrong', token), isFalse);
      expect(verifyBearerHeader('Basic $token', token), isFalse);
      expect(verifyBearerHeader(null, token), isFalse);
      expect(verifyBearerHeader('Bearer $token', ''), isFalse);
    });

    test('redactSettings masks credentials and preserves normal prefs', () {
      final redacted = redactSettings({
        'units': 'metric',
        'coach.api_key': 'sk-secret',
        'strava.refresh_token': 'rt-123',
        'account.password': 'pw',
        'mcp.token': 'abc',
        'alarm_hard_dismiss': true,
      });
      expect(redacted['units'], 'metric');
      expect(redacted['alarm_hard_dismiss'], true);
      expect(redacted['coach.api_key'], '[redacted]');
      expect(redacted['strava.refresh_token'], '[redacted]');
      expect(redacted['account.password'], '[redacted]');
      expect(redacted['mcp.token'], '[redacted]');
    });
  });

  group('MCP read-only SQL guard', () {
    test('allows SELECT and WITH queries and adds LIMIT when absent', () {
      expect(
        guardReadOnlySql('SELECT * FROM sessions', maxRows: 50),
        'SELECT * FROM (SELECT * FROM sessions) LIMIT 50',
      );
      expect(
        guardReadOnlySql('WITH x AS (SELECT 1) SELECT * FROM x LIMIT 10;'),
        'WITH x AS (SELECT 1) SELECT * FROM x LIMIT 10',
      );
    });

    test('blocks mutating keywords, comments, and multi-statements', () {
      expect(() => guardReadOnlySql('DELETE FROM sessions'), throwsA(isA<McpSqlError>()));
      expect(() => guardReadOnlySql('DROP TABLE sessions'), throwsA(isA<McpSqlError>()));
      expect(() => guardReadOnlySql('PRAGMA table_info(sessions)'), throwsA(isA<McpSqlError>()));
      expect(() => guardReadOnlySql('SELECT 1; SELECT 2'), throwsA(isA<McpSqlError>()));
      expect(() => guardReadOnlySql('SELECT 1 -- comment'), throwsA(isA<McpSqlError>()));
    });

    test('enforces allowRawTables toggle', () {
      expect(
        guardReadOnlySql('SELECT * FROM decoded_onehz LIMIT 5', allowRawTables: true),
        'SELECT * FROM decoded_onehz LIMIT 5',
      );
      expect(
        () => guardReadOnlySql('SELECT * FROM decoded_onehz LIMIT 5', allowRawTables: false),
        throwsA(isA<McpSqlError>()),
      );
    });

    test('allows banned words inside string literals', () {
      final q = guardReadOnlySql("SELECT * FROM sessions WHERE type = 'drop set' LIMIT 5");
      expect(q, contains("'drop set'"));
    });
  });
}
