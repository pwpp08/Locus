// CoachEngine — the agentic core. Talks to an OpenAI-compatible provider directly
// (BYOK), runs a tool-calling loop over read-only data tools + a plot tool + action
// tools (writes require user confirmation), and streams items back to the UI.
//
// Data flow: user asks → model calls data tools (we read via the LocalRepository
// seam) → model reasons → optionally calls render with a figure →
// optionally proposes an action (we confirm) → model returns the final text.
//
// CLOUD EXCISED: the data tools used to hit the authed backend via ApiClient. They
// now go through LocalRepository (lib/data/local_repository.dart) — the same
// surface, implemented on-device by the future analytics re-layer. The LLM call
// itself still uses `http` directly (BYOK, the user's own provider — not our backend).

import 'dart:convert';
import 'dart:io';
import 'dart:math';
import 'package:flutter/foundation.dart';
import 'package:http/http.dart' as http;
import 'package:path_provider/path_provider.dart';

import '../data/day_label.dart';
import '../data/db.dart';
import '../data/local_repository.dart';
import '../state/illness_mode.dart' show IllnessMode;
import '../models/payloads.dart' show todayHeadlineOf;
import 'coach_a2ui.dart';
import 'coach_actions.dart';
import 'coach_files.dart';
import 'coach_health.dart';
import 'coach_intraday.dart';
import 'coach_model_router.dart';
import 'workout_plan.dart';
import 'coach_chat_completions.dart';
import 'coach_sent.dart';
import 'coach_config.dart';
import 'coach_db.dart';
import 'coach_prompt.dart';
import 'coach_figure_spec.dart';
import 'coach_memory.dart';
import 'coach_recent.dart';
import 'coach_responses.dart';
import 'coach_web.dart';
import 'coach_style.dart';

// ── value types ──────────────────────────────────────────────────────────────

/// A figure the model built from data it fetched; the app renders it animated.
class ChartSpec {
  final String type; // 'bar' | 'line' | 'area'
  final String title;
  final List<String> xLabels;
  final List<ChartSeries> series;
  final String unit;
  final String? note;
  ChartSpec({
    required this.type,
    required this.title,
    required this.xLabels,
    required this.series,
    this.unit = '',
    this.note,
  });

  // Some OpenAI-compatible models (e.g. minimax via NVIDIA NIM) wrap array params
  // as {"item":[...]} and emit numbers as strings. Be liberal in what we accept.
  static List<dynamic> _asList(dynamic v) {
    if (v is List) return v;
    if (v is Map && v['item'] is List) return v['item'] as List;
    if (v is Map && v['items'] is List) return v['items'] as List;
    return const [];
  }

  static double? _asNum(dynamic v) {
    if (v == null) return null;
    if (v is num) return v.toDouble();
    if (v is String) {
      final d = double.tryParse(v.trim());
      if (d != null) return d;
      // tolerate "62 ms", units glued on, etc. — take the first number found.
      final m = RegExp(r'-?\d+(\.\d+)?').firstMatch(v);
      return m == null ? null : double.tryParse(m.group(0)!);
    }
    if (v is Map) return _asNum(v['value'] ?? v['y'] ?? v['v']); // {value:62}/{y:62}
    return null;
  }

  Map<String, dynamic> toJson() => {
        'type': type, 'title': title, 'x_labels': xLabels, 'unit': unit, 'note': note,
        'series': series.map((s) => {'name': s.name, 'values': s.values}).toList(),
      };

  static ChartSpec? tryParse(Map<String, dynamic> j) {
    try {
      final rawSeries = _asList(j['series']);
      final series = rawSeries.whereType<Map>().map((s) {
        final vals = _asList(s['values'] ?? s['data'] ?? s['y']).map(_asNum).toList();
        return ChartSeries(name: (s['name'] ?? s['label'] ?? '').toString(), values: vals);
      }).where((s) => s.values.any((v) => v != null)).toList(); // drop all-null series
      if (series.isEmpty) return null;
      final xs = _asList(j['x_labels'] ?? j['labels'] ?? j['x']).map((e) => '$e').toList();
      return ChartSpec(
        type: (j['type'] ?? 'bar').toString(),
        title: (j['title'] ?? '').toString(),
        xLabels: xs,
        series: series,
        unit: (j['unit'] ?? j['y_unit'] ?? '').toString(),
        note: j['note']?.toString(),
      );
    } catch (_) {
      return null;
    }
  }
}

class ChartSeries {
  final String name;
  final List<double?> values;
  ChartSeries({required this.name, required this.values});
}

/// A write the model wants to perform — surfaced to the user for confirmation.
class ActionRequest {
  final String tool;
  final String title;     // e.g. "Log a period"
  final String summary;   // human description of exactly what will happen
  final Map<String, dynamic> args;
  ActionRequest({required this.tool, required this.title, required this.summary, required this.args});
}

/// A question the coach put to the person as a card, with its choices.
class AskRequest {
  final String id;
  final String question;
  final List<String> options;
  final bool multi;
  const AskRequest(this.id, this.question, this.options, this.multi);
}

/// What the person answered: the options they picked, or their own words
/// ([other]) instead.
class AskAnswer {
  final List<String> picks;
  final String? other;
  const AskAnswer(this.picks, {this.other});
}

/// One rendered chat item.
enum CoachItemKind { user, assistant, chart, render, error }

class CoachItem {
  final CoachItemKind kind;
  final String? text;
  final ChartSpec? chart;
  /// Generic render spec ({type, title?, ...payload}) drawn by [CoachRender].
  final Map<String, dynamic>? render;

  /// An answer's suggested replies: what the person might say next.
  final List<String> replies;

  /// A sent message's attached documents, as chips ([CoachFile.toChip]).
  final List<Map<String, Object?>> files;

  /// Which model answered, as a short label ("Flash"); set only while Auto
  /// model choice is on.
  final String? model;
  CoachItem.user(this.text, {this.files = const []}) : kind = CoachItemKind.user, chart = null, render = null, replies = const [], model = null;
  CoachItem.assistant(this.text, {this.replies = const [], this.model}) : kind = CoachItemKind.assistant, chart = null, render = null, files = const [];
  CoachItem.error(this.text) : kind = CoachItemKind.error, chart = null, render = null, replies = const [], files = const [], model = null;
  CoachItem.chart(this.chart) : kind = CoachItemKind.chart, text = null, render = null, replies = const [], files = const [], model = null;
  CoachItem.render(this.render) : kind = CoachItemKind.render, text = null, chart = null, replies = const [], files = const [], model = null;

  Map<String, dynamic> toJson() => {
        'kind': kind.name, 'text': text, 'chart': chart?.toJson(), 'render': render,
        if (replies.isNotEmpty) 'replies': replies,
        if (files.isNotEmpty) 'files': files,
        if (model != null) 'model': model,
      };

  static CoachItem fromJson(Map<String, dynamic> j) {
    final k = j['kind'];
    if (k == 'chart' && j['chart'] is Map) {
      final c = ChartSpec.tryParse((j['chart'] as Map).cast<String, dynamic>());
      if (c != null) return CoachItem.chart(c);
    }
    if (k == 'render' && j['render'] is Map) {
      return CoachItem.render((j['render'] as Map).cast<String, dynamic>());
    }
    final t = j['text']?.toString();
    if (k == 'user') {
      return CoachItem.user(t, files: [
        for (final f in (j['files'] as List?) ?? const [])
          if (f is Map) f.cast<String, Object?>(),
      ]);
    }
    if (k == 'error') return CoachItem.error(t);
    final saved = [
      for (final r in (j['replies'] as List?) ?? const []) r.toString(),
    ];
    // An answer saved before its replies line could be read (the model left
    // off `replies:`) still carries it as text: take it off now.
    if (saved.isEmpty && t != null) {
      final (body, replies) = splitReplies(t);
      if (replies.isNotEmpty) return CoachItem.assistant(body, replies: replies, model: j['model'] as String?);
    }
    return CoachItem.assistant(t, replies: saved, model: j['model'] as String?);
  }
}

/// The line an answer ends with to suggest replies:
/// `[[replies: one | two | three]]`.
final _repliesTag = RegExp(r'\[\[\s*replies\s*:([\s\S]*?)\]\]', caseSensitive: false);

/// The same line with its `replies:` dropped, which models do: only taken as
/// the very end of an answer, so a `[[…]]` inside the prose is left alone.
final _bareRepliesTail = RegExp(r'\[\[([^\[\]]*)\]\]\s*$');

/// [content] without its replies line, and the replies it suggested: three
/// at most, each short, none empty.
(String, List<String>) splitReplies(String content) {
  final found = _repliesTag.allMatches(content).toList();
  final String body;
  final String list;
  if (found.isNotEmpty) {
    body = content.replaceAll(_repliesTag, '').trim();
    list = found.last.group(1)!;
  } else if (_bareRepliesTail.firstMatch(content) case final m?) {
    body = content.substring(0, m.start).trim();
    list = m.group(1)!;
  } else {
    return (content, const []);
  }
  final replies = [
    for (final r in list.split('|'))
      if (r.trim().isNotEmpty && r.trim().length <= 60) r.trim(),
  ].take(3).toList();
  return (body, replies);
}

/// What to show of an answer still arriving: everything before its replies
/// line, which may be only half there yet.
String withoutRepliesTail(String text) {
  final i = text.indexOf('[[');
  return i < 0 ? text : text.substring(0, i).trimRight();
}

/// A picture the user attached to one message: its bytes and media type.
class CoachImage {
  final String mime;
  final Uint8List bytes;
  const CoachImage(this.mime, this.bytes);

  /// The most one picture may weigh. The picker already scales a photo down
  /// to far less; this refuses an original nobody scaled.
  static const int maxBytes = 1500 * 1024;

  String get dataUrl => 'data:$mime;base64,${base64Encode(bytes)}';
}

/// What stands in a stored message for a picture that was sent with it.
const String kCoachImageNote = '[a picture was attached to this message]';

/// How many pictured messages keep their pictures for follow-up questions.
const int kCoachKeptImages = 2;

/// Lightweight index entry for a saved chat session (for the history list).
class CoachSessionMeta {
  final String id;
  final String title;
  final int updatedAt; // ms since epoch
  final String preview;
  CoachSessionMeta(this.id, this.title, this.updatedAt, this.preview);
  Map<String, dynamic> toJson() => {'id': id, 'title': title, 'updatedAt': updatedAt, 'preview': preview};
  static CoachSessionMeta fromJson(Map<String, dynamic> j) => CoachSessionMeta(
        (j['id'] ?? '').toString(), (j['title'] ?? '').toString(),
        (j['updatedAt'] as num?)?.toInt() ?? 0, (j['preview'] ?? '').toString());
}

// ── engine ───────────────────────────────────────────────────────────────────

class CoachEngine {
  final CoachConfig config;
  final LocalRepository api;
  final String storageKey; // per-user, so accounts don't share a transcript
  final http.Client _http;

  /// Count of [send] calls currently inside their provider call(s). A local
  /// model can take minutes to answer, and the screen that started the call
  /// is routinely gone before it finishes — navigated away, or the app
  /// backgrounded and the route rebuilt. [dispose] must not close [_http]
  /// while this is above zero: doing so aborts whichever request(s) are still
  /// in flight out from under them, and the failure lands in a screen state
  /// (the caller's `mounted` checks) that no longer exists to show it — total
  /// silence instead of an answer or a real error. A plain bool here would
  /// under-count: if two `send` calls overlap, the first to finish would flip
  /// it false and let a requested dispose close the client on the second.
  int _sending = 0;

  /// Set by [requestDispose] when it is called while [_sending] is above
  /// zero. The actual close happens once the last overlapping [send]'s
  /// `finally` sees the count reach zero, not before.
  bool _disposeRequested = false;

  // OpenAI-format running history (system is added per-request) — the context we
  // resend every turn so the model remembers the conversation.
  final List<Map<String, dynamic>> _history = [];

  // Serializable display transcript (text bubbles + charts) shown in the UI.
  final List<CoachItem> transcript = [];

  final FigureBook _figures = FigureBook();

  /// Test seams for the history-trimming invariant. `_history` is private and
  /// the trim only runs deep inside the tool-calling loop, so there is no other
  /// way to pin the orphaned-`tool` edge case without a live provider.
  @visibleForTesting
  List<Map<String, dynamic>> get debugHistory => _history;

  @visibleForTesting
  void debugTrimHistory() => _trimHistory();

  // Current session identity (sessions are persisted per-user, many per user).
  String _sessionId = '';
  String _title = '';
  int _createdAt = 0;
  String get sessionId => _sessionId;

  final Random _rand = Random();
  static const List<String> _shenanigans = [
    'Reading your overnight RR…',
    'Doing the Banister math…',
    'Asking your heart rate a few questions…',
    'Decoding last night…',
    'Auditing 90 days of you…',
    'Letting the data confess…',
    'Lining up the z-scores…',
    'Chasing a hunch through your HRV…',
    'Pulling the thread…',
  ];

  CoachEngine({
    required this.config,
    required this.api,
    this.storageKey = 'anon',
    http.Client? client,
  }) : _http = client ?? http.Client();

  // ── prompt size ceilings ────────────────────────────────────────────────────
  //
  // The coach's tools read the on-device health database and every result is
  // resent, verbatim, on EVERY subsequent turn. Without a ceiling a model that
  // keeps widening its queries would eventually serialize the whole database
  // into a request bound for a third-party endpoint. Three bounds, all
  // independent of the provider's own context limit:
  //   • per tool result  — one query can't dominate the window;
  //   • rolling history  — the resent conversation is bounded in BYTES, not
  //     just in message count (60 × 16 KB was ~1 MB);
  //   • per request      — a hard fail-closed ceiling in [postChat].

  /// Max characters of any single tool result kept in the resent history.
  static const int kMaxToolResultChars = 16000;

  /// The ceiling for `get_ecg_reading` alone.
  ///
  /// The bound above exists because the MODEL widens its own queries — it can
  /// keep asking `run_sql` for more until one result dominates the window.
  /// `get_ecg_reading` is not that shape: it is a bound lookup of ONE reading
  /// by id, and its size is decided by the band (a completed reading is 30 s
  /// at 100 Hz), not by the model. Clipping it would not restrain a model, it
  /// would only decimate a waveform to make room for the prose describing it.
  static const int kMaxEcgToolResultChars = 24000;

  /// Max characters of running history resent on each turn.
  static const int kMaxHistoryChars = 120000;

  /// Hard ceiling on one serialized provider request body.
  static const int kMaxRequestBytes = 400 * 1024;

  static int _capFor(String tool) =>
      tool == 'get_ecg_reading' ? kMaxEcgToolResultChars : kMaxToolResultChars;

  static String _clipToolResult(String s, String tool) {
    final cap = _capFor(tool);
    return s.length <= cap
        ? s
        : '${s.substring(0, cap)}…(truncated — narrow the query)';
  }

  int _historyChars() {
    var n = 0;
    for (final m in _history) {
      n += jsonEncode(m).length - attachedChars(m['content']);
    }
    return n;
  }

  /// Bound the resent history in bytes, dropping WHOLE turns from the oldest
  /// end so a `tool` message never outlives the assistant turn whose
  /// `tool_calls` it answers (providers 400 on an orphaned tool message).
  void _trimHistory() {
    if (_history.any((message) => message.containsKey('_responses_output'))) {
      // Responses reasoning and function calls form one ordered continuation.
      // Keep the current user turn intact, including opaque reasoning items.
      while (_historyChars() > kMaxHistoryChars) {
        final nextTurn = _history.indexWhere((m) => m['role'] == 'user', 1);
        if (nextTurn < 0) {
          throw CoachException(
            'This turn exceeded the conversation size limit. '
            'Start a new chat or ask a narrower question.',
          );
        }
        _history.removeRange(0, nextTurn);
      }
      return;
    }
    while (_historyChars() > kMaxHistoryChars && _history.length > 1) {
      _history.removeAt(0);
      while (_history.length > 1 && _history.first['role'] != 'user') {
        _history.removeAt(0);
      }
    }
    // Both loops stop at `length > 1`, so one turn larger than the whole budget
    // can strand a lone `tool` at the head: [assistant(tool_calls), tool] drops
    // the assistant and then has nothing left to pair with. That orphan is the
    // exact shape this method exists to prevent, and providers 400 on it, so
    // enforce the invariant unconditionally rather than as a side effect of the
    // loop bounds.
    while (_history.isNotEmpty && _history.first['role'] == 'tool') {
      _history.removeAt(0);
    }
  }

  void reset() { _history.clear(); transcript.clear(); _figures.clear(); }
  bool get hasHistory => _history.isNotEmpty;

  Future<Directory> _dir() => getApplicationDocumentsDirectory();
  Future<File> _sessionFile(String id) async => File('${(await _dir()).path}/coach_s_${storageKey}_$id.json');
  Future<File> _indexFile() async => File('${(await _dir()).path}/coach_idx_$storageKey.json');
  String _newId() => '${DateTime.now().millisecondsSinceEpoch}';

  /// All saved sessions for this user, most recent first.
  Future<List<CoachSessionMeta>> listSessions() => sessionsFor(storageKey);

  /// [listSessions] without an engine: the history sheet opened from AI
  /// settings, where no chat is running.
  static Future<List<CoachSessionMeta>> sessionsFor(String storageKey) async {
    try {
      final f = File('${(await getApplicationDocumentsDirectory()).path}'
          '/coach_idx_$storageKey.json');
      if (!await f.exists()) return [];
      final list = (jsonDecode(await f.readAsString()) as List)
          .map((e) => CoachSessionMeta.fromJson((e as Map).cast<String, dynamic>())).toList();
      list.sort((a, b) => b.updatedAt.compareTo(a.updatedAt));
      return list;
    } catch (_) {
      return [];
    }
  }

  /// On open: resume the most recent session, or start fresh if none.
  Future<void> restore() async {
    final metas = await listSessions();
    if (metas.isEmpty) {
      newSession();
      return;
    }
    await openSession(metas.first.id);
  }

  /// Start a brand-new conversation (not written to disk until first message).
  void newSession() {
    _sessionId = _newId();
    _title = '';
    _createdAt = 0;
    _history.clear();
    transcript.clear();
    _figures.clear();
  }

  /// Open a conversation with an answer the app already has (today's
  /// outlook): the coach's turn is shown, and the question it answers rides
  /// in the history so a follow-up has the context.
  void seedAnswer(String question, String answer, {String title = ''}) {
    _history
      ..add({'role': 'user', 'content': question})
      ..add({'role': 'assistant', 'content': answer});
    transcript.add(CoachItem.assistant(answer));
    if (_title.isEmpty) _title = title;
  }

  /// Takes the last question and everything after it back out of the
  /// conversation, for Answer again; returns the question, or null when
  /// there is none.
  String? takeBackLastTurn() {
    final t = transcript.lastIndexWhere((i) => i.kind == CoachItemKind.user);
    final h = _history.lastIndexWhere((m) => m['role'] == 'user');
    if (t < 0 || h < 0) return null;
    final content = _history[h]['content'];
    final question = content is String
        ? content
        : [
            for (final part in (content as List? ?? const []))
              if (part is Map && part['type'] == 'text') part['text'],
          ].join('\n');
    transcript.removeRange(t, transcript.length);
    _history.removeRange(h, _history.length);
    return question;
  }

  /// Load a specific session into the working set.
  Future<void> openSession(String id) async {
    try {
      final f = await _sessionFile(id);
      if (!await f.exists()) {
        newSession();
        return;
      }
      final j = jsonDecode(await f.readAsString()) as Map<String, dynamic>;
      _sessionId = id;
      _title = (j['title'] ?? '').toString();
      _createdAt = (j['createdAt'] as num?)?.toInt() ?? 0;
      _history
        ..clear()
        ..addAll(((j['history'] as List?) ?? const []).map((e) => (e as Map).cast<String, dynamic>()));
      transcript
        ..clear()
        ..addAll(((j['transcript'] as List?) ?? const [])
            .map((e) => CoachItem.fromJson((e as Map).cast<String, dynamic>())));
    } catch (_) {
      newSession();
    }
  }

  /// Persist the current session (caps history, updates the index).
  Future<void> persist() async {
    if (transcript.isEmpty) return;
    if (_sessionId.isEmpty) _sessionId = _newId();
    final now = DateTime.now().millisecondsSinceEpoch;
    if (_createdAt == 0) _createdAt = now;
    if (_title.isEmpty) _title = _deriveTitle();
    if (_history.length > 60) {
      // A message-count cut can orphan function results or reasoning state.
      // Advance to a complete user turn; keep an oversized current turn intact.
      final cut = _history.indexWhere(
        (m) => m['role'] == 'user',
        _history.length - 60,
      );
      if (cut > 0) _history.removeRange(0, cut);
    }
    try {
      final f = await _sessionFile(_sessionId);
      await f.writeAsString(jsonEncode({
        'title': _title, 'createdAt': _createdAt, 'updatedAt': now,
        'history': [for (final m in _history) withoutImages(m)],
        'transcript': transcript.map((e) => e.toJson()).toList(),
      }));
      await _updateIndex(_sessionId, _title, now, _preview());
    } catch (_) {}
  }

  Future<void> _updateIndex(String id, String title, int updatedAt, String preview) async {
    final metas = await listSessions();
    metas.removeWhere((m) => m.id == id);
    metas.insert(0, CoachSessionMeta(id, title, updatedAt, preview));
    final keep = metas.take(30).toList();
    for (final d in metas.skip(30)) {
      try {
        final f = await _sessionFile(d.id);
        if (await f.exists()) await f.delete();
      } catch (_) {}
    }
    try {
      final f = await _indexFile();
      await f.writeAsString(jsonEncode(keep.map((m) => m.toJson()).toList()));
    } catch (_) {}
  }

  /// Delete a session (and start fresh if it was the current one).
  Future<void> deleteSession(String id) async {
    await deleteSessionFor(storageKey, id);
    if (id == _sessionId) newSession();
  }

  /// [deleteSession] without an engine.
  static Future<void> deleteSessionFor(String storageKey, String id) async {
    final dir = (await getApplicationDocumentsDirectory()).path;
    try {
      final f = File('$dir/coach_s_${storageKey}_$id.json');
      if (await f.exists()) await f.delete();
    } catch (_) {}
    final metas = await sessionsFor(storageKey)..removeWhere((m) => m.id == id);
    try {
      final f = File('$dir/coach_idx_$storageKey.json');
      await f.writeAsString(jsonEncode(metas.map((m) => m.toJson()).toList()));
    } catch (_) {}
  }

  String _deriveTitle() {
    for (final it in transcript) {
      if (it.kind != CoachItemKind.user) continue;
      final t = (it.text ?? '').trim();
      if (t.isEmpty) continue;
      return t.length > 40 ? '${t.substring(0, 40)}…' : t;
    }
    return 'New chat';
  }

  String _preview() {
    for (final it in transcript.reversed) {
      final t = it.text?.trim();
      if (t != null && t.isNotEmpty) return t.length > 80 ? '${t.substring(0, 80)}…' : t;
    }
    return '';
  }

  /// True when [base]'s host is anthropic.com or one of its subdomains. A
  /// domain-boundary check, not endsWith('anthropic.com'), so a lookalike
  /// host (evil-anthropic.com) never receives the key in Anthropic headers.
  static bool _isAnthropicHost(String base) {
    final host = (Uri.tryParse(base)?.host ?? '').toLowerCase();
    return host == 'anthropic.com' || host.endsWith('.anthropic.com');
  }

  /// Live model list from the provider's /models endpoint (OpenAI-compatible).
  /// Static so Settings can probe an as-yet-unsaved base URL + key.
  static Future<List<String>> fetchModels(String apiBase, String apiKey) async {
    var b = apiBase.trim();
    while (b.endsWith('/')) {
      b = b.substring(0, b.length - 1);
    }
    // Anthropic's native Models API authenticates with x-api-key +
    // anthropic-version (a bearer token is rejected) and paginates with
    // has_more/last_id, but its response shape (data[].id) matches OpenAI's.
    final isAnthropic = _isAnthropicHost(b);
    final ids = <String>[];
    String? after;
    do {
      final uri = Uri.parse(isAnthropic
          ? '$b/models?limit=1000${after == null ? '' : '&after_id=$after'}'
          : '$b/models');
      final resp = await http.get(
        uri,
        headers: isAnthropic
            ? {'x-api-key': apiKey, 'anthropic-version': '2023-06-01'}
            : {'Authorization': 'Bearer $apiKey'},
      ).timeout(const Duration(seconds: 20));
      if (resp.statusCode != 200) {
        throw CoachException('Models request failed (${resp.statusCode}): ${_short(resp.body)}');
      }
      final j = jsonDecode(resp.body);
      final data = (j['data'] as List?) ?? const [];
      ids.addAll(data
          .map((e) => (e as Map)['id']?.toString() ?? '')
          .where((s) => s.isNotEmpty));
      after = (isAnthropic && j['has_more'] == true) ? j['last_id']?.toString() : null;
    } while (after != null);
    ids.sort();
    return ids;
  }

  static String _short(String s) => s.length > 200 ? s.substring(0, 200) : s;

  // LOCAL day label — the coach's SQL views (v_daily/v_metric/…) are keyed by
  // the device-local dates the derivation engine files days under, so "today"
  // must be local too (a UTC date here pointed the model one day back until
  // ~05:30 for a UTC+5:30 user).
  static String _today() => todayLabel();

  /// The local day label before [day].
  static String _dayBefore(String day) {
    final d = DateTime.parse(day);
    return dayLabelOf(DateTime(d.year, d.month, d.day - 1, 12));
  }

  /// Run one user turn. Emits items via [onItem]; reports the current tool via
  /// [onStatus]; asks the user to confirm writes via [confirm] (returns true to
  /// proceed). Returns when the model produces its final answer (or hits the cap).
  ///
  /// [images] stay in memory for the conversation, so a follow-up question
  /// can still look at the picture ("what about the second plate?"); only the
  /// newest [kCoachKeptImages] pictured messages keep theirs. They are never
  /// written to disk: a saved chat carries [kCoachImageNote] in their place.
  /// [shown] is what the user's own bubble reads when it should differ from
  /// [userText] (a long attached file is sent in full and shown by name).
  /// [figures] are attached charts, drawn under the question; their numbers
  /// are in [userText] and count as fetched for the model's own figures.
  Future<void> send(
    String userText, {
    required void Function(CoachItem) onItem,
    required void Function(String?) onStatus,
    required Future<bool> Function(ActionRequest) confirm,
    void Function(String delta)? onDelta,
    List<CoachImage> images = const [],
    List<CoachFile> files = const [],
    Future<AskAnswer?> Function(AskRequest)? ask,
    String? shown,
    List<Map<String, dynamic>> figures = const [],
  }) async {
    _sending++;
    try {
      await _send(userText,
          onItem: onItem,
          onStatus: onStatus,
          confirm: confirm,
          onDelta: onDelta,
          images: images,
          files: files,
          ask: ask,
          shown: shown,
          figures: figures);
    } finally {
      _dropOldImages();
      _sending--;
      if (_sending == 0 && _disposeRequested) dispose();
    }
  }

  Future<void> _send(
    String userText, {
    required void Function(CoachItem) onItem,
    required void Function(String?) onStatus,
    required Future<bool> Function(ActionRequest) confirm,
    void Function(String delta)? onDelta,
    List<CoachImage> images = const [],
    List<CoachFile> files = const [],
    Future<AskAnswer?> Function(AskRequest)? ask,
    String? shown,
    List<Map<String, dynamic>> figures = const [],
  }) async {
    void emit(CoachItem it) { transcript.add(it); onItem(it); }
    // A PDF goes as itself where the provider reads PDFs (OpenAI's Responses
    // API); everywhere else, and for every other kind, its extracted text.
    final native = config.api == CoachApi.responses
        ? [for (final f in files) if (f.pdfBytes != null) f]
        : const <CoachFile>[];
    final fileText = [
      for (final f in files)
        if (native.contains(f)) '--- ${f.name} (attached as a PDF) ---'
        else f.toModelText(),
    ];
    final asked = userText;
    if (fileText.isNotEmpty) userText = [userText, ...fileText].join('\n\n');
    for (final image in images) {
      if (image.bytes.length > CoachImage.maxBytes) {
        throw CoachException(
          'That picture is too large to send '
          '(${image.bytes.length ~/ 1024} KB; the limit is '
          '${CoachImage.maxBytes ~/ 1024} KB).',
        );
      }
    }
    emit(CoachItem.user(shown ?? asked,
        files: [for (final f in files) f.toChip()]));
    for (final f in figures) {
      emit(CoachItem.render(f));
    }
    if (figures.isNotEmpty) _figures.note(userText);
    _history.add({
      'role': 'user',
      'content': images.isEmpty && native.isEmpty
          ? userText
          : [
              {'type': 'text', 'text': userText},
              for (final image in images)
                {
                  'type': 'image_url',
                  'image_url': {'url': image.dataUrl},
                },
              for (final f in native)
                {
                  'type': 'file',
                  'file': {
                    'filename': f.name,
                    'file_data':
                        'data:application/pdf;base64,${base64Encode(f.pdfBytes!)}',
                  },
                },
            ],
    });

    // Read before this message is kept, so it is not echoed back as news.
    final recent = CoachRecent.promptSection(await CoachRecent.lines(repo: api));
    await CoachRecent.said(shown ?? asked);
    // Read once, before the first round: most questions are about these, and
    // answering from them saves a whole tool round trip to the provider.
    final snapshot = await _snapshot();

    // Auto model choice (opt-in): the model for this turn, from the message.
    final pair = config.autoModel
        ? ModelPair(config.model, config.autoStrong)
        : null;
    var current = pair == null
        ? config.model
        : routeModel(pair,
                text: asked,
                hasAttachment:
                    images.isNotEmpty || files.isNotEmpty || figures.isNotEmpty)
            .model;
    var afterAsk = false;

    const maxIters = 10;
    for (var i = 0; i < maxIters; i++) {
      onStatus(_shenanigans[_rand.nextInt(_shenanigans.length)]);
      _trimHistory();
      // Read every round: a `remember` earlier in this turn holds for the
      // rest of it.
      final memory = CoachMemory.promptSection(await CoachMemory.forPrompt());
      final messages = <Map<String, dynamic>>[
        {
          'role': 'system',
          'content': [
            kCoachSystemPrompt,
            CoachStyle.promptSection(),
            kChartLinkRule,
            if (memory.isNotEmpty) memory,
            if (recent.isNotEmpty) recent,
            if (snapshot.isNotEmpty) snapshot,
            ?IllnessMode.instance.coachNote,
            'Today is ${_today()}, yesterday was '
                '${_dayBefore(_today())} (device-local dates; all day-keyed '
                'data uses these local dates). "Today" and "yesterday" in '
                'their words mean these.',
          ].join('\n\n'),
        },
        ..._history,
      ];

      // Auto model choice: after an answered question the real ask is
      // known, so a turn that began on the everyday model moves up.
      if (pair != null && afterAsk && current == pair.lite) {
        current = pair.strong;
      }
      Map<String, dynamic> reply;
      try {
        reply = await _chat(
          messages,
          model: current,
          onDelta: onDelta,
          onRetry: (_, wait) => onStatus(
              'The AI provider is busy. Trying again in ${wait.inSeconds} s…'),
        );
      } on Exception {
        // The stronger model errored or is rate-limited: once more on the
        // everyday one, and stay there for the rest of the turn.
        if (pair == null || current != pair.strong) rethrow;
        current = pair.lite;
        reply = await _chat(
          messages,
          model: current,
          onDelta: onDelta,
          onRetry: (_, wait) => onStatus(
              'The AI provider is busy. Trying again in ${wait.inSeconds} s…'),
        );
      }
      final label = pair == null ? null : modelLabel(current);
      final toolCalls = (reply['tool_calls'] as List?) ?? const [];
      final content = (reply['content'] as String?)?.trim();
      final responseState = <String, dynamic>{
        if (reply['_responses_output'] is List)
          '_responses_output': reply['_responses_output'],
        if (reply['_responses_model'] is String)
          '_responses_model': reply['_responses_model'],
        if (reply['_responses_api_base'] is String)
          '_responses_api_base': reply['_responses_api_base'],
        if (reply['extra_content'] != null)
          'extra_content': reply['extra_content'],
        if (reply['thought_signature'] != null)
          'thought_signature': reply['thought_signature'],
        if (reply['thoughtSignature'] != null)
          'thoughtSignature': reply['thoughtSignature'],
      };

      if (toolCalls.isEmpty) {
        if (content != null && content.isNotEmpty) _emitAssistantText(content, emit, model: label);
        _history.add({'role': 'assistant', 'content': content ?? '', ...responseState});
        onStatus(null);
        return;
      }

      // Assistant turn that requested tools (echo any interim text).
      if (content != null && content.isNotEmpty) _emitAssistantText(content, emit, model: label);
      _history.add({'role': 'assistant', 'content': content ?? '', 'tool_calls': toolCalls, ...responseState});

      var asks = 0;
      final calls = [
        for (final tcRaw in toolCalls)
          () {
            final tc = tcRaw as Map;
            final fn = (tc['function'] as Map?) ?? const {};
            Map<String, dynamic> args = {};
            try {
              final a = fn['arguments'];
              if (a is String && a.isNotEmpty) {
                args = jsonDecode(a) as Map<String, dynamic>;
              } else if (a is Map) {
                args = a.cast<String, dynamic>();
              }
            } catch (_) {}
            return (
              id: tc['id']?.toString() ?? '',
              name: fn['name']?.toString() ?? '',
              args: args,
            );
          }(),
      ];
      // Reads that change nothing run at once: a turn that asks for three
      // queries waits for the slowest, not the sum. Anything that draws,
      // asks or acts keeps its order.
      final results = calls.length > 1 && calls.every((c) => _readOnly.contains(c.name))
          ? await Future.wait([
              for (final c in calls)
                _runTool(c.name, c.args,
                    onItem: emit, confirm: confirm, ask: ask),
            ])
          : null;
      if (results != null) onStatus(_statusFor(calls.first.name, calls.first.args));
      for (var k = 0; k < calls.length; k++) {
        final (:id, :name, :args) = calls[k];
        String result;
        if (results != null) {
          result = results[k];
        } else {
          onStatus(_statusFor(name, args));
          result = name == 'ask_user' && asks++ > 0
              ? 'One question at a time: this one was not asked. Wait for the '
                  'answer to the first.'
              : await _runTool(name, args,
                  onItem: emit, confirm: confirm, ask: ask);
        }
        if (name == 'ask_user' && result.startsWith('The person ')) {
          afterAsk = true;
        }
        _history.add({
          'role': 'tool',
          'tool_call_id': id,
          'name': name,
          'content': _clipToolResult(result, name),
        });
      }
    }
    emit(CoachItem.assistant('I dug through several steps but couldn’t wrap that up — try narrowing the question.'));
    onStatus(null);
  }

  // Some providers (esp. ones with shaky tool-calling) sometimes answer with a
  // fenced JSON code block instead of actually calling render — that
  // renders as an unexplained grey code block in the UI (GptMarkdown's default
  // code-field styling), not a chart. Detect a chart/render JSON payload inside
  // any fence and draw it as a real figure instead; leave real code fences (rare,
  // the coach is told never to write code) or non-figure JSON untouched.
  void _emitAssistantText(String raw, void Function(CoachItem) emit,
      {String? model}) {
    final (said, replies) = splitReplies(raw);
    // A fast model sometimes WRITES the render call instead of making it:
    // `[render:line{title: "…", data: {query: 3, …}}]`. Take it out of the
    // text and draw it through the same checks the tool goes through.
    final tagged = <CoachItem>[];
    final content = said.replaceAllMapped(_renderTag, (m) {
      final args = parseRenderTag(m.group(0)!);
      if (args == null) return '';
      final figure = _figures.prepare(args);
      if (figure.spec != null) tagged.add(CoachItem.render(figure.spec!));
      return '';
    });
    final fence = RegExp(r'```[a-zA-Z0-9_-]*\n([\s\S]*?)```');
    final figures = <CoachItem>[];
    final cleaned = content.replaceAllMapped(fence, (m) {
      try {
        final decoded = jsonDecode((m.group(1) ?? '').trim());
        if (decoded is Map && decoded['type'] != null) {
          final j = decoded.cast<String, dynamic>();
          final type = j['type'].toString().toLowerCase();
          if ((type == 'bar' || type == 'line' || type == 'area') && j['series'] != null) {
            final spec = ChartSpec.tryParse(j);
            if (spec != null) {
              figures.add(CoachItem.chart(spec));
              return '';
            }
          }
          figures.add(CoachItem.render(j));
          return '';
        }
      } catch (_) {
        // not JSON / not a figure — leave the fence as-is.
      }
      return m.group(0) ?? '';
    }).trim();
    if (cleaned.isNotEmpty) emit(CoachItem.assistant(cleaned, replies: replies, model: model));
    for (final f in [...tagged, ...figures]) {
      emit(f);
    }
  }

  /// Tools that only read, safe to run side by side.
  static const _readOnly = {
    'run_sql', 'get_today', 'get_health', 'get_intraday', 'get_nutrition',
    'get_medications', 'get_app_state', 'get_ecg_reading', 'web_search',
    'read_web_page',
  };

  /// Today's headline and the last 30 days, read for the prompt; empty when
  /// they cannot be read (the coach then fetches as before).
  Future<String> _snapshot() async {
    try {
      final today = jsonEncode(todayHeadlineOf(await api.getToday()));
      List<Map<String, Object?>>? rows;
      final out = await CoachDb.runCoachSql(
          "SELECT date, readiness, sleep_min, strain, hrv, resting_hr, steps "
          "FROM v_daily WHERE date >= date('now', 'localtime', '-30 day') "
          'ORDER BY date',
          today: await _todayReadiness(),
          onRows: (r) => rows = r);
      final days = _figures.noteQuery(out, rows);
      return 'ALREADY READ FOR THIS TURN — answer from these when they cover '
          'the question, and call a tool only for anything else. Today: '
          '${_figures.note(today)}\nThe last 30 days (v_daily; draw it with '
          'render and its query_id, no new query needed): $days';
    } catch (_) {
      return '';
    }
  }

  static final _renderTag = RegExp(r'\[\s*render\s*:\s*[a-z_]+\s*\{[\s\S]*?\}\s*\]');

  /// The args of a render call a model wrote as text,
  /// `[render:line{title: "Recovery", data: {query: 3}}]`, with or without
  /// quoted keys; null when it does not read as one. Public for tests.
  static Map<String, dynamic>? parseRenderTag(String tag) {
    final m = RegExp(r'^\[\s*render\s*:\s*([a-z_]+)\s*(\{[\s\S]*\})\s*\]$')
        .firstMatch(tag.trim());
    if (m == null) return null;
    // Quote bare keys, outside strings only.
    final src = m.group(2)!;
    final out = StringBuffer();
    String? quote;
    for (var i = 0; i < src.length; i++) {
      final ch = src[i];
      if (quote != null) {
        if (ch == r'\' && i + 1 < src.length) {
          out
            ..write(ch)
            ..write(src[++i]);
        } else if (ch == quote) {
          out.write('"');
          quote = null;
        } else {
          out.write(ch == '"' ? r'\"' : ch);
        }
        continue;
      }
      if (ch == '"' || ch == "'") {
        quote = ch;
        out.write('"');
        continue;
      }
      final key = RegExp(r'[A-Za-z_][A-Za-z0-9_]*(?=\s*:)').matchAsPrefix(src, i);
      final prev = src.substring(0, i).trimRight();
      if (key != null && (prev.endsWith('{') || prev.endsWith(','))) {
        out.write('"${key.group(0)}"');
        i += key.group(0)!.length - 1;
        continue;
      }
      out.write(ch);
    }
    try {
      final j = jsonDecode(out.toString());
      if (j is! Map) return null;
      return {...j.cast<String, dynamic>(), 'type': m.group(1)};
    } catch (_) {
      return null;
    }
  }

  // ── provider call ────────────────────────────────────────────────────────────
  Future<Map<String, dynamic>> _chat(
    List<Map<String, dynamic>> messages, {
    String? model,
    void Function(String delta)? onDelta,
    void Function(int attempt, Duration wait)? onRetry,
  }) =>
      postChat(config, {
        'model': model ?? config.model,
        'messages': messages,
        'tools': _toolDefs,
        'tool_choice': 'auto',
        'temperature': 0.3,
      }, client: _http, onDelta: onDelta, onRetry: onRetry);

  /// True when [model] names a Claude version that rejects OpenAI sampling
  /// params (temperature/top_p/top_k) with a 400: Opus >= 4.7, Sonnet and
  /// Haiku >= 5, and the Fable/Mythos family. Claude is served under many
  /// provider namings — bare "claude-…", OpenRouter "anthropic/claude-…",
  /// Bedrock-style "anthropic.claude-…-v1:0" — with "-" or "." version
  /// separators, so match the id anywhere and parse family + version instead
  /// of keying off a prefix. Older Claude models still accept sampling and are
  /// deliberately excluded, as is every non-Claude model. Public for tests.
  static bool claudeRejectsSampling(String model) {
    final m = model.toLowerCase();
    final i = m.indexOf('claude');
    if (i < 0) return false;
    final id = m.substring(i);
    if (id.startsWith('claude-fable') || id.startsWith('claude-mythos')) {
      return true;
    }
    // Minor is capped at 2 digits with no digit following, so a date suffix
    // (claude-opus-4-20250514) never parses as a minor version.
    final v =
        RegExp(r'^claude-(opus|sonnet|haiku)[-.](\d+)(?:[-.](\d{1,2})(?!\d))?')
            .firstMatch(id);
    // Legacy version-first ids (claude-3-5-sonnet-…) all accept sampling.
    if (v == null) return false;
    final major = int.parse(v.group(2)!);
    final minor = int.tryParse(v.group(3) ?? '') ?? 0;
    if (v.group(1) == 'opus') {
      return major > 4 || (major == 4 && minor >= 7);
    }
    return major >= 5; // sonnet, haiku
  }

  /// Statuses a provider sends when it is momentarily overloaded rather than
  /// refusing the request itself.
  static const transientStatuses = {500, 502, 503, 504, 529};

  /// How long to wait before each retry on a busy provider (about half a
  /// minute in all).
  static List<Duration> retryDelays = const [
    Duration(seconds: 3),
    Duration(seconds: 5),
    Duration(seconds: 8),
    Duration(seconds: 12),
  ];

  /// The wait before retry [attempt]: the provider's own Retry-After when it
  /// names a short one, else [retryDelays].
  @visibleForTesting
  static Duration retryWait(int attempt, String? retryAfter) {
    final s = int.tryParse(retryAfter?.trim() ?? '');
    if (s != null && s > 0 && s <= 20) return Duration(seconds: s);
    return retryDelays[attempt];
  }

  /// THE one provider POST. Every LLM call in the app
  /// (the coach tool loop, the daily briefings, the journal chat) goes through
  /// here so there is exactly ONE provider client + error contract. Returns the
  /// normalized assistant message. The configured API selects the wire format;
  /// model identifiers are passed through unchanged. Throws [CoachException].
  static Future<Map<String, dynamic>> postChat(
    CoachConfig config,
    Map<String, dynamic> body, {
    http.Client? client,
    void Function(String delta)? onDelta,

    /// Told before each wait on a busy provider: which retry, and how long.
    void Function(int attempt, Duration wait)? onRetry,
  }) async {
    final c = client ?? http.Client();
    final model = body['model'] as String? ?? '';
    final api = config.api;
    final apiBase = config.apiBase;
    try {
      body = switch (api) {
        CoachApi.responses => CoachResponses.request(body, apiBase: apiBase),
        CoachApi.chatCompletions => CoachChatCompletions.isGemini(apiBase)
            ? CoachChatCompletions.forGemini(CoachChatCompletions.request(body))
            : CoachChatCompletions.request(body),
      };
      // Recent Claude models reject sampling params with a 400, on Anthropic's
      // own endpoint and through any pass-through provider alike. Strip them for
      // exactly those model versions; older Claude models and every other
      // provider keep their sampling params untouched.
      if (claudeRejectsSampling(body['model'] as String? ?? '')) {
        body = {...body}
          ..remove('temperature')
          ..remove('top_p')
          ..remove('top_k');
      }
      // FAIL-CLOSED size ceiling. Nothing leaves the device until this passes —
      // the request is never truncated and silently sent, it is refused, so a
      // runaway tool loop cannot ship the health database to a third party.
      final payload = jsonEncode(body);
      var attached = 0;
      final sent = body['messages'];
      if (sent is List) {
        for (final m in sent) {
          if (m is Map) attached += attachedChars(m['content']);
        }
      }
      final payloadBytes = utf8.encode(payload).length - attached;
      if (payloadBytes > kMaxRequestBytes) {
        throw CoachException(
          'That question pulled in too much data '
          '(${payloadBytes ~/ 1024} KB; the limit is '
          '${kMaxRequestBytes ~/ 1024} KB), so nothing was sent. Try a shorter '
          'time range, or start a new chat.',
        );
      }

      CoachSent.record(body, apiBase, payloadBytes);
      final uri = Uri.parse('$apiBase/${api.endpoint}');
      final headers = {
        if (config.hasKey) 'Authorization': 'Bearer ${config.apiKey}',
        'content-type': 'application/json',
      };

      if (onDelta != null && api == CoachApi.chatCompletions) {
        try {
          final streamBody = {...body, 'stream': true};
          final req = http.Request('POST', uri)
            ..headers.addAll(headers)
            ..body = jsonEncode(streamBody);
          final streamedResponse = await c.send(req).timeout(config.requestTimeout);
          if (streamedResponse.statusCode == 200) {
            final buffer = StringBuffer();
            final toolCallBuffers = <int, Map<String, dynamic>>{};
            dynamic extraContent;
            dynamic thoughtSignature;
            await for (final chunk in streamedResponse.stream.transform(utf8.decoder).transform(const LineSplitter())) {
              final line = chunk.trim();
              if (line.isEmpty || line == 'data: [DONE]') continue;
              if (line.startsWith('data: ')) {
                final jsonStr = line.substring(6).trim();
                try {
                  final j = jsonDecode(jsonStr);
                  if (j is Map) {
                    if (j['extra_content'] != null) extraContent = j['extra_content'];
                    if (j['thought_signature'] != null) thoughtSignature = j['thought_signature'];
                    if (j['thoughtSignature'] != null) thoughtSignature = j['thoughtSignature'];
                    final choices = j['choices'] as List?;
                    if (choices != null && choices.isNotEmpty) {
                      final firstChoice = choices[0] as Map?;
                      if (firstChoice != null) {
                        if (firstChoice['extra_content'] != null) extraContent = firstChoice['extra_content'];
                        if (firstChoice['thought_signature'] != null) thoughtSignature = firstChoice['thought_signature'];
                        if (firstChoice['thoughtSignature'] != null) thoughtSignature = firstChoice['thoughtSignature'];
                      }
                      final delta = choices[0]['delta'] as Map?;
                      if (delta != null) {
                        if (delta['extra_content'] != null) extraContent = delta['extra_content'];
                        if (delta['thought_signature'] != null) thoughtSignature = delta['thought_signature'];
                        if (delta['thoughtSignature'] != null) thoughtSignature = delta['thoughtSignature'];
                        final textChunk = delta['content'] as String?;
                        if (textChunk != null && textChunk.isNotEmpty) {
                          buffer.write(textChunk);
                          onDelta(textChunk);
                        }
                        final tcList = delta['tool_calls'] as List?;
                        if (tcList != null) {
                          for (final tc in tcList) {
                            if (tc is Map) {
                              final idx = (tc['index'] as num?)?.toInt() ?? 0;
                              final cur = toolCallBuffers[idx] ??= <String, dynamic>{
                                'id': tc['id'] ?? '',
                                'type': tc['type'] ?? 'function',
                                'function': <String, dynamic>{'name': '', 'arguments': ''},
                              };
                              if (tc['id'] != null) cur['id'] = tc['id'];
                              for (final entry in tc.entries) {
                                final k = entry.key.toString();
                                if (k != 'index' && k != 'function' && k != 'id' && k != 'type') {
                                  cur[k] = entry.value;
                                }
                              }
                              final fn = tc['function'] as Map?;
                              if (fn != null) {
                                final curFn = cur['function'] as Map<String, dynamic>;
                                if (fn['name'] != null) curFn['name'] = '${curFn['name']}${fn['name']}';
                                if (fn['arguments'] != null) curFn['arguments'] = '${curFn['arguments']}${fn['arguments']}';
                                for (final entry in fn.entries) {
                                  final k = entry.key.toString();
                                  if (k != 'name' && k != 'arguments') {
                                    curFn[k] = entry.value;
                                  }
                                }
                              }
                            }
                          }
                        }
                      }
                    }
                  }
                } catch (_) {}
              }
            }
            final assembledToolCalls = toolCallBuffers.values.toList();
            return {
              'role': 'assistant',
              'content': buffer.toString(),
              if (assembledToolCalls.isNotEmpty) 'tool_calls': assembledToolCalls,
              'extra_content': ?extraContent,
              'thought_signature': ?thoughtSignature,
            };
          }
          // A refusal (400, 401, 404 …) is the same refusal without streaming:
          // say it now instead of sending the whole request a second time.
          if (!transientStatuses.contains(streamedResponse.statusCode)) {
            final text = await streamedResponse.stream.bytesToString();
            throw CoachException(providerErrorText(
              status: streamedResponse.statusCode,
              body: text,
              reason: streamedResponse.reasonPhrase,
              uri: uri,
              model: model,
            ));
          }
        } on CoachException {
          rethrow;
        } catch (_) {
          // Fall back to non-streaming POST
        }
      }

      // A busy provider (503 "high demand", 502/504 from its gateway, 529
      // overloaded) usually answers a few seconds later, so wait and ask
      // again before showing the user an error.
      var resp = await c
          .post(
            uri,
            headers: headers,
            body: payload,
          )
          .timeout(config.requestTimeout);
      for (var attempt = 0;
          attempt < retryDelays.length &&
              transientStatuses.contains(resp.statusCode);
          attempt++) {
        final wait = retryWait(attempt, resp.headers['retry-after']);
        onRetry?.call(attempt + 1, wait);
        await Future<void>.delayed(wait);
        resp = await c
            .post(
              uri,
              headers: headers,
              body: payload,
            )
            .timeout(config.requestTimeout);
      }
      if (resp.statusCode != 200) {
        throw CoachException(providerErrorText(
          status: resp.statusCode,
          body: resp.body,
          reason: resp.reasonPhrase,
          uri: uri,
          model: model,
        ));
      }
      final Object? j;
      try {
        j = jsonDecode(utf8.decode(resp.bodyBytes));
      } catch (_) {
        throw CoachException(
          'Provider returned a non-JSON response. Check the API base URL — '
          'it must point at a compatible API base.',
        );
      }
      if (j is! Map) throw CoachException('Unexpected response from provider.');
      return switch (api) {
        CoachApi.responses => CoachResponses.reply(
            j.cast<String, dynamic>(), model, apiBase: apiBase),
        CoachApi.chatCompletions => CoachChatCompletions.reply(
            j.cast<String, dynamic>()),
      };
    } on FormatException catch (e) {
      throw CoachException(e.message);
    } finally {
      if (client == null) c.close();
    }
  }

  /// One-shot multi-turn text completion (no tools). Reuses [postChat] — the
  /// briefing + journal engines call this instead of owning an HTTP client.
  static Future<String> chatOnce({
    required CoachConfig config,
    required List<Map<String, dynamic>> messages,
    double temperature = 0.4,

    /// A model other than the coach's (the food estimate has its own).
    String? model,
  }) async {
    final msg = await postChat(config, {
      'model': model ?? config.model,
      'messages': messages,
      'temperature': temperature,
    });
    return contentText(msg['content']).trim();
  }

  /// A message's content as text: a string, or a list of parts some providers
  /// send (`[{type: text, text: ...}]`) joined together.
  /// The characters of [content] that are attached pictures (data URLs).
  /// They are the user's own choice to send, so neither the history budget
  /// nor the request cap (both there to bound HEALTH data) counts them.
  static int attachedChars(Object? content) {
    if (content is! List) return 0;
    var n = 0;
    for (final part in content) {
      final image = part is Map ? part['image_url'] : null;
      final url = image is Map ? image['url'] : null;
      if (url is String && url.startsWith('data:')) n += url.length;
      final file = part is Map ? part['file'] : null;
      final data = file is Map ? file['file_data'] : null;
      if (data is String && data.startsWith('data:')) n += data.length;
    }
    return n;
  }

  /// [m] with its pictures replaced by [kCoachImageNote].
  static Map<String, dynamic> withoutImages(Map<String, dynamic> m) {
    final content = m['content'];
    if (m['role'] != 'user' || content is! List) return m;
    if (attachedChars(content) == 0) return m;
    return {...m, 'content': '${contentText(content)}\n$kCoachImageNote'};
  }

  /// Keeps the pictures of the newest [kCoachKeptImages] messages that have
  /// any; older ones become [kCoachImageNote].
  void _dropOldImages() {
    var kept = 0;
    for (var i = _history.length - 1; i >= 0; i--) {
      if (attachedChars(_history[i]['content']) == 0) continue;
      if (kept++ < kCoachKeptImages) continue;
      _history[i] = withoutImages(_history[i]);
    }
  }

  static String contentText(Object? content) {
    if (content is String) return content;
    if (content is List) {
      return content
          .map((part) => part is Map ? '${part['text'] ?? ''}' : '$part')
          .join();
    }
    return '';
  }

  /// One-shot "system + user → text" completion. The simplest reuse surface.
  static Future<String> completeText({
    required CoachConfig config,
    required String system,
    required String user,
    double temperature = 0.4,
  }) =>
      chatOnce(config: config, temperature: temperature, messages: [
        {'role': 'system', 'content': system},
        {'role': 'user', 'content': user},
      ]);

  /// What a refused request says, on one line. Providers answer a wrong model
  /// name or a wrong base URL with a bare 404 and no body, so the line also
  /// names what was asked: the host and path it went to and the model it
  /// named, which is the whole diagnosis in that case.
  @visibleForTesting
  static String providerErrorText({
    required int status,
    required String body,
    String? reason,
    required Uri uri,
    required String model,
  }) {
    var detail = _briefErr(body).trim();
    if (detail.isEmpty) {
      detail = reason == null || reason.isEmpty ? 'no details' : reason;
    }
    final hint = status == 404
        ? ' Usually the model name is not one this provider has, or the API '
            'base URL is wrong.'
        : status == 401 || status == 403
            ? ' Usually the API key is missing, wrong or not allowed to use '
                'this model.'
            : status == 429
                ? ' Usually the free quota for this model is used up; try '
                    'again later or pick another model.'
                : '';
    return 'Provider error ($status): $detail '
        '(${uri.host}${uri.path}, model "${model.isEmpty ? '(none)' : model}").$hint';
  }

  static String _briefErr(String body) {
    try {
      // Google's OpenAI-compatible endpoint wraps its errors in a list.
      final j = jsonDecode(body);
      final e = j is List && j.isNotEmpty ? j.first : j;
      return (e['error']?['message'] ?? body).toString();
    } catch (_) {
      return body.length > 300 ? body.substring(0, 300) : body;
    }
  }

  @visibleForTesting
  Future<String> debugRunTool(String name, Map<String, dynamic> args) =>
      _runTool(name, args, onItem: (_) {}, confirm: (_) async => false);

  /// Today's readiness under the headline rule, for run_sql's views: the
  /// final number or nothing. If today can't be read, today's readiness is
  /// masked rather than left as whatever a mid-sync derive stored.
  Future<({String day, num? readiness})?> _todayReadiness() async {
    try {
      final h = todayHeadlineOf(await api.getToday());
      return (
        day: '${h['day'] ?? todayLabel()}',
        readiness: h['recovery_state'] == 'final' ? h['recovery'] as num? : null,
      );
    } catch (_) {
      return (day: todayLabel(), readiness: null);
    }
  }

  // ── tool execution ───────────────────────────────────────────────────────────
  Future<String> _runTool(
    String name,
    Map<String, dynamic> args, {
    required void Function(CoachItem) onItem,
    required Future<bool> Function(ActionRequest) confirm,
    Future<AskAnswer?> Function(AskRequest)? ask,
  }) async {
    try {
      switch (name) {
        // data — one read-only SQL tool over the derived views
        case 'run_sql':
          List<Map<String, Object?>>? rows;
          final out = await CoachDb.runCoachSql('${args['sql'] ?? ''}',
              today: await _todayReadiness(), onRows: (r) => rows = r);
          return _figures.noteQuery(out, rows);

        // data — the two stores that are NOT in the SQL views. Widening
        // `coach_db`'s allow-list to reach them would trade a structural btree
        // gate for a text-level one; a typed read tool costs nothing.
        case 'get_today':
          return _figures.note(jsonEncode(todayHeadlineOf(await api.getToday())));
        case 'get_health':
          return _figures.note(jsonEncode(await coachHealth(api)));
        // data — the Stress Monitor's minute scores (or heart rate), one or
        // two days, in the same code the screen uses. Rows stay for `render`.
        case 'get_intraday':
          final got = await coachIntraday(api, args);
          return _figures.noteQuery(got.text, got.rows,
              axis: got.axis, unit: got.unit);

        // the person is asked, in the chat, and the answer comes back here
        case 'ask_user':
          return await _askUser(args, onItem: onItem, ask: ask);
        case 'get_nutrition':
          return _figures.note(await CoachActions.nutritionDay(
              await LocalDb.instance, args['date']));
        case 'get_medications':
          return _figures.note(await CoachActions.medications(await LocalDb.instance));
        case 'get_app_state':
          return _figures.note(await CoachActions.appState(
              await LocalDb.instance, await api.getProfile()));
        // data — one saved ECG reading, by id. Bound query + bounded payload;
        // the packet tables stay unreachable through run_sql.
        case 'get_ecg_reading':
          return _figures.note(await CoachActions.ecgReading(
              await LocalDb.instance, args['reading_id']));

        // workouts — priced by the app, committed by the person on the card
        case 'propose_workout':
          final opts = (args['options'] as List?) ?? const [];
          if (opts.isEmpty) return 'Give one to three options.';
          final date = CoachActions.day(args['date']);
          final price = await _strainPricer();
          final plans = [
            for (final o in opts.take(3))
              WorkoutPlan.parse(o, date: date, priceWith: price),
          ];
          onItem(CoachItem.render({
            'type': 'workout',
            'options': [for (final w in plans) w.toJson()],
          }));
          return 'Shown ${plans.length} option(s) as cards for $date: '
              '${plans.map((w) => '${w.sport} ${w.durationMin} min, '
                  '${w.strain == null ? 'no strain estimate (needs ${w.strainWhy})' : 'estimated strain ${w.strain!.toStringAsFixed(1)}'}').join('; ')}. '
              'The person taps Commit on the one they want, which saves it as '
              'the plan for that day. Do not log it as a workout and do not '
              'repeat the cards in prose.';

        // the web — only the query leaves the phone
        case 'web_search':
          return await CoachWeb.search('${args['query'] ?? ''}',
              config: config, client: _http);
        case 'read_web_page':
          return await CoachWeb.readPage('${args['url'] ?? ''}',
              client: _http);

        // memory — the person's own standing asks
        case 'remember':
          if (!CoachMemory.enabled) {
            return 'Memory is off in AI settings, so nothing was kept. Tell '
                'them, and that they can turn it on there.';
          }
          final kept = await CoachMemory.add('${args['note'] ?? ''}',
              kind: MemoryKind.parse(args['kind']));
          return kept == null
              ? 'Nothing to remember: the note was empty.'
              : 'Remembered: "$kept". It holds in every chat and outlook from '
                  'now on; they can see and delete it under AI settings.';
        case 'forget':
          final gone = await CoachMemory.forget('${args['note'] ?? ''}');
          return gone.isEmpty
              ? 'No remembered note matches that.'
              : 'Forgot: ${gone.map((g) => '"$g"').join(', ')}.';

        // render — checked and filled in by FigureBook; the result is saved
        case 'render':
          final figure = _figures.prepare(args);
          if (figure.spec == null) return figure.error!;
          onItem(CoachItem.render(figure.spec!));
          return 'Rendered "${figure.spec!['type']}" for the user.';

        // show_ui — an A2UI surface, checked here and drawn by the app
        case 'show_ui':
          final ui = prepareA2ui(args);
          if (ui.spec == null) return ui.error!;
          onItem(CoachItem.render(ui.spec!));
          return 'Shown to the user. A button they tap comes back as their '
              'next message, starting "[A2UI action]".';

        // actions (confirmed)
        case 'log_journal':
          final journalDate = CoachActions.day(args['date']);
          return await _action(confirm, ActionRequest(
            tool: name, title: 'Log journal',
            summary: 'Add journal for $journalDate: tags ${args['tags'] ?? []}, note "${args['note'] ?? ''}".',
            args: args,
          ), () async {
            await api.postJournal(journalDate,
                ((args['tags'] as List?) ?? const []).map((e) => '$e').toList(), '${args['note'] ?? ''}');
            return 'Journal saved.';
          });
        case 'log_period':
          final periodDate = CoachActions.day(args['date']);
          return await _action(confirm, ActionRequest(
            tool: name, title: 'Log period',
            summary: 'Log a period start on $periodDate.', args: args,
          ), () async { await api.postCycleLog(periodDate, kind: 'start'); return 'Period logged.'; });
        case 'start_workout':
          return await _action(confirm, ActionRequest(
            tool: name, title: 'Start workout',
            summary: 'Start a ${args['type'] ?? 'workout'} session now.', args: args,
          ), () async { final r = await api.startWorkout('${args['type'] ?? 'other'}'); return _enc(r); });
        case 'end_workout':
          return await _action(confirm, ActionRequest(
            tool: name, title: 'End workout',
            summary: 'End the active workout.', args: args,
          ), () async { final r = await api.endWorkout('${args['workout_id']}'); return _enc(r); });
        case 'log_food':
          return await _action(confirm, ActionRequest(
            tool: name, title: 'Log food',
            summary: 'Add "${args['label']}" to ${args['meal']} on '
                '${args['date'] ?? 'today'}'
                '${args['kcal'] == null ? '' : ' (${args['kcal']} kcal)'}.',
            args: args,
          ), () async => CoachActions.logFood(await LocalDb.instance, args));
        case 'log_journal_fields':
          return await _action(confirm, ActionRequest(
            tool: name, title: 'Log how the day went',
            summary: 'Record ${_fieldSummary(args['fields'])} for '
                '${args['date'] ?? 'today'}.',
            args: args,
          ), () async => CoachActions.logJournalFields(api, args));
        case 'add_completed_workout':
          return await _action(confirm, ActionRequest(
            tool: name, title: 'Log a workout',
            summary: 'Save a ${args['duration_min']}-minute '
                '${args['type'] ?? 'workout'} starting '
                '${args['start_time']} on ${args['date'] ?? 'today'}.',
            args: args,
          ), () async => CoachActions.addCompletedWorkout(api, args));
        case 'add_medication':
          return await _action(confirm, ActionRequest(
            tool: name, title: 'Add a medication',
            summary: 'Schedule ${args['name']} at ${args['time']}, '
                '${_daysSummary(args['weekdays'])}. '
                'This app does not check interactions.',
            args: args,
          ), () async => CoachActions.addMedication(await LocalDb.instance, args));
        case 'mark_medication':
          return await _action(confirm, ActionRequest(
            tool: name, title: 'Mark a dose',
            summary: 'Record ${args['name']} on ${args['date'] ?? 'today'} as '
                '${args['state']}.',
            args: args,
          ), () async => CoachActions.markMedication(await LocalDb.instance, args));
        case 'set_step_goal':
          return await _action(confirm, ActionRequest(
            tool: name, title: 'Set step goal',
            summary: 'Set your daily step goal to ${args['goal']}.', args: args,
          ), () async {
            // A provider that sends "9000" as a string is not an edge case.
            final goal = CoachActions.num_(args['goal']);
            if (goal == null) throw CoachActionError('A step goal must be a number.');
            await api.setStepGoal(goal.round());
            return 'Step goal updated.';
          });

        default:
          return 'Unknown tool: $name';
      }
    } catch (e) {
      return 'Tool $name failed: ${e is RepositoryException ? e.body : e}';
    }
  }

  int _askSeq = 0;

  Future<String> _askUser(
    Map<String, dynamic> args, {
    required void Function(CoachItem) onItem,
    Future<AskAnswer?> Function(AskRequest)? ask,
  }) async {
    final q = '${args['question'] ?? ''}'.trim();
    final opts = ChartSpec._asList(args['options'])
        .map((o) => '$o'.trim())
        .where((o) => o.isNotEmpty && o.length <= 80)
        .toSet()
        .take(4)
        .toList();
    if (q.isEmpty || opts.length < 2) {
      return 'ask_user needs a question and two to four short options. '
          'Ask it in plain text instead.';
    }
    if (ask == null) {
      return 'Choices cannot be shown here. Ask the question in plain text.';
    }
    final multi = args['multi'] == true;
    final spec = <String, dynamic>{
      'type': 'ask',
      'id': '${DateTime.now().microsecondsSinceEpoch}-${_askSeq++}',
      'question': q,
      'options': opts,
      'multi': multi,
    };
    onItem(CoachItem.render(spec));
    final a = await ask(AskRequest('${spec['id']}', q, opts, multi));
    if (a == null || (a.picks.isEmpty && (a.other ?? '').isEmpty)) {
      spec['answer'] = <String>[];
      return 'The person closed the question without answering. Carry on '
          'with the most likely reading and say which you took, or ask in '
          'plain text.';
    }
    spec['answer'] = [...a.picks, if ((a.other ?? '').isNotEmpty) a.other!];
    if (spec['answer'] is List) spec['other'] = a.other;
    final other = (a.other ?? '').isEmpty ? '' : ' Their own words: "${a.other}".';
    return a.picks.isEmpty
        ? 'The person answered in their own words, not from the options: '
            '"${a.other}".'
        : 'The person chose: ${a.picks.map((p) => '"$p"').join(', ')}.$other';
  }

  /// Prices a planned workout's zone minutes with this person's own zone
  /// bands, resting heart rate and ceiling; null where one is missing.
  Future<StrainPrice Function(List<double>, String)> _strainPricer() async {
    try {
      final z = await api.getZones();
      final bands = [
        for (final b in (z['zones'] as List? ?? const []))
          if (b is Map && b['lo'] is num && b['hi'] is num)
            ((b['lo'] as num).toDouble(), (b['hi'] as num).toDouble()),
      ];
      final maxHr = (z['max_hr'] as num?)?.toDouble();
      var rest = (z['resting_hr'] as num?)?.toDouble();
      if (rest == null) {
        final recent = await LocalDb.trailingSeriesValues('rhr', 7);
        if (recent.isNotEmpty) {
          final sorted = [...recent]..sort();
          rest = sorted[sorted.length ~/ 2];
        }
      }
      return (mins, sport) => priceStrain(mins,
          zones: bands, restingHr: rest, maxHr: maxHr, sport: sport);
    } catch (_) {
      return (_, _) =>
          (value: null, why: 'your heart-rate zones, which could not be read');
    }
  }

  Future<String> _action(
    Future<bool> Function(ActionRequest) confirm,
    ActionRequest req,
    Future<String> Function() run,
  ) async {
    final ok = await confirm(req);
    if (!ok) return 'User declined the action. Do not retry it.';
    return await run();
  }

  String _enc(Object? data) {
    final s = jsonEncode(data);
    return s.length > 16000 ? '${s.substring(0, 16000)}…(truncated)' : s;
  }

  /// "500 ml of water and mood 4" — the confirmation has to say what it writes,
  /// not "3 fields".
  static String _fieldSummary(Object? fields) {
    if (fields is! Map || fields.isEmpty) return 'nothing';
    return fields.entries
        .map((e) => '${e.key.toString().replaceAll('_', ' ')} ${e.value}')
        .join(', ');
  }

  static String _daysSummary(Object? weekdays) {
    const names = ['Mon', 'Tue', 'Wed', 'Thu', 'Fri', 'Sat', 'Sun'];
    final days =
        CoachActions.medicationWeekdays(weekdays is List ? weekdays : null);
    if (days.length == 7) return 'every day';
    return days.map((d) => names[d - 1]).join(', ');
  }

  String _statusFor(String name, Map<String, dynamic> args) {
    switch (name) {
      case 'run_sql': return 'Querying your data…';
      case 'get_today': return 'Reading today…';
      case 'get_health': return 'Reading your health…';
      case 'get_intraday': return 'Reading the day minute by minute…';
      case 'ask_user': return 'Waiting for your answer…';
      case 'get_nutrition': return 'Reading your food log…';
      case 'get_medications': return 'Reading your medications…';
      case 'get_app_state': return 'Reading your settings…';
      case 'render': return 'Rendering ${args['type'] ?? 'figure'}…';
      case 'show_ui': return 'Building that for you…';
      case 'propose_workout': return 'Building your workout…';
      case 'web_search': return 'Searching the web…';
      case 'read_web_page': return 'Reading the page…';
      case 'remember': return 'Remembering that…';
      case 'forget': return 'Forgetting that…';
      default: return 'Working…';
    }
  }

  void dispose() => _http.close();

  /// What the screen should call instead of [dispose] directly. Closing
  /// [_http] while [send] is mid-flight aborts that request; deferring the
  /// close until [send]'s own `finally` sees it land is what lets a user
  /// navigate away from the coach screen without losing an in-progress
  /// answer.
  void requestDispose() {
    if (_sending > 0) {
      _disposeRequested = true;
    } else {
      dispose();
    }
  }

  // ── tool schema (OpenAI format) ───────────────────────────────────────────────
  static Map<String, dynamic> _fn(String name, String desc, Map<String, dynamic> props, [List<String> required = const []]) => {
        'type': 'function',
        'function': {
          'name': name,
          'description': desc,
          'parameters': {'type': 'object', 'properties': props, 'required': required},
        },
      };

  static final List<Map<String, dynamic>> _toolDefs = [
    _fn('run_sql',
        'Read your health data by running ONE read-only SQLite SELECT over the '
        'derived views. Views & columns: '
        'v_metric(date,key,value); '
        'v_daily(date,resting_hr,hrv,sdnn,readiness,strain,resp_rate,stress,'
        'sleep_efficiency,sleep_min,deep_min,rem_min,light_min,nap_min,steps,'
        // `odi_per_hour` is NOT listed: the view still has the column but the
        // pipeline stopped writing the key when band SpO2 was dropped, so it
        // is always NULL. Advertising a column that can never hold a
        // value makes the model query it, get nothing, and reason about the
        // hole. A column that can never have data is a lie to the model.
        'active_calories,total_calories,skin_temp_z,lf_hf,hrv_cv,dip_pct,'
        'worn_min,hrr_bpm,brv_cv,irregular_flag); '
        'IMPORTANT: the `stress` column / key is NOT the Stress Monitor. It is '
        'one overnight index of resting autonomic tension, 0-100, from the '
        'resting beat-to-beat timing; the app never shows it as a score. When '
        'the person says "stress" they mean the Stress Monitor (0-3 per '
        'minute): use get_intraday or get_health for that, never this column. '
        'v_series(date,series,t,v) — series ∈ hr_curve,strain_curve,hrv_timeline,'
        'hrv_day,resp_day,skin_temp_day,zone_timeline,activity_curve; ALWAYS filter '
        'WHERE date=\'YYYY-MM-DD\' AND series=\'…\'; '
        'v_hypnogram(date,start_ts,end_ts,stage); '
        'v_sessions(id,start_ts,end_ts,date,type,status,calories,strain,max_hr,'
        'duration_min,steps,hrr_bpm,source,zone_min_json) — date is the LOCAL '
        'calendar day; filter "today\'s workout" by date, never by converting '
        'start_ts/end_ts yourself; '
        'v_baselines(key,value,mean,z,delta,ratio,n,updated_at); '
        'v_insights(id,kind,title,body,date,created_at,read); '
        'v_ecg_readings(id,start_ts,end_ts,date,wrist,status,category,'
        'result_code,avg_hr,quality,unreadable_mask,interruptions,duration_s,'
        'sample_count,sample_rate_hz,sample_unit,min_uv,max_uv,rms_uv,'
        'missing_segments) — WHOOP MG ECG readings, SUMMARY only (the '
        'category is the band\'s own result); the waveform is in '
        'get_ecg_reading. '
        'v_journal(date,tags,note); '
        'v_journal_values(date,field,label,unit,value,at_min) — mood, energy, '
        'water_ml, caffeine_mg, alcohol_units, weight_kg and custom fields; '
        'v_cycle(date,kind,symptoms,note); '
        'v_strength_sets(date,session_id,exercise,set_index,reps,load_kg,rpe,'
        'hold_sec,rest_sec); v_strength_records(exercise,kind,value,date); '
        'v_labs(date,marker,label,value,unit,ref_low,ref_high,note); '
        'v_breathing(date,start_ts,minutes,pattern,coherence,pre_hrv,post_hrv); '
        'v_naps(date,start_ts,end_ts,duration_min,source); '
        'v_detected_activities(date,kind,start_ts,end_ts,duration_min,status). '
        'Read-only, derived only — no other tables. Dates are \'YYYY-MM-DD\'; '
        'timestamps are epoch seconds. Prefer aggregates (AVG/MIN/MAX/COUNT) over '
        'SELECT *. Results are capped at 200 rows.',
        {'sql': {'type': 'string', 'description': 'a single SELECT statement'}},
        ['sql']),
    _fn('render',
        'Draw a figure the app renders natively. For line, area, bar, '
        'multi_series, lanes and table, pass data with the query_id from '
        'run_sql and its column names; the app reads the values itself.',
        figureProperties,
        ['type', 'title']),
    _fn('show_ui', a2uiToolDescription, a2uiToolProperties, ['messages']),
    _fn('get_nutrition',
        'Read one day of food. Returns every entry and the day totals as the '
        'app computes them (a total over an entry with no numbers is a FLOOR '
        'and says so). Food is NOT in run_sql — use this.',
        {'date': {'type': 'string', 'description': 'YYYY-MM-DD, default today'}}),
    _fn('get_today',
        'TODAY\'s recovery, strain and sleep EXACTLY as the Home screen shows '
        'them. Use this, not v_daily, for any question about today: v_daily\'s '
        'today readiness is NULL until the night is final. recovery_state: final | '
        'provisional (still finishing, may move) | night_in_progress (asleep, '
        'no score yet) | none.', {}),
    _fn('get_health',
        'Everything on the Health tab, as the app computes it: Locus Age, '
        'actual age, years older or younger, Pace of Aging (this week and the '
        'last finished week) and every contributor (six-month and 30-day '
        'averages, target, years); VO2 max; the Health Monitor overnight '
        'vitals (respiratory rate, resting HR, HRV, skin temperature, and '
        'SpO2 when a ring or watch reports one) with their usual ranges and '
        'verdicts; and stress today (score now, '
        'minutes low/medium/high, a typical day). Not in run_sql — use this '
        'for any question about age, aging, fitness, VO2 max, vitals or '
        'stress.', {}),
    _fn('get_intraday',
        'One or two days of the STRESS MONITOR (its 0-3 score per minute, '
        'the one on the Stress screen) or of heart rate, minute by minute, '
        'bucketed (default 5 minutes). Returns minutes at low/medium/high, '
        'the average, the peak and hourly means, and a query_id: draw it with '
        'render (multi_series, x "time", y the date columns). Use it for '
        'every "why was my stress high", "stress today", "compare today and '
        'yesterday" or "minute by minute" question. A day with no data comes '
        'back as no_data or calibrating: say so, never fill it in.',
        {
          'metric': {'type': 'string', 'enum': ['stress', 'heart_rate']},
          'dates': {
            'type': 'array',
            'items': {'type': 'string'},
            'description': 'One or two local days, YYYY-MM-DD. Today and '
                'yesterday are in the context line.',
          },
          'step_minutes': {
            'type': 'integer',
            'description': '1, 5, 10, 15, 30 or 60. Default 5.',
          },
        }, ['metric', 'dates']),
    _fn('ask_user',
        'Ask the person ONE multiple-choice question as a card in the chat, '
        'when their request is genuinely ambiguous and a wrong guess would '
        'give them the wrong answer. Two to four short options; the card '
        'always adds "Other" for their own words. Their pick comes back as '
        'the result. Never more than one question at a time, never for '
        'something you can read from their data or the dates in the context.',
        {
          'question': {'type': 'string'},
          'options': {
            'type': 'array',
            'items': {'type': 'string'},
            'description': 'Two to four options, each a few words.',
          },
          'multi': {
            'type': 'boolean',
            'description': 'True when more than one option may be picked.',
          },
        }, ['question', 'options']),
    _fn('get_medications',
        'Read the medication/supplement schedule and today\'s doses '
        '(taken/skipped/missed/upcoming). Not in run_sql — use this.', {}),
    _fn('propose_workout',
        'Propose one to three workouts as cards the person can commit to '
        '(Commit saves it as that day\'s plan, shown on Home with Start). '
        'Give each the sport and the minutes in heart-rate zones 1-5; the '
        'app prices the strain itself from their own zones. Use this whenever '
        'they ask for a workout or a plan, instead of describing one.',
        {
          'date': {'type': 'string', 'description': 'YYYY-MM-DD, default today'},
          'options': {
            'type': 'array',
            'items': {
              'type': 'object',
              'properties': {
                'sport': {'type': 'string', 'description': 'Running, Cycling, Strength…'},
                'duration_min': {'type': 'integer'},
                'zone_minutes': {
                  'type': 'array',
                  'items': {'type': 'number'},
                  'description': 'Minutes in zones 1 to 5; they sum to duration_min.',
                },
              },
              'required': ['sport', 'zone_minutes'],
            },
          },
        }, ['options']),
    _fn('get_app_state',
        'The person\'s profile (body, goals, HR zones), step goal, sleep '
        'planner, activity strain goal, zone alert, alarm days and the band '
        '(model, worn, last seen, battery). Not in run_sql — use this.', {}),
    _fn('get_ecg_reading',
        'Read ONE saved WHOOP MG ECG reading by id: local time, status, the '
        'BAND-REPORTED category and result code, average HR, signal quality, '
        'unreadable reasons, duration, sample count, missing segments, '
        'min/max/RMS, and the accepted waveform in microvolts at the band\'s '
        'own sample rate (null where a segment is missing; a window too long '
        'for one result is decimated by a whole-number stride, reported as '
        '`stride`). Never returns raw frames, a band serial or the notes. The '
        'category is the band\'s HeartKey result, not yours; you may read the '
        'waveform yourself and say if you disagree with it.',
        {'reading_id': {'type': 'string', 'description': 'the reading id from v_ecg_readings'}},
        ['reading_id']),
    _fn('log_food',
        'Log something eaten (asks the user to confirm). EVERY nutrient is '
        'optional: an eating occasion with no numbers is a complete log, and '
        'you must never invent a calorie or macro figure to fill a field. Only '
        'pass a number the user told you or that is on a label they described.',
        {
          'date': {'type': 'string', 'description': 'YYYY-MM-DD, default today'},
          'meal': {'type': 'string', 'enum': ['breakfast', 'lunch', 'dinner', 'snack']},
          'label': {'type': 'string', 'description': 'what it was'},
          'time': {'type': 'string', 'description': 'HH:MM, optional'},
          'quantity': {'type': 'number'},
          'unit': {'type': 'string', 'description': 'g, ml, piece…'},
          'kcal': {'type': 'number'},
          'protein_g': {'type': 'number'},
          'carbs_g': {'type': 'number'},
          'fat_g': {'type': 'number'},
          'fibre_g': {'type': 'number'},
          'sugar_g': {'type': 'number'},
          'sat_fat_g': {'type': 'number'},
          'sodium_mg': {'type': 'number'},
          'iron_mg': {'type': 'number'},
          'calcium_mg': {'type': 'number'},
          'note': {'type': 'string'},
        }, ['meal', 'label']),
    _fn('log_journal_fields',
        'Record the user\'s own numbers for a day (asks them to confirm). This '
        'is where WATER and MOOD live. Fields: mood, sleep_quality, energy, '
        'stress, soreness (all 1–5), water_ml, caffeine_mg, alcohol_units, '
        'screens_min, weight_kg. Fields you do not pass are left as they are.',
        {
          'date': {'type': 'string', 'description': 'YYYY-MM-DD, default today'},
          'fields': {'type': 'object', 'description': 'field key -> number'},
          'time': {'type': 'string', 'description': 'HH:MM — only used by caffeine/alcohol'},
        }, ['fields']),
    _fn('add_completed_workout',
        'Log a workout that ALREADY HAPPENED (asks the user to confirm). Use '
        'this for "I ran this morning" — start_workout is only for one starting '
        'right now. The window is scored from the recorded 1 Hz data; a window '
        'with nothing recorded behind it is saved unscored, and the result says '
        'which.',
        {
          'date': {'type': 'string', 'description': 'YYYY-MM-DD, default today'},
          'start_time': {'type': 'string', 'description': 'HH:MM local, 24-h'},
          'duration_min': {'type': 'integer'},
          'type': {'type': 'string', 'description': 'run, ride, walk, strength, swim, yoga…'},
        }, ['start_time', 'duration_min', 'type']),
    _fn('add_medication',
        'Add or replace a medication/supplement schedule (asks the user to '
        'confirm). weekdays are 1=Monday…7=Sunday; pass them whenever the user '
        'says anything other than daily. This app does NOT check interactions '
        'and you must not imply that it does.',
        {
          'name': {'type': 'string'},
          'time': {'type': 'string', 'description': 'HH:MM, 24-h'},
          'weekdays': {'type': 'array', 'items': {'type': 'integer'}},
          'dose_value': {'type': 'number'},
          'dose_unit': {'type': 'string', 'description': 'mg, ml, tablet…'},
          'kind': {'type': 'string', 'enum': ['medication', 'supplement']},
        }, ['name', 'time']),
    _fn('mark_medication',
        'Record one scheduled dose (asks the user to confirm). "skipped" is a '
        'decision the user made; "not_taken" undoes a mark. They are different '
        'facts — do not collapse them.',
        {
          'name': {'type': 'string'},
          'date': {'type': 'string', 'description': 'YYYY-MM-DD, default today'},
          'time': {'type': 'string', 'description': 'HH:MM of the slot; default the first'},
          'state': {'type': 'string', 'enum': ['taken', 'skipped', 'not_taken']},
        }, ['name', 'state']),
    _fn('log_journal', 'Log a journal entry (asks the user to confirm).', {
      'date': {'type': 'string', 'description': 'YYYY-MM-DD, default today'},
      'tags': {'type': 'array', 'items': {'type': 'string'}}, 'note': {'type': 'string'},
    }),
    _fn('log_period', 'Log a period start (asks the user to confirm).',
        {'date': {'type': 'string', 'description': 'YYYY-MM-DD, default today'}}),
    _fn('start_workout', 'Start a live workout (asks the user to confirm).', {'type': {'type': 'string'}}),
    _fn('end_workout', 'End the active workout (asks the user to confirm).', {'workout_id': {'type': 'string'}}, ['workout_id']),
    _fn('set_step_goal', 'Set the daily step goal (asks the user to confirm).', {'goal': {'type': 'integer'}}, ['goal']),
    _fn('web_search',
        'Search the internet. Use it for anything that is not in their own '
        'data: population norms and percentiles (VO2 max for an age and sex), '
        'research, guidelines, sport rules, food facts, recent news. The '
        'query leaves the phone: keep it generic, never their name or other '
        'personal details. Returns findings with their sources.',
        {'query': {'type': 'string', 'description': 'what to look up, in plain words'}},
        ['query']),
    _fn('read_web_page',
        'Read one public web page as text, for a result whose snippet is not '
        'enough (a table of norms, the numbers in a study).',
        {'url': {'type': 'string'}}, ['url']),
    _fn('remember',
        'Keep a standing note about how they want you to work or about '
        'themselves, for every later chat and the daily outlook: "no '
        'emojis", "shorter answers", "training for a marathon in April". '
        'Call it whenever they ask you to remember something or state a '
        'lasting preference. One short sentence in the third person.',
        {
          'note': {'type': 'string'},
          'kind': {
            'type': 'string',
            'enum': ['goal', 'preference', 'about'],
            'description': 'goal: something they are working towards; '
                'preference: how they want you to coach or write; about: '
                'a fact about them, their life or routine',
          },
        },
        ['note', 'kind']),
    _fn('forget',
        'Drop a note kept with remember, when they take it back.',
        {'note': {'type': 'string', 'description': 'the note, or words from it'}},
        ['note']),
  ];
}

class CoachException implements Exception {
  final String message;
  CoachException(this.message);
  @override
  String toString() => message;
}
