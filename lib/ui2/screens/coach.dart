import 'dart:async';
import 'coach_text.dart';
import 'coach_chart_picker.dart';
import '../../coach/coach_chart_attachment.dart';
import '../../coach/coach_files.dart';
import '../../coach/coach_model_router.dart';
import 'coach_ask.dart';
// COACH — the door onto the agentic AI that was already built.
//
// `lib/coach` has had a working tool-calling loop for months: read-only SQL over
// the derived views, figures the app draws natively, and confirmation-gated
// writes. It had no screen, so none of it could run. This is the screen.
//
// Three rules this file keeps:
//
//   1. LOCAL FIRST. The app is zero-egress by design, so the setup screen offers
//      Ollama and LM Studio before it offers anyone's cloud. A cloud key is a
//      deliberate choice, and the screen says what leaving the device means.
//   2. EVERY WRITE IS CONFIRMED. `confirm` is wired to a real dialog carrying
//      the tool's own human-readable summary. There is no path from a tool call
//      to a write that does not pass through it, and a destructive action gets
//      its own wording rather than the same "Confirm" as an add.
//   3. NO SECOND DESIGN SYSTEM. Figures are `CoachFigure` (the app's own
//      painters); everything else is grammar.dart. The one thing that is not is
//      the markdown body, because there is no house widget for prose.

import '../../data/db.dart';
import '../../l10n/display_text.dart';
import 'dart:convert' show jsonEncode;

import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:image_picker/image_picker.dart';
import 'package:provider/provider.dart';
import 'package:url_launcher/url_launcher.dart';

import '../../l10n/app_localizations.dart';
import '../../ai/briefing.dart';
import '../../ai/briefing_engine.dart';
import '../../coach/coach_config.dart';
import '../../coach/coach_engine.dart';
import '../../state/ai_master.dart';
import '../../state/app_state.dart';
import '../ui2.dart';
import 'coach_a2ui_view.dart';
import 'coach_figures.dart';
import 'coach_history_sheet.dart';
import 'coach_memory_screen.dart';
import 'coach_parts.dart';
import 'coach_panel.dart';
import '../profile/profile.dart' show goto;
import '../profile/settings.dart' show settingsPage;
import 'ai_sent_screen.dart' show openAiSent;
import 'coach_workout.dart';
import '../../coach/workout_plan.dart';
import 'home_screen.dart' show go, pad, repoOf;
import 'journal_compose.dart' show OsTextField;
import 'plus_menu.dart' show showAnchoredMenu;

/// The coach's accent. Not a domain colour: the coach reads across all five.
const Color kCoachAccent = C.dialStrain;

/// Whether the coach has a model behind it — false when there is no
/// [CoachConfig] above us, which is every golden.
///
/// Home shows its coach button only when this is true. An icon that opens a
/// setup form nobody asked for is clutter on a screen built around three rings,
/// and the place to go and set the thing up is Profile, with the other
/// settings. [keyUnreadable] counts as configured: the key IS saved, this
/// process just could not read it through a locked keychain, and hiding the
/// button there would tell a configured user their coach had vanished.
bool coachReady(BuildContext c) {
  if (!AiMaster.on) return false;
  try {
    final cfg = c.watch<CoachConfig>();
    return cfg.configured || cfg.keyUnreadable;
  } catch (_) {
    return false;
  }
}

/// [coachReady] for an event handler, which must not listen.
///
/// `watch` outside `build` trips a provider assert, and the catch above turns
/// that into a plain "not configured" — so a tap handler asking [coachReady]
/// sends a fully configured user to the setup form every time.
bool coachReadyNow(BuildContext c) {
  if (!AiMaster.on) return false;
  try {
    final cfg = c.read<CoachConfig>();
    return cfg.configured || cfg.keyUnreadable;
  } catch (_) {
    return false;
  }
}

/// What the Profile row should say under "AI coach", or null when there is no
/// [CoachConfig] above this context at all.
///
/// Same try/catch as [coachReady] and for the same reason: the golden harness
/// mounts screens without the app's providers, and a throw there is a red test
/// about the harness rather than about the screen. Null and "Not set up" are
/// deliberately the same sentence to the reader — from the row's point of view
/// an unreadable config and an unset one both mean the setup form is what the
/// tap should open.
String? coachSubtitle(BuildContext c) {
  try {
    final cfg = c.watch<CoachConfig>();
    return cfg.configured
        ? cfg.model
        : (AppLocalizations.of(c)?.coachNotSetUp ?? 'Not set up');
  } catch (_) {
    return null;
  }
}

/// The coach, as a sheet over whatever is on screen. Every door into the
/// coach opens it this way (the floating button, quick actions, the outlook,
/// an ECG, Locus Age): a fresh conversation each time, the earlier ones under
/// Chats. [initialMessage] and [outlook] are as on [CoachScreen].
Future<void> openCoachSheet(
  BuildContext c, {
  String? initialMessage,
  BriefingPeriod? outlook,
  String? sessionId,
  CoachSeed? seed,
}) {
  // AI switched off in settings: nothing opens.
  if (!AiMaster.on) return Future.value();
  if (!coachReadyNow(c)) {
    go(c, const CoachSetup());
    return Future.value();
  }
  return openCoachPanel<void>(
    c,
    builder: (_) => CoachScreen(
        initialMessage: initialMessage,
        outlook: outlook,
        sessionId: sessionId,
        seed: seed),
  );
}

/// An answer the app has already written (a review of the screen the coach
/// button was pressed on), opened as the coach's first turn.
class CoachSeed {
  final String question, answer, title;
  const CoachSeed(this.question, this.answer, {this.title = ''});
}

/// The most of the screen the coach sheet grows to.
const double kCoachMaxHeight = .92;

/// The doors behind the composer's (+).
enum _Plus { newChat, chart, image, file, camera }

/// Documents one message can carry.
const _maxFiles = 3;

/// The most of one file that goes to the model; the rest is cut, and the
/// model is told so.
const _maxFileChars = 60000;

class CoachScreen extends StatefulWidget {
  /// A message to send the moment the engine is up — visibly, as the user's
  /// own turn, so the model runs its tools on it like any other question
  /// (nothing is injected as trusted prose). [startNewSession] opens a fresh
  /// conversation for it first.
  ///
  /// Every opening is a new conversation; earlier ones are under History.
  final String? initialMessage;

  /// Open on today's outlook for this period: the briefing (written now if
  /// there is none yet) is the coach's first turn, and the user can reply.
  final BriefingPeriod? outlook;

  /// Open on this past chat (from the history) instead of a new one.
  final String? sessionId;

  /// Open with this answer as the coach's first turn.
  final CoachSeed? seed;

  const CoachScreen({
    super.key,
    this.initialMessage,
    this.outlook,
    this.sessionId,
    this.seed,
  });

  @override
  State<CoachScreen> createState() => _CoachScreenState();
}

class _CoachScreenState extends State<CoachScreen> {
  CoachEngine? _engine;
  final List<CoachItem> _items = [];
  CoachItem? _streamingItem;
  final _input = TextEditingController();
  final _scroll = ScrollController();
  bool _busy = false;
  String? _status;

  /// What waits in the composer to go with the next message.
  final List<CoachImage> _images = [];
  final List<CoachFile> _files = [];
  final List<CoachChartAttachment> _charts = [];

  /// The coach's open multiple-choice question, waiting for the person.
  ({String id, Completer<AskAnswer?> done})? _ask;
  final _inputFocus = FocusNode();

  /// The last question asked, for Retry on an error.
  String? _lastAsked;
  final _plusKey = GlobalKey();

  /// Scrolled up far enough from the newest line to offer the way back.
  bool _farFromEnd = false;

  @override
  void initState() {
    super.initState();
    // The send arrow lights once there is something to send.
    _input.addListener(() {
      if (mounted) setState(() {});
    });
    _scroll.addListener(() {
      final far = _scroll.hasClients &&
          _scroll.position.maxScrollExtent - _scroll.offset > S.x16 * 2;
      if (far != _farFromEnd && mounted) setState(() => _farFromEnd = far);
    });
    WidgetsBinding.instance.addPostFrameCallback((_) => _initEngine());
  }

  Future<void> _initEngine() async {
    if (!mounted) return;
    final repo = repoOf(context);
    if (repo == null) {
      setState(() => _starting = false);
      return;
    }
    // A local count of coach opens; leaves the phone only inside a database
    // the user chose to contribute.
    unawaited(LocalDb.bumpUsageCounter('coach_open'));
    final app = context.read<AppState>();
    final cfg = context.read<CoachConfig>();
    final engine = CoachEngine(
      config: cfg,
      api: repo,
      storageKey: (app.user?['id'] ?? 'local').toString(),
    );
    // Never the last conversation carried on: a new one each time, and the
    // old ones a tap away under History.
    engine.newSession();
    setState(() {
      _engine = engine;
      _starting = false;
      _items.clear();
    });
    if (widget.sessionId case final id?) await _openSession(id);
    if (!mounted) return;
    if (widget.outlook case final period?) {
      await _openOutlook(engine, period);
      if (!mounted) return;
    }
    if (widget.seed case final s?) {
      engine.seedAnswer(s.question, s.answer, title: s.title);
      setState(() {
        _items
          ..clear()
          ..addAll(engine.transcript);
      });
    }
    final first = widget.initialMessage;
    if (first != null && first.trim().isNotEmpty && !_sentInitial) {
      _sentInitial = true;
      await _send(first);
    }
  }

  bool _sentInitial = false;

  /// Until the engine is up: the mark writes itself, rather than the
  /// no-data card flashing past.
  bool _starting = true;

  /// Today's outlook as the coach's first turn. The stored briefing when there
  /// is one (the morning's stands in until the evening one exists), otherwise
  /// one is written now.
  Future<void> _openOutlook(CoachEngine engine, BriefingPeriod period) async {
    final shown = resolveBriefingToShow(
      period,
      BriefingStore.read(period),
      BriefingStore.read(BriefingPeriod.morning),
    );
    var b = shown.briefing;
    if (b == null) {
      final repo = repoOf(context);
      final cfg = context.read<CoachConfig>();
      if (repo == null) return;
      setState(() {
        _busy = true;
        _status = 'Writing your outlook…';
      });
      try {
        b = await BriefingEngine(config: cfg, repo: repo).generate(period);
      } catch (e) {
        if (mounted) {
          setState(() => _items.add(CoachItem.error(e is CoachException
              ? e.message
              : (AppLocalizations.of(context)?.coachSomethingWrong('$e') ??
                  'Something went wrong: $e'))));
        }
      } finally {
        if (mounted) {
          setState(() {
            _busy = false;
            _status = null;
          });
        }
      }
    }
    if (b == null || !mounted) return;
    final text = b.oneLiner == 'Nothing stood out tonight.'
        ? uiText(context, b.oneLiner)
        : plainOneLiner(b.oneLiner);
    // The outlook itself opens with its greeting; the one-liner above it is
    // the home card's. An older, bullets-only one keeps its one-liner.
    final body = b.breakdownMd.trim();
    engine.seedAnswer(
      'What is my outlook for today?',
      body.startsWith('Hi')
          ? body
          : [text, if (body.isNotEmpty) body].join('\n\n'),
      title: 'Daily Outlook',
    );
    setState(() {
      _items
        ..clear()
        ..addAll(engine.transcript);
    });
  }

  /// The composer's (+): a new conversation, or a picture or a file to send.
  Future<void> _plus() async {
    final box = _plusKey.currentContext?.findRenderObject() as RenderBox?;
    if (box == null || !box.hasSize) return;
    final at = box.localToGlobal(Offset.zero) & box.size;
    final pick = await showAnchoredMenu<_Plus>(context, at, [
      (_Plus.newChat, LucideIcons.messageSquarePlus, 'New conversation'),
      (_Plus.chart, LucideIcons.chartLine, 'Attach chart'),
      (_Plus.image, LucideIcons.image, 'Upload image'),
      (_Plus.file, LucideIcons.fileText, 'Upload file'),
      (_Plus.camera, LucideIcons.camera, 'Take picture'),
    ]);
    if (!mounted) return;
    switch (pick) {
      case _Plus.newChat:
        _newChat();
      case _Plus.chart:
        await _pickChart();
      case _Plus.image:
        await _pickImage(ImageSource.gallery);
      case _Plus.camera:
        await _pickImage(ImageSource.camera);
      case _Plus.file:
        await _pickFile();
      case null:
        break;
    }
  }

  /// A metric's chart from Trend View, to ask about.
  Future<void> _pickChart() async {
    final a = await pickCoachChart(context);
    if (a == null || !mounted) return;
    setState(() {
      _charts.removeWhere(
          (x) => x.metricId == a.metricId && x.from == a.from);
      if (_charts.length >= kCoachMaxCharts) _charts.removeAt(0);
      _charts.add(a);
    });
  }

  void _attachError(String message) {
    if (mounted) setState(() => _items.add(CoachItem.error(message)));
  }

  /// A picture, scaled down on the phone before it is ever read: a 1600 px
  /// JPEG is plenty for a model to read a label or a plate, and a fraction of
  /// the original's size.
  Future<void> _pickImage(ImageSource source) async {
    try {
      final x = await ImagePicker().pickImage(
        source: source,
        maxWidth: 1600,
        maxHeight: 1600,
        imageQuality: 80,
      );
      if (x == null) return;
      final bytes = await x.readAsBytes();
      if (!mounted) return;
      if (bytes.length > CoachImage.maxBytes) {
        _attachError('That picture is too large to send '
            '(${bytes.length ~/ 1024} KB; the limit is '
            '${CoachImage.maxBytes ~/ 1024} KB).');
        return;
      }
      setState(() {
        // Three at most: the oldest makes way.
        if (_images.length >= 3) _images.removeAt(0);
        _images.add(CoachImage(x.mimeType ?? imageMimeFor(x.name), bytes));
      });
    } catch (e) {
      _attachError(source == ImageSource.camera
          ? 'The camera could not be opened: $e'
          : 'The picture could not be opened: $e');
    }
  }

  /// Documents (PDF, Word, Excel, CSV, text, GPX), read on the phone and sent
  /// after the question. One that cannot be read says so instead of going.
  Future<void> _pickFile() async {
    try {
      final r = await FilePicker.platform.pickFiles(
        type: FileType.custom,
        allowedExtensions: kCoachFileExts,
        allowMultiple: true,
        withData: true,
      );
      if (r == null || !mounted) return;
      final native = _engine?.config.api == CoachApi.responses;
      for (final f in r.files) {
        final bytes = f.bytes;
        if (bytes == null) {
          _attachError('${f.name} could not be opened.');
          continue;
        }
        var file = readCoachFile(f.name, bytes);
        // A provider that reads PDFs itself does not need our text.
        if (!file.readable &&
            file.kind == CoachFileKind.pdf &&
            native &&
            bytes.length <= kCoachFileMaxBytes) {
          file = CoachFile(
              name: f.name,
              size: bytes.length,
              kind: file.kind,
              pdfBytes: bytes);
        }
        if (!file.readable) {
          _attachError('${f.name} was not attached: ${file.problem}.');
          continue;
        }
        if (_files.length >= _maxFiles) {
          _attachError('${f.name} was not attached: $_maxFiles files at most '
              'go with one message.');
          continue;
        }
        if (!mounted) return;
        setState(() => _files.add(file));
        if (file.clipped) {
          _attachError('${f.name} is long: only its first '
              '$kCoachFileMaxChars characters go to the coach.');
        }
      }
    } catch (e) {
      _attachError('The file could not be opened: $e');
    }
  }

  @override
  void dispose() {
    if (_ask != null && !_ask!.done.isCompleted) _ask!.done.complete(null);
    _inputFocus.dispose();
    _input.dispose();
    _scroll.dispose();
    // Not `_engine?.dispose()`: a `send` can still be in flight (a local
    // model's first response can take minutes), and closing the shared HTTP
    // client out from under it aborts the request instead of letting it land.
    // `requestDispose` defers the actual close until `send`'s own `finally`
    // sees it — see coach_engine.dart.
    _engine?.requestDispose();
    super.dispose();
  }

  /// Ask the latest question again for a new answer.
  Future<void> _regenerate() async {
    final engine = _engine;
    final q = engine?.takeBackLastTurn();
    if (engine == null || q == null) return;
    setState(() {
      _items
        ..clear()
        ..addAll(engine.transcript);
    });
    // A file sent with it goes again, but the bubble shows the question.
    final i = q.indexOf('\n\n--- ');
    await _send(q, display: i < 0 ? null : q.substring(0, i));
  }

  Future<void> _send(String text, {String? display}) async {
    var t = text.trim();
    final engine = _engine;
    // A question is open: whatever they type is their own answer to it.
    final open = _ask;
    if (open != null && t.isNotEmpty) {
      _input.clear();
      _answerAsk(AskAnswer(const [], other: t));
      return;
    }
    final images = List<CoachImage>.of(_images);
    final files = List<CoachFile>.of(_files);
    final charts = List<CoachChartAttachment>.of(_charts);
    final attached = images.isNotEmpty || files.isNotEmpty || charts.isNotEmpty;
    if ((t.isEmpty && !attached) || _busy || engine == null) return;
    if (t.isEmpty) {
      t = charts.isNotEmpty
          ? (charts.length == 1
              ? 'What do you see in this chart?'
              : 'What do you see in these charts?')
          : images.isNotEmpty
              ? 'Have a look at this picture.'
              : 'Have a look at this file.';
    }
    _lastAsked = t;
    // The bubble names what went with the question; the file itself goes to
    // the model in full, after it.
    final shown = display ??
        (images.isEmpty
            ? (charts.isEmpty ? null : t)
            : [
                t,
                if (images.length == 1) '(a picture attached)',
                if (images.length > 1) '(${images.length} pictures attached)',
              ].join('\n'));
    // The documents' text is added by the engine, after the question.
    final sent = [t, for (final ch in charts) ch.toModelText()].join('\n\n');
    _input.clear();
    setState(() {
      _busy = true;
      _images.clear();
      _files.clear();
      _charts.clear();
    });
    // Read before the await: `send` can outlive this screen.
    final app = context.read<AppState>();
    var wrote = false;
    try {
      // `send` can block for up to 120 s, so every callback below can land after
      // the user has popped the screen.
      await engine.send(
        sent,
        images: images,
        files: files,
        ask: (req) {
          final done = Completer<AskAnswer?>();
          if (!mounted) return Future.value(null);
          setState(() {
            _status = null;
            _ask = (id: req.id, done: done);
          });
          _scrollDown();
          return done.future;
        },
        shown: shown,
        figures: [for (final ch in charts) ch.toFigure()],
        onDelta: (delta) {
          if (!mounted) return;
          setState(() {
            _status = null;
            if (_streamingItem == null) {
              _streamingItem = CoachItem.assistant(delta);
              _items.add(_streamingItem!);
            } else {
              final newContent = '${_streamingItem!.text ?? ''}$delta';
              _streamingItem = CoachItem.assistant(newContent);
              _items[_items.length - 1] = _streamingItem!;
            }
          });
          _scrollDown();
        },
        onItem: (it) {
          if (!mounted) return;
          setState(() {
            if (it.kind == CoachItemKind.assistant && _streamingItem != null) {
              _items.removeLast();
              _streamingItem = null;
            }
            _items.add(it);
          });
          _scrollDown();
        },
        onStatus: (s) {
          if (mounted) setState(() => _status = s);
        },
        confirm: (req) async {
          final ok = await _confirm(req);
          if (ok) wrote = true;
          return ok;
        },
      );
    } catch (e) {
      if (mounted) {
        setState(() {
          _items.add(
            CoachItem.error(
              e is CoachException
                  ? e.message
                  : (AppLocalizations.of(context)?.coachSomethingWrong('$e') ??
                      'Something went wrong: $e'),
            ),
          );
        });
      }
    } finally {
      _streamingItem = null;
      if (mounted) {
        setState(() {
          _busy = false;
          _status = null;
        });
      }
      await engine.persist(); // survive reopen
      // A confirmed write can change what the reminders should say — a dose
      // marked or added, a day rated — and they are armed ahead of time.
      if (wrote) await app.refreshAiReminders();
      _scrollDown();
    }
  }

  /// The person answered the open question: hand it back to the engine.
  void _answerAsk(AskAnswer a) {
    final open = _ask;
    if (open == null) return;
    _ask = null;
    if (!open.done.isCompleted) open.done.complete(a);
    // The engine writes the answer into the card; draw it after that.
    scheduleMicrotask(() {
      if (mounted) setState(() {});
    });
  }

  /// THE write gate. Every action tool routes through here, and the dialog
  /// carries the tool's own summary rather than a generic "the AI wants to do
  /// something" — a confirmation that does not say what it confirms is a tap
  /// target, not consent.
  Future<bool> _confirm(ActionRequest req) async {
    final destructive = req.tool.startsWith('delete_');
    final p = P.of(context);
    final l = AppLocalizations.of(context);
    final ok = await showAppDialog<bool>(
      context,
      builder: (d) => AppDialog(
        title: uiText(context, req.title),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              coachActionSummary(context, req),
              style: F.body.copyWith(color: p.ink2, height: 1.4),
            ),
            const SizedBox(height: S.x3),
            Text(
              destructive
                  ? (l?.coachDestructiveWarning ??
                      'This removes data from this device and cannot be undone.')
                  : (l?.coachSafeWarning ?? 'Nothing is written until you tap below.'),
              style: F.cap.copyWith(color: p.ink3),
            ),
          ],
        ),
        actions: [
          SheetActions(
            cancel: l?.actionCancel ?? 'Cancel',
            go: destructive
                ? (l?.coachDeleteIt ?? 'Delete it')
                : (l?.coachSaveIt ?? 'Save it'),
            destructive: destructive,
            onCancel: () => Navigator.of(d).pop(false),
            onGo: () => Navigator.of(d).pop(true),
          ),
        ],
      ),
    );
    return ok ?? false;
  }

  void _newChat() {
    _engine?.newSession();
    setState(_items.clear);
  }

  Future<void> _openSession(String id) async {
    await _engine?.openSession(id);
    if (!mounted) return;
    setState(() {
      _items
        ..clear()
        ..addAll(_engine?.transcript ?? const []);
    });
    _scrollDown();
  }

  void _scrollDown() {
    if (!mounted) return;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted && _scroll.hasClients) {
        _scroll.animateTo(
          _scroll.position.maxScrollExtent,
          duration: motion(context, Motion.slow),
          curve: Curves.easeOut,
        );
      }
    });
  }

  /// The history icon: past chats by day, as the reference's sheet.
  Future<void> _menu() async {
    final engine = _engine;
    if (engine == null) return;
    await openCoachHistory(
      context,
      storageKey: engine.storageKey,
      onOpen: (id) => unawaited(_openSession(id)),
      onDeleted: (id) {
        if (id != engine.sessionId || !mounted) return;
        engine.newSession();
        setState(_items.clear);
      },
    );
  }

  /// The model the coach runs on, for its tag.
  String _modelLabel(BuildContext c, CoachConfig cfg) => cfg.configured
      ? cfg.model
      : (AppLocalizations.of(c)?.coachNotSetUp ?? 'Not set up');

  /// The lightbulb: what the coach knows about you. A past chat or the
  /// snapshot opens here, in this sheet, once the page has closed.
  void _memory(BuildContext c) {
    final key = _engine?.storageKey ??
        (c.read<AppState>().user?['id'] ?? 'local').toString();
    goto(
      c,
      CoachMemoryScreen(
        storageKey: key,
        onOpenChat: (id) {
          Navigator.of(context).pop();
          unawaited(_openSession(id));
        },
        onSent: () => openAiSent(c),
      ),
    );
  }

  Widget _historyButton(BuildContext c) => Pressable(
        onTap: _menu,
        semanticLabel: AppLocalizations.of(c)?.coachMenuSemantic ??
            'Chats and AI settings',
        child: const SizedBox.square(
          dimension: S.tap,
          child: Icon(LucideIcons.history, size: I.lg, color: C.white),
        ),
      );

  /// The sheet's top: the grab bar, the coach's tag, and past chats.
  Widget _sheetHeader(BuildContext c, CoachConfig cfg) => Padding(
        padding: const EdgeInsets.fromLTRB(S.x4, S.x2, S.x2, S.x1),
        child: Column(children: [
          _handle(c),
          const SizedBox(height: S.x2),
          Row(children: [
            if (widget.outlook == null) ...[
              // The model's tag opens its settings: the model, the tone,
              // emojis and the rest of how it answers.
              Flexible(
                child: Pressable(
                  onTap: () => go(c, const CoachSetup()),
                  semanticLabel: 'AI model and answer style',
                  child: CoachTag(_modelLabel(c, cfg)),
                ),
              ),
              const Spacer(),
            ] else ...[
              // Two buttons' width on the left too, so the title is centred.
              const SizedBox(width: S.tap * 2 - S.x2),
              Expanded(
                child: Text('DAILY OUTLOOK',
                    textAlign: TextAlign.center,
                    style: F.caps.copyWith(
                        color: C.white,
                        fontWeight: FontWeight.w700,
                        letterSpacing: 1.6)),
              ),
            ],
            _historyButton(c),
            // My memory, as the reference keeps it beside History.
            Pressable(
              onTap: () => _memory(c),
              semanticLabel: 'My memory',
              child: const SizedBox.square(
                dimension: S.tap,
                child: Icon(LucideIcons.lightbulb, size: I.lg, color: C.white),
              ),
            ),
          ]),
        ]),
      );

  /// The grab bar. In the panel it is the handle that pulls the panel shut,
  /// with room around it for a thumb.
  Widget _handle(BuildContext c) {
    final bar = Container(
      width: S.x10,
      height: S.x1,
      decoration: BoxDecoration(
          color: C.white.withValues(alpha: .3), borderRadius: R.rPill),
    );
    final panel = CoachPanelScope.maybeOf(c);
    if (panel == null) return bar;
    return panel.handle(SizedBox(
      width: double.infinity,
      height: S.x6,
      child: Center(child: bar),
    ));
  }

  /// Open with the keyboard up, ready to type, unless the panel opened on
  /// something to read first.
  bool _typeFirst(BuildContext c) =>
      CoachPanelScope.maybeOf(c) != null &&
      widget.initialMessage == null &&
      widget.outlook == null &&
      widget.sessionId == null &&
      widget.seed == null;

  @override
  Widget build(BuildContext c) =>
      Builder(builder: _build);

  Widget _build(BuildContext c) {
    final p = P.of(c);
    final cfg = c.watch<CoachConfig>();
    final ready = cfg.configured && _engine != null;
    final replies = ready && !_busy ? _replies() : const <String>[];
    final panel = CoachPanelScope.maybeOf(c);
    panel?.tall(_items.isNotEmpty || _busy);
    // The sheet is as tall as what it holds, up to [kCoachMaxHeight] of the
    // screen: short while empty, growing with the conversation.
    final body = Stack(children: [
          _body(c, p, cfg),
          if (_farFromEnd)
            Positioned(
              left: 0,
              right: 0,
              bottom: S.x2,
              child: Center(child: CoachScrollDown(onTap: _scrollDown)),
            ),
        ]);
    final column = Column(
        mainAxisSize: panel == null ? MainAxisSize.min : MainAxisSize.max,
        children: [
      _sheetHeader(c, cfg),
      if (panel == null) Flexible(child: body) else Expanded(child: body),
      if (replies.isNotEmpty) ...[
        CoachReplyChips(replies, onTap: _send),
        const SizedBox(height: S.x2),
      ],
      if (ready) _composer(c, p),
    ]);
    // In the panel, the panel is the ground and the size.
    if (panel != null) return SafeArea(top: false, child: column);
    return ConstrainedBox(
      constraints: BoxConstraints(
          maxHeight: MediaQuery.sizeOf(c).height * kCoachMaxHeight),
      child: ClipRRect(
        borderRadius: const BorderRadius.vertical(top: Radius.circular(R.xxl)),
        child: CoachGround(
          child: SafeArea(top: false, child: column),
        ),
      ),
    );
  }

  /// The latest answer's suggested replies, until the person says anything.
  List<String> _replies() {
    for (var i = _items.length - 1; i >= 0; i--) {
      final it = _items[i];
      if (it.kind == CoachItemKind.user || it.kind == CoachItemKind.error) {
        return const [];
      }
      if (it.kind == CoachItemKind.assistant && it.replies.isNotEmpty) {
        return it.replies;
      }
    }
    return const [];
  }

  Widget _body(BuildContext c, P p, CoachConfig cfg) {
    final l = AppLocalizations.of(c);
    // The key IS saved, this process just could not read it. Showing the setup
    // wall here would tell the user their key is gone and invite them to paste
    // it again.
    if (cfg.keyUnreadable) {
      return ListView(
        shrinkWrap: true,
        padding: pad,
        children: [
          const SizedBox(height: S.x4),
          StatusCard(
            l?.coachKeyStillSavedTitle ?? 'Your key is still saved',
            l?.coachKeyStillSavedBody ??
                'It could not be read from the keychain this time, which happens '
                    'when the app is woken while the phone is locked.',
            fix: l?.coachTryAgainFix ?? 'Try again',
            icon: LucideIcons.lock,
            onFix: () async {
              await cfg.refreshKeyOnResume();
              if (mounted) setState(() {});
            },
          ),
        ],
      );
    }
    if (!cfg.configured) {
      return ListView(
        shrinkWrap: true,
        padding: pad,
        children: [
          const SizedBox(height: S.x4),
          StatusCard(
            l?.coachNotSetUpTitle ?? 'The coach is not set up',
            l?.coachNotSetUpBody ??
                'Pick a model on your own computer, or any OpenAI-compatible provider with your own key. Nothing goes through Locus either way.',
            fix: l?.coachChooseModelFix ?? 'Choose a model',
            leading: const IconChip.coach(C.slate, neutral: true),
            onFix: () => go(c, const CoachSetup()),
          ),
        ],
      );
    }
    if (_engine == null && _starting) {
      return const Center(child: LocusMark(size: S.x12, loop: true));
    }
    if (_engine == null) {
      return ListView(
        shrinkWrap: true,
        padding: pad,
        children: [
          const SizedBox(height: S.x4),
          StatusCard(
            l?.coachNoDataTitle ?? 'No data to read yet',
            l?.coachNoDataBody ??
                'The coach answers from your scored days, and there are none on this phone yet. Wear the band overnight and sync in the morning.',
            icon: LucideIcons.database,
          ),
        ],
      );
    }
    if (_items.isEmpty && !_busy) {
      return ListView(
        shrinkWrap: true,
        padding: const EdgeInsets.fromLTRB(S.x4, S.x6, S.x4, S.x6),
        children: [
          const Center(child: AiOrb(size: S.x12 + S.x4)),
          const SizedBox(height: S.x4),
          Text(
            'How can I help?',
            textAlign: TextAlign.center,
            style: F.t1.copyWith(color: p.ink),
          ),
          const SizedBox(height: S.x2),
          Text(
            l?.coachIntroBody ??
                'Ask about anything the app measures, and it can log food, '
                    'water, workouts, doses and how you felt — always asking '
                    'first.',
            textAlign: TextAlign.center,
            style: F.cap.copyWith(color: p.ink3, height: 1.5),
          ),
        ],
      );
    }
    final waiting = _busy && _streamingItem == null && _ask == null;
    final lastAnswer =
        _items.lastIndexWhere((i) => i.kind == CoachItemKind.assistant);
    // The lines fade out into the composer rather than stop at a hard edge.
    return ShaderMask(
      blendMode: BlendMode.dstIn,
      shaderCallback: (r) => LinearGradient(
        begin: Alignment.topCenter,
        end: Alignment.bottomCenter,
        colors: [C.white, C.white, C.white.withValues(alpha: 0)],
        stops: const [0, .88, 1],
      ).createShader(r),
      child: ListView.builder(
      shrinkWrap: true,
      controller: _scroll,
      padding: const EdgeInsets.fromLTRB(S.x4, S.x2, S.x4, S.x10),
      itemCount: _items.length + (waiting ? 1 : 0),
      itemBuilder: (_, i) {
        if (i == _items.length) {
          return _Thinking(
            status: _status == null
                ? null
                : coachPresentationText(AppLocalizations.of(context), _status!),
          );
        }
        final asked = _lastAsked;
        return _Bubble(
          item: _items[i],
          onAlternatives: !_busy && i == _items.length - 1 ||
                  !_busy && i == _items.length - 2 &&
                      _items.last.kind == CoachItemKind.assistant
              ? () => _send('Give me different options.')
              : null,
          streaming: identical(_items[i], _streamingItem),
          // A card's button speaks for them: their bubble shows the words,
          // the coach also reads the A2UI action behind them.
          onA2uiAction: _busy
              ? null
              : (said, msg) => _send(
                  '$said\n\n[A2UI action] ${jsonEncode(msg)}',
                  display: said),
          onRegenerate: !_busy && i == lastAnswer ? _regenerate : null,
          askOpenId: _ask?.id,
          onAskConfirm: (picks) => _answerAsk(AskAnswer(picks)),
          onAskOther: () => _inputFocus.requestFocus(),
          // Only the latest error, and only once nothing is on its way.
          // ponytail: the failed question stays in the history, so a retry
          // sends it a second time; models take two user turns in a row.
          onRetry: i == _items.length - 1 &&
                  _items[i].kind == CoachItemKind.error &&
                  asked != null &&
                  !_busy
              ? () => _send(asked)
              : null,
        );
      },
      ),
    );
  }

  /// The (+) square, and the message box: a dark field in a violet-to-blue
  /// edge with the send arrow inside it.
  Widget _composer(BuildContext c, P p) {
    final l = AppLocalizations.of(c);
    final attached =
        _images.isNotEmpty || _files.isNotEmpty || _charts.isNotEmpty;
    final asking = _ask != null;
    final canSend =
        (!_busy || asking) && (_input.text.trim().isNotEmpty || (attached && !asking));
    return Padding(
      padding: EdgeInsets.fromLTRB(
          S.x4, S.x1, S.x4, S.x3 + MediaQuery.of(c).viewInsets.bottom),
      child: Column(mainAxisSize: MainAxisSize.min, children: [
        if (attached) _attachments(c, p),
        Row(crossAxisAlignment: CrossAxisAlignment.end, children: [
          KeyedSubtree(
            key: _plusKey,
            child: Pressable(
              onTap: _busy ? null : _plus,
              semanticLabel: 'New conversation, a chart, a picture or a file',
              child: Container(
                width: S.tap + S.x1,
                height: S.tap + S.x1,
                decoration: const BoxDecoration(
                    color: C.coachPlus, borderRadius: R.rLg),
                child: Icon(LucideIcons.plus,
                    size: I.lg, color: _busy ? p.ink3 : C.white),
              ),
            ),
          ),
          const SizedBox(width: S.x3),
          Expanded(
            child: CoachMessageBox(
                child: Row(children: [
                  Expanded(
                    child: Semantics(
                      label: l?.coachAskLabel ?? 'Ask the coach',
                      textField: true,
                      child: AppField(
                        controller: _input,
                        minLines: 1,
                        maxLines: 4,
                        enabled: !_busy || asking,
                        focusNode: _inputFocus,
                        textInputAction: TextInputAction.send,
                        onSubmitted: _busy && !asking ? null : _send,
                        bare: true,
                        autofocus: _typeFirst(c),
                        hint: 'Ask Locus anything',
                      ),
                    ),
                  ),
                  Pressable(
                    semanticLabel: l?.coachSendLabel ?? 'Send',
                    onTap: canSend ? () => _send(_input.text) : null,
                    child: SizedBox.square(
                      dimension: S.tap,
                      child: Icon(LucideIcons.arrowUp,
                          size: I.md, color: canSend ? C.white : p.ink3),
                    ),
                  ),
                ]),
            ),
          ),
        ]),
      ]),
    );
  }

  /// What will go with the next message: each picture as a thumbnail and the
  /// file by name, each with its own cross.
  Widget _attachments(BuildContext c, P p) {
    Widget remove(String label, VoidCallback onTap) => Pressable(
          onTap: onTap,
          semanticLabel: label,
          child: Icon(LucideIcons.x, size: I.sm, color: p.ink2),
        );
    return Padding(
      padding: const EdgeInsets.only(left: S.x2, bottom: S.x2),
      child: Align(
        alignment: Alignment.centerLeft,
        child: Wrap(
          spacing: S.x2,
          runSpacing: S.x2,
          crossAxisAlignment: WrapCrossAlignment.center,
          children: [
            for (var i = 0; i < _images.length; i++)
              Row(mainAxisSize: MainAxisSize.min, children: [
                ClipRRect(
                  borderRadius: R.rSm,
                  child: Image.memory(_images[i].bytes,
                      width: S.x12, height: S.x12, fit: BoxFit.cover),
                ),
                remove('Remove the picture',
                    () => setState(() => _images.removeAt(i))),
              ]),
            for (var i = 0; i < _charts.length; i++)
              Container(
                padding: const EdgeInsets.only(left: S.x3),
                decoration: BoxDecoration(color: p.card2, borderRadius: R.rMd),
                child: Row(mainAxisSize: MainAxisSize.min, children: [
                  SizedBox(
                    width: S.x8,
                    height: S.x5,
                    child: CustomPaint(
                      painter: _SparkPainter(
                        [for (final d in _charts[i].days) _charts[i].daily[d]],
                        p.on(C.dialStrain),
                      ),
                    ),
                  ),
                  const SizedBox(width: S.x2),
                  ConstrainedBox(
                    constraints: const BoxConstraints(maxWidth: 180),
                    child: Text(
                        '${_charts[i].title} · ${_charts[i].rangeLabel}',
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: F.cap.copyWith(color: p.ink)),
                  ),
                  remove('Remove ${_charts[i].title}',
                      () => setState(() => _charts.removeAt(i))),
                ]),
              ),
            for (var i = 0; i < _files.length; i++)
              CoachFileChipView(
                file: CoachFileChip(
                    _files[i].name, _files[i].size, _files[i].kind),
                onRemove: () => setState(() => _files.removeAt(i)),
              ),
          ],
        ),
      ),
    );
  }
}

/// A chart chip's line: the values across the range, gaps left open.
class _SparkPainter extends CustomPainter {
  final List<double?> values;
  final Color ink;
  _SparkPainter(this.values, this.ink);

  @override
  void paint(Canvas canvas, Size size) {
    final xs = [for (final v in values) ?v];
    if (xs.isEmpty) return;
    var lo = xs.first, hi = xs.first;
    for (final v in xs) {
      if (v < lo) lo = v;
      if (v > hi) hi = v;
    }
    final span = hi - lo == 0 ? 1.0 : hi - lo;
    final step = values.length < 2 ? 0.0 : size.width / (values.length - 1);
    final paint = Paint()
      ..color = ink
      ..style = PaintingStyle.stroke
      ..strokeWidth = S.half
      ..strokeCap = StrokeCap.round;
    final path = Path();
    var open = false;
    for (var i = 0; i < values.length; i++) {
      final v = values[i];
      if (v == null) {
        open = false;
        continue;
      }
      final o = Offset(i * step, size.height - (v - lo) / span * size.height);
      if (open) {
        path.lineTo(o.dx, o.dy);
      } else {
        path.moveTo(o.dx, o.dy);
        open = true;
      }
    }
    canvas.drawPath(path, paint);
  }

  @override
  bool shouldRepaint(_SparkPainter old) =>
      old.values != values || old.ink != ink;
}

/// The media type for a picked picture whose picker did not say.
String imageMimeFor(String name) {
  final n = name.toLowerCase();
  if (n.endsWith('.png')) return 'image/png';
  if (n.endsWith('.webp')) return 'image/webp';
  if (n.endsWith('.gif')) return 'image/gif';
  return 'image/jpeg';
}

/// [text] as it goes to the model: whole, or its first [_maxFileChars]
/// characters with a line saying the rest was left out.
String clipFileText(String text) => text.length <= _maxFileChars
    ? text
    : '${text.substring(0, _maxFileChars)}\n'
        '[the rest of the file, ${text.length - _maxFileChars} more '
        'characters, was left out]';

/// Waiting on the model: three dots, and what it is doing if it says.
class _Thinking extends StatefulWidget {
  final String? status;
  const _Thinking({this.status});

  @override
  State<_Thinking> createState() => _ThinkingState();
}

class _ThinkingState extends State<_Thinking>
    with SingleTickerProviderStateMixin {
  late final AnimationController _t =
      AnimationController(vsync: this, duration: Motion.typing);

  @override
  void initState() {
    super.initState();
    // Round again until the dots are gone or motion is turned off.
    _t.addStatusListener((s) {
      if (s == AnimationStatus.completed && mounted && Motion.enabled(context)) {
        _t.forward(from: 0);
      }
    });
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    // Reduced motion: three still dots say the same thing.
    if (Motion.enabled(context)) {
      if (!_t.isAnimating) _t.forward(from: 0);
    } else {
      _t.stop();
    }
  }

  @override
  void dispose() {
    _t.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext c) {
    final p = P.of(c);
    return Padding(
      padding: const EdgeInsets.only(bottom: S.x5),
      child: Row(children: [
        AnimatedBuilder(
          animation: _t,
          builder: (_, _) => Row(mainAxisSize: MainAxisSize.min, children: [
            for (var i = 0; i < 3; i++)
              Padding(
                padding: const EdgeInsets.only(right: S.x1),
                child: Opacity(
                  // Each dot peaks a third of a turn after the one before.
                  opacity: .35 +
                      .65 *
                          (1 - ((_t.value * 3 - i) % 3).clamp(0.0, 1.0)),
                  child: Container(
                    width: 7,
                    height: 7,
                    decoration:
                        BoxDecoration(color: p.ink2, shape: BoxShape.circle),
                  ),
                ),
              ),
          ]),
        ),
        if (widget.status != null) ...[
          const SizedBox(width: S.x2),
          Expanded(
            child: Text(widget.status!,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: F.cap.copyWith(color: p.ink3)),
          ),
        ],
      ]),
    );
  }
}

/// One transcript entry: the person's turn in a bubble on the right, the
/// coach's on the ground, its figures in a coach card.
class _Bubble extends StatelessWidget {
  final CoachItem item;

  /// Still arriving: no copy row yet, and the replies line held back.
  final bool streaming;

  /// Answer again; null shows no button (only the latest answer has one).
  final VoidCallback? onRegenerate;

  /// An error's Retry; null shows none.
  final VoidCallback? onRetry;

  /// Ask for other workouts; only on the latest proposal.
  final VoidCallback? onAlternatives;

  /// A button on an A2UI card was tapped; null while an answer is on its way.
  final A2uiActionHandler? onA2uiAction;

  /// The id of the coach's open question, and what its card calls.
  final String? askOpenId;
  final ValueChanged<List<String>>? onAskConfirm;
  final VoidCallback? onAskOther;
  const _Bubble({
    required this.item,
    this.askOpenId,
    this.onAskConfirm,
    this.onAskOther,
    this.onAlternatives,
    this.onA2uiAction,
    this.streaming = false,
    this.onRegenerate,
    this.onRetry,
  });

  @override
  Widget build(BuildContext c) {
    Widget figure(Map<String, dynamic> spec) => Padding(
          padding: const EdgeInsets.only(bottom: S.x5),
          child: CoachCard(
            padding: const EdgeInsets.all(S.x3),
            child: CoachFigure(spec: spec),
          ),
        );
    switch (item.kind) {
      case CoachItemKind.user:
        return CoachUserBubble(item.text ?? '', files: [
          for (final f in item.files) ?CoachFileChip.fromJson(f),
        ]);
      case CoachItemKind.assistant:
        final text = item.text ?? '';
        return CoachAnswer(
          streaming ? withoutRepliesTail(text) : text,
          actions: !streaming,
          onRegenerate: onRegenerate,
          model: item.model,
        );
      case CoachItemKind.chart:
        return figure(item.chart!.toJson());
      case CoachItemKind.render:
        final spec = item.render!;
        if (spec['type'] == 'workout') {
          final plans = [
            for (final o in (spec['options'] as List? ?? const []))
              ?WorkoutPlan.fromJson(o),
          ];
          return Padding(
            padding: const EdgeInsets.only(bottom: S.x4),
            child: ValueListenableBuilder<int>(
              valueListenable: WorkoutPlanStore.changed,
              builder: (_, _, _) => CoachWorkoutOptions(
                plans: plans,
                committed: WorkoutPlanStore.current,
                onCommit: WorkoutPlanStore.save,
                onAlternatives: onAlternatives,
              ),
            ),
          );
        }
        if (spec['type'] == 'ask') {
          final isOpen = askOpenId != null && askOpenId == spec['id'];
          return Padding(
            padding: const EdgeInsets.only(bottom: S.x5),
            child: CoachAskCard(
              question: '${spec['question'] ?? ''}',
              options: [for (final o in (spec['options'] as List? ?? const [])) '$o'],
              multi: spec['multi'] == true,
              answer: isOpen
                  ? null
                  : [for (final a in (spec['answer'] as List? ?? const [])) '$a']
                      .where((a) => a != spec['other'])
                      .toList(),
              other: spec['other'] as String?,
              onConfirm: isOpen ? onAskConfirm : null,
              onOther: isOpen ? onAskOther : null,
            ),
          );
        }
        if (spec['type'] == 'a2ui') {
          return Padding(
            padding: const EdgeInsets.only(bottom: S.x5),
            child: CoachCard(
              padding: const EdgeInsets.all(S.x4),
              child: A2uiSurfaceView(spec: spec, onAction: onA2uiAction),
            ),
          );
        }
        return figure(spec);
      case CoachItemKind.error:
        return Padding(
          padding: const EdgeInsets.only(bottom: S.x4),
          child: StatusCard(
            AppLocalizations.of(c)?.coachErrorTitle ?? 'That did not go through',
            coachPresentationText(AppLocalizations.of(c), item.text ?? ''),
            icon: LucideIcons.triangleAlert,
            fix: onRetry == null ? '' : 'Retry',
            onFix: onRetry,
          ),
        );
    }
  }
}

// ═══════════════════════ setup ═══════════════════════

/// Words in a model id that mark it as not a general chat model, or not a
/// settled one: media, speech, embeddings, search, previews and experiments.
const _notStandard = [
  'embed', 'tts', 'audio', 'image', 'imagen', 'veo', 'live', 'aqa',
  'learnlm', 'transcribe', 'realtime', 'search', 'moderation', 'whisper',
  'dall-e', 'babbage', 'davinci', 'computer-use', 'robotics', 'exp',
  'preview', 'thinking', 'native', 'lyria', 'gemma',
];

/// Words that mark a hosted model as a legacy completions model (OpenAI's
/// `gpt-3.5-turbo-instruct`), but are the NORMAL chat build on a local server
/// (`qwen2.5:7b-instruct`, `llama3.1:8b-instruct-q4_K_M`).
const _notStandardHosted = ['instruct'];

/// The ids worth offering without a search: general chat models under their
/// plain names. Pinned builds (`-001`, `-0613`, `-2024-08-06`) are dropped
/// when the plain name is listed too. All of [ids] when the filter would
/// leave none, so an unusual endpoint never shows an empty list. [local] is a
/// server on this machine or network, where `-instruct` is how chat models
/// are named.
List<String> standardModels(List<String> ids, {bool local = false}) {
  String bare(String id) => id.toLowerCase().replaceFirst('models/', '');
  bool notStandard(String id) =>
      _notStandard.any(bare(id).contains) ||
      (!local && _notStandardHosted.any(bare(id).contains));
  final pin = RegExp(r'-(\d{3,4}|\d{4}-\d{2}-\d{2})$');
  final plain = {for (final id in ids) bare(id)};
  final kept = [
    for (final id in ids)
      if (!notStandard(id) &&
          !(pin.hasMatch(bare(id)) &&
              plain.contains(bare(id).replaceFirst(pin, ''))))
        id,
  ];
  return kept.isEmpty ? ids : kept;
}

/// What the "Model for food" row offers, after "Same as coach": the standard
/// models the provider lists (the coach picker's own filter), the one already
/// chosen even when the list no longer has it, and nothing twice.
List<String> foodModelOptions(List<String> listed,
    {String chosen = '', bool local = false}) {
  final out = standardModels(listed, local: local);
  return [
    if (chosen.isNotEmpty && !out.contains(chosen)) chosen,
    ...out,
  ];
}

/// A provider preset. Local ones come first and carry no key, because a model
/// running on the user's own machine is the only configuration where the health
/// data never leaves their control.
class _Preset {
  final String label, sub, baseUrl;
  final bool local;
  const _Preset(this.label, this.sub, this.baseUrl, {this.local = false});
}

const _geminiUrl = 'https://generativelanguage.googleapis.com/v1beta/openai';
const _geminiKeyUrl = 'https://aistudio.google.com/apikey';

/// Offered before the endpoint has been asked; the first is the default. All
/// are on Google's free tier (checked 2026-11-28; Hydrogen 2026-12-12).
const kGeminiModels = [
  'gemini-3.8-flash',
  'gemini-4-hydrogen',
  'gemini-3.6-flash',
  'gemini-3.5-flash-lite',
];

List<_Preset> _presets(BuildContext c) {
  final local = AppLocalizations.of(c)?.coachLocalSub ??
      'On this network. Nothing leaves your machine.';
  return <_Preset>[
    _Preset('Google Gemini', 'Has a free tier', _geminiUrl),
    _Preset('Ollama', local, 'http://localhost:11434/v1', local: true),
    _Preset('LM Studio', local, 'http://localhost:1234/v1', local: true),
    _Preset('OpenAI', 'api.openai.com', 'https://api.openai.com/v1'),
    _Preset('Anthropic', 'api.anthropic.com', 'https://api.anthropic.com/v1'),
    _Preset('OpenRouter', 'openrouter.ai', 'https://openrouter.ai/api/v1'),
  ];
}

class CoachSetup extends StatefulWidget {
  const CoachSetup({super.key});

  @override
  State<CoachSetup> createState() => _CoachSetupState();
}

class _CoachSetupState extends State<CoachSetup> {
  late final TextEditingController _base;
  late final TextEditingController _key;
  late final TextEditingController _search;
  late final TextEditingController _timeout;
  late CoachApi _api;
  String _model = '';

  /// Auto model choice is picked: [_model] is its everyday model.
  bool _auto = false;
  List<String> _models = const [];
  bool _loading = false;
  String? _msg;

  /// The origin whatever key is currently STORED (in the keychain, not just
  /// visible in [_key]) belongs to. Set at init and only ever advanced by
  /// [_onBaseChanged] or a successful [_save] — never by [_key] itself, so
  /// that clearing the field programmatically doesn't erase the record of an
  /// origin change still needing [_pendingKeyDelete] applied.
  late String _keyOrigin;

  /// True once the base URL has moved to a different origin than [_keyOrigin]
  /// and no replacement key has been typed since. [_save] must force-delete
  /// the stored key in this case rather than leaving it untouched — the
  /// field reading empty is NOT proof there is nothing to delete: a key that
  /// exists but could not be read (`CoachConfig.keyUnreadable`) also seeds
  /// [_key] empty, and without this flag that "empty" was indistinguishable
  /// from "no key ever existed", so the old, unreadable key survived the
  /// origin change and was later sent to the new endpoint.
  bool _pendingKeyDelete = false;

  /// Their own address: picked from the list, or typed over a preset's. Sticks
  /// until a preset is picked, so a field being typed in never disappears.
  bool _custom = false;

  static bool _isPreset(String url) => const [
        _geminiUrl,
        'http://localhost:11434/v1',
        'http://localhost:1234/v1',
        'https://api.openai.com/v1',
        'https://api.anthropic.com/v1',
        'https://openrouter.ai/api/v1',
      ].contains(url.trim());

  bool get _isGemini => _base.text.contains('googleapis.com');

  /// The provider's everyday and stronger model, when its list has an obvious
  /// pair; Auto is hidden without one.
  ModelPair? get _pair => autoPairFor(_models);

  /// The wire format is only a question for a server of their own out on the
  /// internet: every preset and every local server has one right answer.
  bool get _asksApi => _custom && !_isLocal;

  @override
  void initState() {
    super.initState();
    final cfg = context.read<CoachConfig>();
    _base = TextEditingController(text: cfg.baseUrl);
    _key = TextEditingController(text: cfg.apiKey ?? '');
    _search = TextEditingController();
    _timeout = TextEditingController(text: cfg.timeoutSeconds.toString());
    _api = cfg.api;
    _model = cfg.model;
    _auto = cfg.autoModel;
    // Nothing set up yet: start on Gemini, whose key costs nothing.
    if (!cfg.hasKey &&
        !cfg.keyUnreadable &&
        !cfg.keyUndetermined &&
        cfg.model.isEmpty &&
        cfg.baseUrl == CoachConfig.defaultBaseUrl) {
      _base.text = _geminiUrl;
      _api = CoachApi.chatCompletions;
      _model = kGeminiModels.first;
    }
    if (_isGemini) _models = kGeminiModels;
    _custom = !_isPreset(_base.text);
    _keyOrigin = coachEndpointOrigin(_base.text);
    // The base URL decides which preset is lit and whether a key is needed, and
    // the search box filters the list — both are read during build, so both
    // have to rebuild it.
    void redraw() {
      if (mounted) setState(() {});
    }

    _base.addListener(_onBaseChanged);
    // Deliberately NOT tracked via a _key listener: an early attempt cleared
    // _pendingKeyDelete as soon as the user typed a replacement, but typing
    // one and then erasing it left the flag cleared with nothing to show for
    // it — coachApiKeyToSave, called from _save with the CURRENT _key.text,
    // already derives "is there a real replacement right now" correctly by
    // checking the trimmed text itself; _pendingKeyDelete only needs to say
    // whether the endpoint changed, not track the field's history.
    _search.addListener(redraw);
  }

  /// Clears a carried-over key rather than letting Save silently send it to a
  /// DIFFERENT origin than the one it was typed for — switching presets, or
  /// editing the base URL to point somewhere else, must not reuse a cloud key
  /// against a new local/private endpoint (or vice versa) without the user
  /// re-entering it.
  void _onBaseChanged() {
    if (!_isPreset(_base.text)) _custom = true;
    final origin = coachEndpointOrigin(_base.text);
    if (origin != _keyOrigin) {
      _keyOrigin = origin;
      _api = CoachApi.defaultFor(_base.text);
      _pendingKeyDelete = true;
      if (_key.text.isNotEmpty) _key.clear();
      _restoreKey(origin);
    }
    if (mounted) setState(() {});
  }

  /// Fills in the key saved for [origin] when there is one; a provider never
  /// gets another provider's key.
  Future<void> _restoreKey(String origin) async {
    final saved = await context.read<CoachConfig>().savedKeyFor(_base.text);
    if (!mounted || _keyOrigin != origin || _key.text.isNotEmpty) return;
    setState(() {
      if (saved != null) {
        _key.text = saved;
        _msg = 'Using the key you saved for this provider.';
      } else if (!_isLocal) {
        _msg = 'Paste this provider\'s API key.';
      }
    });
  }

  @override
  void dispose() {
    _base.dispose();
    _key.dispose();
    _search.dispose();
    _timeout.dispose();
    super.dispose();
  }

  bool get _isLocal => isLocalCoachHost(_base.text.trim());

  Future<void> _fetch() async {
    setState(() {
      _loading = true;
      _msg = null;
    });
    try {
      var ids = await CoachEngine.fetchModels(_base.text, _key.text);
      if (_isGemini) {
        // Google lists them as `models/…`; both spellings are accepted.
        ids = [for (final id in ids) id.replaceFirst('models/', '')];
        if (ids.isEmpty) ids = kGeminiModels;
      }
      if (!mounted) return;
      final l = AppLocalizations.of(context);
      setState(() {
        _models = ids;
        _msg = ids.isEmpty
            ? (l?.coachNoModelsListed ??
                'That endpoint listed no models. Type one below instead.')
            : (l?.coachModelsFound(ids.length) ?? '${ids.length} models. Tap one.');
      });
    } catch (e) {
      if (!mounted) return;
      final l = AppLocalizations.of(context);
      setState(
        () => _msg = e is CoachException
            ? e.message
            : (l?.coachEndpointUnreachable('$e') ?? 'Could not reach that endpoint: $e'),
      );
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  Future<void> _save() async {
    final chosen = _model.isNotEmpty ? _model : _search.text.trim();
    final l = AppLocalizations.of(context);
    if (chosen.isEmpty) {
      setState(() => _msg = l?.coachPickModelFirst ?? 'Pick or type a model first.');
      return;
    }
    final cfg = context.read<CoachConfig>();
    final nav = Navigator.of(context);
    // The field is hidden for a cloud endpoint (it has no effect there — see
    // CoachConfig.requestTimeout), so its stale text must not overwrite the
    // saved local timeout. Garbage or blank input for a local endpoint leaves
    // the existing timeout untouched (CoachConfig also rejects <=0) rather
    // than blocking the rest of the save over one bad field.
    final timeoutSeconds = _isLocal ? int.tryParse(_timeout.text.trim()) : null;
    try {
      await cfg.save(
        baseUrl: _base.text,
        apiKey: coachApiKeyToSave(
          keyText: _key.text,
          storedKeyReadable: cfg.apiKey != null,
          pendingKeyDelete: _pendingKeyDelete,
        ),
        model: chosen,
        autoStrong: _auto && _pair != null ? _pair!.strong : '',
        api: _asksApi ? _api : CoachApi.defaultFor(_base.text),
        timeoutSeconds: timeoutSeconds,
      );
    } catch (e) {
      if (mounted) {
        setState(() =>
            _msg = l?.coachKeychainRefused('$e') ?? 'The keychain refused the key: $e');
      }
      return;
    }
    _pendingKeyDelete = false;
    if (mounted && nav.canPop()) nav.pop();
  }

  /// AI settings → My memory. Its doors open the coach over it: a past chat,
  /// or a fresh one asking for a summary of what it knows.
  @override
  Widget build(BuildContext c) {
    final p = P.of(c);
    final l = AppLocalizations.of(c);
    final q = _search.text.trim().toLowerCase();
    // Without a search, the standard models only; a search reaches them all.
    final standard = standardModels(_models, local: _isLocal);
    final shown = q.isEmpty
        ? [
            if (_model.isNotEmpty && !standard.contains(_model)) _model,
            ...standard,
          ]
        : [
            for (final m in _models)
              if (m.toLowerCase().contains(q)) m,
          ];
    final presets = _presets(c);
    final presetAt = _custom
        ? -1
        : presets.indexWhere((x) => x.baseUrl == _base.text.trim());
    final preset = presetAt < 0 ? null : presets[presetAt];
    final note = F.cap.copyWith(color: p.ink3, height: 1.5);
    final selectedModel = _auto ? null : _model;
    return settingsPage(c, 'AI provider', [
      _SetupHead(uiText(c, 'PROVIDER')),
      _ProviderGrid(
        tiles: [
          for (final x in presets)
            _ProviderTile(x.label, x.local ? uiText(c, 'On your computer') : x.sub,
                local: x.local),
          _ProviderTile(uiText(c, 'Custom'), uiText(c, 'Your own address'),
              custom: true),
        ],
        selected: presetAt < 0 ? presets.length : presetAt,
        onPick: (i) => setState(() {
          // BEFORE assigning _base.text: that assignment fires
          // _onBaseChanged synchronously, which may set _msg to explain a
          // cleared key — clearing _msg after it runs would silently
          // discard that explanation.
          _msg = null;
          if (i == presets.length) {
            _custom = true;
            return;
          }
          final url = presets[i].baseUrl;
          _base.text = url;
          _custom = false;
          _api = CoachApi.defaultFor(url);
          _models = _isGemini ? kGeminiModels : const [];
          _model = _isGemini ? kGeminiModels.first : '';
        }),
      ),
      if (preset == null || preset.local) ...[
        const SizedBox(height: S.x4),
        OsTextField(
          controller: _base,
          label: l?.coachBaseUrlLabel ?? 'Base URL',
          hint: 'http://localhost:11434/v1',
        ),
      ],
      if (_asksApi) ...[
        const SizedBox(height: S.x4),
        Text(uiText(c, 'API FORMAT'), style: F.over.copyWith(color: p.ink3)),
        const SizedBox(height: S.x2),
        RangeSegments(
          const ['RESPONSES', 'CHAT COMPLETIONS'],
          _api == CoachApi.chatCompletions ? 1 : 0,
          (i) => setState(() => _api =
              i == 1 ? CoachApi.chatCompletions : CoachApi.responses),
          width: null,
        ),
        const SizedBox(height: S.x2),
        Text(
          uiText(c,
              'Most servers use Chat Completions. Pick Responses only if yours asks for it.'),
          style: note,
        ),
      ],
      if (!(preset?.local ?? false)) ...[
        _SetupHead(uiText(c, 'CONNECTION')),
        if (_isGemini && !context.read<CoachConfig>().hasKey) ...[
          _KeyLinkRow(
            title: uiText(c, 'Get a free key in Google AI Studio'),
            sub: uiText(c,
                'Press "Create API key", copy it and paste it below. No card needed; the free tier has daily limits.'),
            onTap: () => launchUrl(Uri.parse(_geminiKeyUrl),
                mode: LaunchMode.externalApplication),
          ),
          const SizedBox(height: S.x3),
        ],
        OsTextField(
          controller: _key,
          label: _isLocal
              ? (l?.coachApiKeyLocalLabel ?? 'API key (not needed locally)')
              : (l?.coachApiKeyLabel ?? 'API key'),
          hint: _isGemini ? uiText(c, 'Paste your key') : 'sk-…',
        ),
      ],
      const SizedBox(height: S.x3),
      // The one sentence that decides whether a cloud key is a reasonable
      // choice. It is here, next to the field, and not in a settings page
      // nobody opens. Private hosts only: a 100.64.0.0/10 address needs no key
      // but may not be yours.
      _PrivacyNote(
        local: isPrivateCoachHost(_base.text.trim()),
        lines: [
          isPrivateCoachHost(_base.text.trim())
              ? (l?.coachLocalDataNote ??
                  'Your questions and the rows the coach reads stay on your own '
                      'machine.')
              : (l?.coachCloudDataNote ??
                  'Your questions and the rows the coach reads are sent to this '
                      'endpoint. See exactly what that is on "What was sent".'),
          if (_isGemini)
            uiText(c,
                'On the free tier Google may use what you send to improve its products, and people may read it. In the EEA, Switzerland and the UK its paid data terms apply to free use too.'),
        ],
      ),
      _SetupHead(
        uiText(c, 'MODEL'),
        action: _RefreshPill(
          label: _loading
              ? (l?.coachAsking ?? 'Asking…')
              : (l?.coachListModels ?? 'List models'),
          onTap: _loading ? null : _fetch,
        ),
      ),
      if (!_isGemini || _models.length > kGeminiModels.length) ...[
        OsTextField(
          controller: _search,
          label: l?.coachModelLabel ?? 'Model',
          hint: l?.coachModelHint ?? 'search, or type an id',
        ),
        if (q.isEmpty && shown.length < _models.length) ...[
          const SizedBox(height: S.x2),
          Text(
            'Previews, pinned builds and image, audio and embedding models are '
            'hidden. Search to see all ${_models.length}.',
            style: note,
          ),
        ],
        const SizedBox(height: S.x2),
      ],
      if (shown.isNotEmpty || _pair != null)
        Column(children: [
          if (_pair case final pair?)
            _ModelRow(
              title: uiText(c, 'Auto'),
              sub: '${modelLabel(pair.strong)} for files and harder questions, '
                  '${modelLabel(pair.lite)} for the rest',
              icon: LucideIcons.zap,
              selected: _auto,
              onTap: () => setState(() {
                _auto = true;
                _model = pair.lite;
              }),
            ),
          for (final m in shown.take(60))
            _ModelRow(
              title: m,
              selected: m == selectedModel,
              onTap: () => setState(() {
                _model = m;
                _auto = false;
              }),
            ),
        ]),
      if (_msg != null) ...[
        const SizedBox(height: S.x2),
        Text(coachPresentationText(l, _msg!), style: note),
      ],
      if (_isLocal) ...[
        const SizedBox(height: S.x4),
        OsTextField(
          controller: _timeout,
          label: uiText(c, 'Request timeout (seconds)'),
          hint: '300',
          keyboard: TextInputType.number,
        ),
        const SizedBox(height: S.x2),
        Text(
          uiText(
            c,
            'A local model can take a while to load before its first reply. Default is 5 minutes (300s). Cloud providers always use 2 minutes.',
          ),
          style: note,
        ),
      ],
      const SizedBox(height: S.x8),
      BigButton(
        l?.actionSave ?? 'Save',
        icon: LucideIcons.check,
        color: kCoachAccent,
        onTap: _save,
      ),
    ]);
  }
}

/// A section's caps heading, with an action at its right end.
class _SetupHead extends StatelessWidget {
  final String text;
  final Widget? action;
  const _SetupHead(this.text, {this.action});

  @override
  Widget build(BuildContext c) => Padding(
        padding: const EdgeInsets.only(top: S.x6, bottom: S.x3),
        child: Row(children: [
          Expanded(
            child: Text(text, style: F.over.copyWith(color: P.of(c).ink3)),
          ),
          ?action,
        ]),
      );
}

class _ProviderTile {
  final String label, sub;
  final bool local, custom;
  const _ProviderTile(this.label, this.sub,
      {this.local = false, this.custom = false});
}

/// The providers as a two-column grid of tiles: a monogram, the name and
/// one line under it; the chosen one ringed in the coach's colour.
class _ProviderGrid extends StatelessWidget {
  final List<_ProviderTile> tiles;
  final int selected;
  final ValueChanged<int> onPick;
  const _ProviderGrid(
      {required this.tiles, required this.selected, required this.onPick});

  @override
  Widget build(BuildContext c) => LayoutBuilder(builder: (c, box) {
        final w = (box.maxWidth - S.x3) / 2;
        return Wrap(
          spacing: S.x3,
          runSpacing: S.x3,
          children: [
            for (var i = 0; i < tiles.length; i++)
              SizedBox(
                width: w,
                child: _ProviderCard(
                  tile: tiles[i],
                  selected: i == selected,
                  onTap: () => onPick(i),
                ),
              ),
          ],
        );
      });
}

class _ProviderCard extends StatelessWidget {
  final _ProviderTile tile;
  final bool selected;
  final VoidCallback onTap;
  const _ProviderCard(
      {required this.tile, required this.selected, required this.onTap});

  @override
  Widget build(BuildContext c) {
    final p = P.of(c);
    final accent = p.on(kCoachAccent);
    final mono = tile.custom
        ? null
        : switch (tile.label) {
            'Google Gemini' => 'G',
            'Ollama' => 'Ol',
            'LM Studio' => 'LM',
            'OpenAI' => 'AI',
            'Anthropic' => 'A',
            'OpenRouter' => 'OR',
            final l => l.substring(0, 1).toUpperCase(),
          };
    return Pressable(
      onTap: onTap,
      semanticLabel: '${tile.label}, ${tile.sub}${selected ? ', selected' : ''}',
      child: AnimatedContainer(
        duration: motion(c, Motion.fast),
        constraints: const BoxConstraints(minHeight: S.x16 + S.x4),
        padding: const EdgeInsets.all(S.x3),
        decoration: BoxDecoration(
          color: selected
              ? kCoachAccent.withValues(alpha: .12)
              : p.ink.withValues(alpha: .05),
          borderRadius: R.rLg,
          border: Border.all(
            color: selected ? accent : p.ink.withValues(alpha: .08),
            width: selected ? 1.5 : 1,
          ),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(children: [
              Container(
                width: S.x8,
                height: S.x8,
                alignment: Alignment.center,
                decoration: BoxDecoration(
                  color: selected
                      ? kCoachAccent.withValues(alpha: .22)
                      : p.ink.withValues(alpha: .08),
                  borderRadius: R.rMd,
                ),
                child: mono == null
                    ? Icon(LucideIcons.plus, size: I.sm, color: p.ink)
                    : Text(mono,
                        textScaler: TextScaler.noScaling,
                        style: F.over.copyWith(
                            color: selected ? accent : p.ink)),
              ),
              const Spacer(),
              if (tile.local)
                Icon(LucideIcons.house, size: I.sm, color: p.ink3),
              if (selected) ...[
                const SizedBox(width: S.x1),
                Icon(LucideIcons.circleCheck, size: I.md, color: accent),
              ],
            ]),
            const SizedBox(height: S.x3),
            Text(tile.label,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: F.dBody.copyWith(
                    color: p.ink, fontWeight: FontWeight.w600)),
            const SizedBox(height: S.half),
            Text(tile.sub,
                maxLines: 2,
                overflow: TextOverflow.ellipsis,
                style: F.cap.copyWith(color: p.ink3)),
          ],
        ),
      ),
    );
  }
}

/// Where a free key comes from, as one tappable row.
class _KeyLinkRow extends StatelessWidget {
  final String title, sub;
  final VoidCallback onTap;
  const _KeyLinkRow(
      {required this.title, required this.sub, required this.onTap});

  @override
  Widget build(BuildContext c) {
    final p = P.of(c);
    return Pressable(
      onTap: onTap,
      semanticLabel: title,
      child: Container(
        padding: const EdgeInsets.all(S.x4),
        decoration: BoxDecoration(
          color: kCoachAccent.withValues(alpha: .08),
          borderRadius: R.rLg,
          border: Border.all(color: kCoachAccent.withValues(alpha: .25)),
        ),
        child: Row(children: [
          Icon(LucideIcons.keyRound, size: I.md, color: p.on(kCoachAccent)),
          const SizedBox(width: S.x3),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(title,
                    style: F.dBody.copyWith(
                        color: p.ink, fontWeight: FontWeight.w600)),
                const SizedBox(height: S.half),
                Text(sub, style: F.cap.copyWith(color: p.ink2, height: 1.4)),
              ],
            ),
          ),
          const SizedBox(width: S.x2),
          Icon(LucideIcons.externalLink, size: I.sm, color: p.ink2),
        ]),
      ),
    );
  }
}

/// Where what is asked goes, under the key: a lock for your own machine, a
/// cloud for a provider.
class _PrivacyNote extends StatelessWidget {
  final bool local;
  final List<String> lines;
  const _PrivacyNote({required this.local, required this.lines});

  @override
  Widget build(BuildContext c) {
    final p = P.of(c);
    return Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
      Padding(
        padding: const EdgeInsets.only(top: S.half),
        child: Icon(local ? LucideIcons.shieldCheck : LucideIcons.cloud,
            size: I.sm, color: p.ink3),
      ),
      const SizedBox(width: S.x2),
      Expanded(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            for (var i = 0; i < lines.length; i++) ...[
              if (i > 0) const SizedBox(height: S.x2),
              Text(lines[i],
                  style: F.cap.copyWith(color: p.ink3, height: 1.5)),
            ],
          ],
        ),
      ),
    ]);
  }
}

/// "List models": a small pill beside the MODEL heading.
class _RefreshPill extends StatelessWidget {
  final String label;
  final VoidCallback? onTap;
  const _RefreshPill({required this.label, this.onTap});

  @override
  Widget build(BuildContext c) {
    final p = P.of(c);
    return Pressable(
      onTap: onTap,
      semanticLabel: label,
      child: ConstrainedBox(
        constraints: const BoxConstraints(minHeight: S.tap),
        child: Center(
          child: Container(
            padding: const EdgeInsets.symmetric(
                horizontal: S.x3, vertical: S.x1 + S.half),
            decoration: BoxDecoration(
              color: p.ink.withValues(alpha: .07),
              borderRadius: R.rPill,
            ),
            child: Row(mainAxisSize: MainAxisSize.min, children: [
              Icon(LucideIcons.refreshCw, size: I.sm, color: p.ink2),
              const SizedBox(width: S.x1 + S.half),
              Text(label, style: F.cap.copyWith(color: p.ink)),
            ]),
          ),
        ),
      ),
    );
  }
}

/// One model to pick: its id (or "Auto" and what it does), a radio dot at
/// the end; the chosen row tinted.
class _ModelRow extends StatelessWidget {
  final String title;
  final String? sub;
  final IconData? icon;
  final bool selected;
  final VoidCallback onTap;
  const _ModelRow({
    required this.title,
    required this.selected,
    required this.onTap,
    this.sub,
    this.icon,
  });

  @override
  Widget build(BuildContext c) {
    final p = P.of(c);
    final accent = p.on(kCoachAccent);
    return Padding(
      padding: const EdgeInsets.only(bottom: S.x2),
      child: Pressable(
        onTap: onTap,
        semanticLabel: selected ? '$title, selected' : title,
        child: AnimatedContainer(
          duration: motion(c, Motion.fast),
          constraints: const BoxConstraints(minHeight: S.tap + S.x1),
          padding: const EdgeInsets.symmetric(
              horizontal: S.x4, vertical: S.x3),
          decoration: BoxDecoration(
            color: selected
                ? kCoachAccent.withValues(alpha: .12)
                : p.ink.withValues(alpha: .05),
            borderRadius: R.rLg,
            border: Border.all(
              color: selected ? accent : Colors.transparent,
              width: 1.5,
            ),
          ),
          child: Row(children: [
            if (icon != null) ...[
              Icon(icon, size: I.md, color: selected ? accent : p.ink2),
              const SizedBox(width: S.x3),
            ],
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(title,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: F.dBody.copyWith(
                          color: selected ? p.ink : p.ink2,
                          fontWeight:
                              selected ? FontWeight.w600 : FontWeight.w500)),
                  if (sub != null) ...[
                    const SizedBox(height: S.half),
                    Text(sub!, style: F.cap.copyWith(color: p.ink3)),
                  ],
                ],
              ),
            ),
            const SizedBox(width: S.x3),
            Icon(
              selected ? LucideIcons.circleCheck : LucideIcons.circle,
              size: I.md,
              color: selected ? accent : p.ink3,
            ),
          ]),
        ),
      ),
    );
  }
}
