// The coach's window on the web: a search, and reading one page.
//
// Two ways to search, picked by the provider the person already set up:
// - a Google Gemini key searches with Google, through Gemini's own search
//   grounding (one extra call on the same key, an answer plus its sources);
// - anything else, or a Gemini search that fails, reads DuckDuckGo's plain
//   HTML results, which needs no key at all.
//
// What leaves the phone is the query the model wrote and nothing else. The
// prompt tells it to keep that generic ("VO2 max norms men 18-25"), never the
// person's name or their own numbers.

import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:http/http.dart' as http;

import 'coach_config.dart';

/// The most of one page the model is handed.
const int kWebPageChars = 12000;

/// How many results a keyless search returns.
const int kWebResults = 6;

class CoachWeb {
  CoachWeb._();

  static const _agent =
      'Mozilla/5.0 (Linux; Android 14) AppleWebKit/537.36 (KHTML, like Gecko) '
      'Chrome/124.0 Mobile Safari/537.36';

  static const _timeout = Duration(seconds: 25);

  /// Whether [apiBase] is Google's Gemini endpoint.
  static bool isGemini(String apiBase) =>
      Uri.tryParse(apiBase)?.host == 'generativelanguage.googleapis.com';

  /// Search the web for [query]. Never throws: a failure comes back as a
  /// sentence the model can act on.
  static Future<String> search(
    String query, {
    required CoachConfig config,
    http.Client? client,
  }) async {
    final q = query.trim();
    if (q.isEmpty) return 'Give a search query.';
    final c = client ?? http.Client();
    try {
      if (isGemini(config.apiBase) && config.hasKey) {
        try {
          final g = await _gemini(q, config, c);
          if (g != null) return g;
        } catch (_) {/* fall through to the keyless search */}
      }
      return await _duckDuckGo(q, c);
    } catch (e) {
      return 'The web search did not go through ($e). Answer without it and '
          'say so.';
    } finally {
      if (client == null) c.close();
    }
  }

  /// Gemini with Google Search grounding: an answer written from the results,
  /// and the pages it came from.
  static Future<String?> _gemini(
      String q, CoachConfig config, http.Client c) async {
    var model = config.model.trim();
    if (model.isEmpty) return null;
    if (!model.startsWith('models/')) model = 'models/$model';
    final uri = Uri.parse(
        'https://generativelanguage.googleapis.com/v1beta/$model:generateContent');
    final resp = await c
        .post(uri,
            headers: {
              'x-goog-api-key': config.apiKey ?? '',
              'content-type': 'application/json',
            },
            body: jsonEncode({
              'contents': [
                {
                  'role': 'user',
                  'parts': [
                    {
                      'text': 'Search the web and report what reliable sources '
                          'say, with the exact figures, tables and ranges they '
                          'give, and who says it. Plain text, no advice.\n\n'
                          'Search: $q',
                    },
                  ],
                },
              ],
              'tools': [
                {'google_search': {}},
              ],
            }))
        .timeout(_timeout);
    if (resp.statusCode != 200) return null;
    final j = jsonDecode(utf8.decode(resp.bodyBytes));
    if (j is! Map) return null;
    final cands = j['candidates'];
    if (cands is! List || cands.isEmpty || cands.first is! Map) return null;
    final cand = cands.first as Map;
    final parts = (cand['content'] as Map?)?['parts'];
    final text = parts is List
        ? parts
            .map((p) => p is Map ? '${p['text'] ?? ''}' : '')
            .join()
            .trim()
        : '';
    if (text.isEmpty) return null;
    final sources = <String>[];
    final chunks = (cand['groundingMetadata'] as Map?)?['groundingChunks'];
    if (chunks is List) {
      for (final ch in chunks) {
        final web = ch is Map ? ch['web'] : null;
        if (web is Map && web['uri'] != null) {
          sources.add('${web['title'] ?? 'source'} — ${web['uri']}');
        }
      }
    }
    return [
      'WEB SEARCH (Google) for "$q":',
      text,
      if (sources.isNotEmpty) 'Sources:',
      for (var i = 0; i < sources.length && i < 8; i++) '${i + 1}. ${sources[i]}',
    ].join('\n');
  }

  /// DuckDuckGo's HTML results page: titles, links and snippets.
  static Future<String> _duckDuckGo(String q, http.Client c) async {
    final resp = await c
        .post(Uri.parse('https://html.duckduckgo.com/html/'),
            headers: {
              'user-agent': _agent,
              'content-type': 'application/x-www-form-urlencoded',
            },
            body: {'q': q})
        .timeout(_timeout);
    if (resp.statusCode != 200) {
      return 'The web search answered ${resp.statusCode}. Answer without it '
          'and say so.';
    }
    final results = parseDuckDuckGo(utf8.decode(resp.bodyBytes,
        allowMalformed: true));
    if (results.isEmpty) {
      return 'The web search for "$q" found nothing. Try other words once, '
          'or answer without it and say so.';
    }
    return [
      'WEB SEARCH for "$q" (read a page with read_web_page for more than the '
          'snippet):',
      for (var i = 0; i < results.length; i++)
        '${i + 1}. ${results[i].title} — ${results[i].url}\n'
            '   ${results[i].snippet}',
    ].join('\n');
  }

  /// The results on a DuckDuckGo HTML page. Public for tests.
  static List<({String title, String url, String snippet})> parseDuckDuckGo(
      String html) {
    final out = <({String title, String url, String snippet})>[];
    final link = RegExp(
        r'<a[^>]*class="result__a"[^>]*href="([^"]+)"[^>]*>([\s\S]*?)</a>');
    final snip = RegExp(r'class="result__snippet"[^>]*>([\s\S]*?)</a>');
    final links = link.allMatches(html).toList();
    final snips = snip.allMatches(html).toList();
    for (var i = 0; i < links.length && out.length < kWebResults; i++) {
      final url = _realUrl(_entities(links[i].group(1)!));
      if (url == null || url.contains('duckduckgo.com/y.js')) continue;
      out.add((
        title: _text(links[i].group(2)!),
        url: url,
        snippet: i < snips.length ? _text(snips[i].group(1)!) : '',
      ));
    }
    return out;
  }

  /// DuckDuckGo wraps each link in a redirect carrying it as `uddg`.
  static String? _realUrl(String href) {
    final abs = href.startsWith('//') ? 'https:$href' : href;
    final u = Uri.tryParse(abs);
    if (u == null) return null;
    final wrapped = u.queryParameters['uddg'];
    if (wrapped != null && wrapped.isNotEmpty) return wrapped;
    return u.hasScheme ? abs : null;
  }

  /// Read one web page as text: scripts, styles and tags stripped, cut at
  /// [kWebPageChars]. Only public http(s) addresses.
  static Future<String> readPage(String url, {http.Client? client}) async {
    const maxRedirects = 5;
    const maxBodyBytes = 2 * 1024 * 1024;
    var current = Uri.tryParse(url.trim());
    if (current == null ||
        !(current.scheme == 'https' || current.scheme == 'http')) {
      return 'That is not a web address.';
    }
    final c = client ?? http.Client();
    try {
      for (var hop = 0; hop <= maxRedirects; hop++) {
        if (await _isBlockedHost(current!.host)) {
          return 'Only public web pages can be read.';
        }
        final req = http.Request('GET', current)
          ..followRedirects = false
          ..headers['user-agent'] = _agent
          ..headers['accept'] = 'text/html,*/*';
        final streamed = await c.send(req).timeout(_timeout);
        if (streamed.statusCode >= 300 && streamed.statusCode < 400) {
          final loc = streamed.headers['location'];
          if (loc == null || loc.isEmpty || hop == maxRedirects) {
            return 'The page redirected too many times.';
          }
          final next = current.resolve(loc);
          if (!(next.scheme == 'https' || next.scheme == 'http')) {
            return 'Only public web pages can be read.';
          }
          current = next;
          continue;
        }
        if (streamed.statusCode != 200) {
          return 'The page answered ${streamed.statusCode}.';
        }
        final buf = BytesBuilder(copy: false);
        await for (final chunk in streamed.stream.timeout(_timeout)) {
          final remaining = maxBodyBytes - buf.length;
          if (remaining <= 0) break;
          if (chunk.length <= remaining) {
            buf.add(chunk);
          } else {
            buf.add(chunk.sublist(0, remaining));
            break;
          }
        }
        final type = streamed.headers['content-type'] ?? '';
        final body = utf8.decode(buf.takeBytes(), allowMalformed: true);
        final text = type.contains('html') || body.trimLeft().startsWith('<')
            ? pageText(body)
            : body.trim();
        if (text.isEmpty) return 'The page has no readable text.';
        return text.length <= kWebPageChars
            ? 'PAGE $current:\n$text'
            : 'PAGE $current (first $kWebPageChars characters):\n'
                '${text.substring(0, kWebPageChars)}…';
      }
      return 'The page redirected too many times.';
    } catch (e) {
      return 'The page could not be read ($e).';
    } finally {
      if (client == null) c.close();
    }
  }

  /// A page's readable text: no scripts, styles, navigation or tags, one
  /// line per block. Public for tests.
  static String pageText(String html) {
    var s = html.replaceAll(
        RegExp(r'<(script|style|noscript|svg|nav|footer|header|form)\b[\s\S]*?</\1>',
            caseSensitive: false),
        ' ');
    s = s.replaceAll(RegExp(r'<!--[\s\S]*?-->'), ' ');
    s = s.replaceAll(
        RegExp(r'<(br|/p|/div|/li|/tr|/h[1-6]|/section|/article)\b[^>]*>',
            caseSensitive: false),
        '\n');
    s = s.replaceAll(RegExp(r'<(td|th)\b[^>]*>', caseSensitive: false), ' | ');
    s = _entities(s.replaceAll(RegExp(r'<[^>]+>'), ' '));
    final lines = s
        .split('\n')
        .map((l) => l.replaceAll(RegExp(r'[ \t ]+'), ' ').trim())
        .where((l) => l.isNotEmpty && l != '|');
    return lines.join('\n');
  }

  static String _text(String html) =>
      _entities(html.replaceAll(RegExp(r'<[^>]+>'), ''))
          .replaceAll(RegExp(r'\s+'), ' ')
          .trim();

  static String _entities(String s) => s
      .replaceAll('&amp;', '&')
      .replaceAll('&quot;', '"')
      .replaceAll('&#x27;', "'")
      .replaceAll('&#39;', "'")
      .replaceAll('&lt;', '<')
      .replaceAll('&gt;', '>')
      .replaceAll('&nbsp;', ' ')
      .replaceAllMapped(RegExp(r'&#(\d+);'), (m) {
        final code = int.tryParse(m.group(1)!);
        if (code == null || code < 0 || code > 0x10FFFF) return m.group(0)!;
        return String.fromCharCode(code);
      });

  static Future<bool> _isBlockedHost(String host) async {
    final h = host.toLowerCase();
    if (h.isEmpty || _privateHost(h)) return true;
    final clean = h.startsWith('[') && h.endsWith(']')
        ? h.substring(1, h.length - 1)
        : h;
    final literal = InternetAddress.tryParse(clean);
    if (literal != null) return _isPrivateAddress(literal);
    try {
      final addrs = await InternetAddress.lookup(clean).timeout(_timeout);
      if (addrs.isEmpty) return true;
      return addrs.any(_isPrivateAddress);
    } catch (_) {
      return true;
    }
  }

  static bool _isPrivateAddress(InternetAddress addr) {
    final b = addr.rawAddress;
    if (addr.type == InternetAddressType.IPv4 && b.length == 4) {
      return b[0] == 0 ||
          b[0] == 10 ||
          b[0] == 127 ||
          (b[0] == 169 && b[1] == 254) ||
          (b[0] == 172 && b[1] >= 16 && b[1] <= 31) ||
          (b[0] == 192 && b[1] == 168) ||
          (b[0] == 100 && b[1] >= 64 && b[1] <= 127) ||
          b[0] >= 224;
    }
    if (addr.type == InternetAddressType.IPv6 && b.length == 16) {
      // :: unspecified or ::1 loopback
      final prefixZero = b.take(15).every((x) => x == 0);
      if (prefixZero && (b[15] == 0 || b[15] == 1)) return true;
      // ::ffff:0:0/96 IPv4-mapped
      final isV4Mapped =
          b.take(10).every((x) => x == 0) && b[10] == 0xff && b[11] == 0xff;
      if (isV4Mapped) {
        final v4 = InternetAddress.fromRawAddress(
          Uint8List.fromList(b.sublist(12, 16)),
          type: InternetAddressType.IPv4,
        );
        return _isPrivateAddress(v4);
      }
      // fc00::/7 unique local, fe80::/10 link-local, ff00::/8 multicast
      if ((b[0] & 0xfe) == 0xfc) return true;
      if (b[0] == 0xfe && (b[1] & 0xc0) == 0x80) return true;
      if (b[0] == 0xff) return true;
      return false;
    }
    return true;
  }

  static bool _privateHost(String host) {
    final h = host.toLowerCase();
    if (h == 'localhost' || h.endsWith('.local') || h.endsWith('.localhost')) {
      return true;
    }
    final clean = h.startsWith('[') && h.endsWith(']')
        ? h.substring(1, h.length - 1)
        : h;
    final literal = InternetAddress.tryParse(clean);
    if (literal != null) return _isPrivateAddress(literal);
    // Catch alternate numeric IPv4 notations (decimal/hex/shortened like 127.1).
    if (RegExp(r'^(0x[0-9a-f]+|\d+)(\.(0x[0-9a-f]+|\d+)){0,3}$').hasMatch(clean)) {
      return true;
    }
    return false;
  }
}
