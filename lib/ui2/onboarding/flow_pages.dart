// The new setup's pages, as views: each takes what it shows and calls back
// with what the person did. The flow that strings them together, and the
// work behind each (accounts, Health Connect, pairing) lives in the flow.

import 'package:flutter/material.dart';

import '../profile/device_settings.dart' show BandArt;
import '../profile/hc_connect.dart' show hcDeviceKind;
import '../ui2.dart';
import 'flow_art.dart';
import 'flow_parts.dart';

// ══════════════════ WELCOME ══════════════════

/// The first screen: the Locus mark drawing itself above the wordmark, then
/// the two ways in.
class FlowWelcomeView extends StatelessWidget {
  final VoidCallback? onWhoop;
  final VoidCallback? onOther;
  final bool animate;
  const FlowWelcomeView(
      {super.key, this.onWhoop, this.onOther, this.animate = true});

  @override
  Widget build(BuildContext c) => Scaffold(
        backgroundColor: OV.foot,
        body: PageGround(
          decoration: OV.ground,
          child: SafeArea(
            child: Padding(
              padding: const EdgeInsets.fromLTRB(
                  OV.margin, 0, OV.margin, S.x5),
              child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    const Spacer(flex: 5),
                    ExcludeSemantics(
                      child: Column(children: [
                        LocusMark(size: S.x16 + S.x10, animate: animate),
                        const SizedBox(height: S.x8),
                        const Wordmark(color: C.white),
                      ]),
                    ),
                    const Spacer(flex: 3),
                    FlowPill('I have a WHOOP device', onTap: onWhoop),
                    const SizedBox(height: S.x2),
                    FlowLink('Other', onTap: onOther),
                  ]),
            ),
          ),
        ),
      );
}

// ══════════════════ ACCOUNT ══════════════════

enum AccountMode { create, logIn }

/// The account's first page: what an account is for and that it can wait,
/// which way in and the email.
class FlowEmailView extends StatefulWidget {
  final AccountMode mode;
  final ValueChanged<AccountMode>? onMode;
  final String initial;
  final bool busy;
  final String? error;
  final ValueChanged<String>? onNext;
  final VoidCallback? onSkip, onBack, onHelp;

  const FlowEmailView({
    super.key,
    this.mode = AccountMode.create,
    this.onMode,
    this.initial = '',
    this.busy = false,
    this.error,
    this.onNext,
    this.onSkip,
    this.onBack,
    this.onHelp,
  });

  @override
  State<FlowEmailView> createState() => _FlowEmailViewState();
}

/// Loose on purpose: the server has the last word; this only keeps NEXT grey
/// until something address-shaped is typed.
bool looksLikeEmail(String s) =>
    RegExp(r'^[^@\s]+@[^@\s]+\.[^@\s]+$').hasMatch(s.trim());

class _FlowEmailViewState extends State<FlowEmailView> {
  late final _email = TextEditingController(text: widget.initial)
    ..addListener(() => setState(() {}));

  @override
  void dispose() {
    _email.dispose();
    super.dispose();
  }

  void _go() {
    if (looksLikeEmail(_email.text)) widget.onNext?.call(_email.text.trim());
  }

  @override
  Widget build(BuildContext c) {
    final ok = looksLikeEmail(_email.text);
    return FlowPage(
      low: true,
      margin: OV.accountMargin,
      onBack: widget.onBack,
      corner: FlowHelp(onTap: widget.onHelp),
      picture: const EnvelopeArt(),
      title: 'Your Locus Account',
      body: 'Optional. An account is only for teams, followers and '
          'leaderboards. Locus works fully without one, and you can add it '
          'any time in More → My account.',
      content: [
        const SizedBox(height: S.x5),
        FlowModeSwitch(mode: widget.mode, onMode: widget.onMode),
        FlowField(
          label: 'Email address',
          controller: _email,
          clear: true,
          keyboard: TextInputType.emailAddress,
          autofill: const [AutofillHints.email],
          onSubmit: (_) => _go(),
        ),
        if (widget.error != null) ...[
          const SizedBox(height: S.x3),
          FlowError(widget.error!),
        ],
      ],
      foot: FlowArrowFoot(
        ready: ok,
        busy: widget.busy,
        onSkip: widget.onSkip,
        onNext: ok ? _go : null,
      ),
    );
  }
}

/// Create an account, or log in to one: chosen by the person, so the email
/// page never says whether an address is already registered.
class FlowModeSwitch extends StatelessWidget {
  final AccountMode mode;
  final ValueChanged<AccountMode>? onMode;
  const FlowModeSwitch({super.key, required this.mode, this.onMode});

  @override
  Widget build(BuildContext c) {
    Widget half(AccountMode m, String label) {
      final on = m == mode;
      return Expanded(
        child: Semantics(
          selected: on,
          button: true,
          child: Pressable(
            onTap: onMode == null ? null : () => onMode!(m),
            semanticLabel: label,
            child: AnimatedContainer(
              duration: motion(c, OV.fade),
              alignment: Alignment.center,
              decoration: BoxDecoration(
                  color: on ? OV.select : null, borderRadius: OV.r),
              child: Text(label.toUpperCase(),
                  style: OV.caps.copyWith(color: on ? C.white : OV.faint)),
            ),
          ),
        ),
      );
    }

    return Container(
      height: S.x12 - S.x1,
      padding: const EdgeInsets.all(S.x1),
      decoration: BoxDecoration(
        color: OV.field,
        borderRadius: OV.rCard,
        border: Border.all(color: OV.fieldEdge),
      ),
      child: Row(children: [
        half(AccountMode.create, 'Create account'),
        half(AccountMode.logIn, 'Log in'),
      ]),
    );
  }
}

/// A wrong answer, in a dark red box with a red rim.
class FlowError extends StatelessWidget {
  final String text;
  const FlowError(this.text, {super.key});

  @override
  Widget build(BuildContext c) => Semantics(
        liveRegion: true,
        child: Container(
          width: double.infinity,
          padding: const EdgeInsets.symmetric(
              horizontal: S.x4, vertical: S.x3 - S.half),
          decoration: BoxDecoration(
            color: OV.errorGround,
            borderRadius: OV.r,
            border: Border.all(color: OV.errorEdge, width: S.hair),
          ),
          child: Text(text, style: OV.small.copyWith(color: C.white)),
        ),
      );
}

/// The rules a new password must meet, each ticked as it holds.
typedef PasswordRules = ({
  bool long,
  bool upper,
  bool lower,
  bool digit,
  bool match,
});

const kPasswordMin = 8;

PasswordRules passwordRules(String a, String b) => (
      long: a.length >= kPasswordMin,
      upper: a.contains(RegExp('[A-Z]')),
      lower: a.contains(RegExp('[a-z]')),
      digit: a.contains(RegExp('[0-9]')),
      match: a.isNotEmpty && a == b,
    );

bool passwordOk(PasswordRules r) =>
    r.long && r.upper && r.lower && r.digit && r.match;

/// A new account's password, twice, with its rules ticking.
class FlowCreatePasswordView extends StatefulWidget {
  final String email;
  final bool busy;
  final String? error;
  final ValueChanged<String>? onNext;
  final VoidCallback? onBack;
  final String initial;

  /// Setting a new password from a reset link, not making an account.
  final bool resetting;

  const FlowCreatePasswordView({
    super.key,
    required this.email,
    this.resetting = false,
    this.busy = false,
    this.error,
    this.onNext,
    this.onBack,
    this.initial = '',
  });

  @override
  State<FlowCreatePasswordView> createState() => _FlowCreatePasswordViewState();
}

class _FlowCreatePasswordViewState extends State<FlowCreatePasswordView> {
  late final _a = TextEditingController(text: widget.initial)
    ..addListener(() => setState(() {}));
  late final _b = TextEditingController(text: widget.initial)
    ..addListener(() => setState(() {}));

  @override
  void dispose() {
    _a.dispose();
    _b.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext c) {
    final r = passwordRules(_a.text, _b.text);
    final ok = passwordOk(r);
    return FlowPage(
      low: true,
      margin: OV.accountMargin,
      onBack: widget.onBack,
      title: widget.resetting ? 'Set a New Password' : 'Create Your Password',
      body: widget.resetting
          ? 'For your Locus account.'
          : 'Creating a new Locus account for\n${widget.email}',
      content: [
        FlowField(
            label: 'Password',
            controller: _a,
            password: true,
            hint: '$kPasswordMin+ characters',
            autofill: const [AutofillHints.newPassword]),
        FlowField(
            label: 'Confirm password',
            controller: _b,
            password: true,
            autofill: const [AutofillHints.newPassword]),
        const SizedBox(height: S.x4),
        FlowRule('$kPasswordMin or more characters', met: r.long),
        FlowRule('At least 1 uppercase letter', met: r.upper),
        FlowRule('At least 1 lowercase letter', met: r.lower),
        FlowRule('At least 1 number', met: r.digit),
        FlowRule('Passwords match', met: r.match),
        if (widget.error != null) ...[
          const SizedBox(height: S.x3),
          FlowError(widget.error!),
        ],
      ],
      foot: FlowArrowFoot(
        ready: ok,
        busy: widget.busy,
        onNext: ok ? () => widget.onNext?.call(_a.text) : null,
      ),
    );
  }
}

/// An existing account's password, with the way back in if it is forgotten.
class FlowLogInView extends StatefulWidget {
  final String email;
  final bool busy;
  final String? error;
  final ValueChanged<String>? onLogIn;
  final VoidCallback? onBack, onForgot;
  final String initial;

  const FlowLogInView({
    super.key,
    required this.email,
    this.busy = false,
    this.error,
    this.onLogIn,
    this.onBack,
    this.onForgot,
    this.initial = '',
  });

  @override
  State<FlowLogInView> createState() => _FlowLogInViewState();
}

class _FlowLogInViewState extends State<FlowLogInView> {
  late final _p = TextEditingController(text: widget.initial)
    ..addListener(() => setState(() {}));

  @override
  void dispose() {
    _p.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext c) {
    final ok = _p.text.isNotEmpty;
    return FlowPage(
      low: true,
      margin: OV.accountMargin,
      onBack: widget.onBack,
      title: 'Enter Your Password',
      body: widget.email,
      content: [
        FlowField(
            label: 'Password',
            controller: _p,
            password: true,
            autofill: const [AutofillHints.password],
            onSubmit: (v) => ok ? widget.onLogIn?.call(v) : null),
        Align(
          alignment: Alignment.centerLeft,
          child: Pressable(
            onTap: widget.onForgot,
            semanticLabel: 'Forgot password?',
            child: Padding(
              padding: const EdgeInsets.symmetric(vertical: S.x4),
              child: Text('FORGOT PASSWORD?',
                  style: OV.capsSub.copyWith(color: OV.blue)),
            ),
          ),
        ),
        if (widget.error != null) ...[
          const SizedBox(height: S.x2),
          FlowError(widget.error!),
        ],
      ],
      foot: FlowArrowFoot(
        label: 'Log in',
        ready: ok,
        busy: widget.busy,
        onNext: ok ? () => widget.onLogIn?.call(_p.text) : null,
      ),
    );
  }
}

/// What the account is, in the "?" sheet.
class FlowAccountHelp extends StatelessWidget {
  const FlowAccountHelp({super.key});

  @override
  Widget build(BuildContext c) {
    Widget para(String head, String text) => Padding(
          padding: const EdgeInsets.only(bottom: S.x4),
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text(head, style: OV.row),
            const SizedBox(height: S.x1),
            Text(text, style: OV.small),
          ]),
        );
    return Padding(
      padding: const EdgeInsets.fromLTRB(OV.margin, S.x6, OV.margin, S.x6),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text('About your account', style: OV.title),
          const SizedBox(height: S.x5),
          para('Do I need one?',
              'No. Every number, chart and alarm works without an account. '
                  'Skip it now and add one later in More → My account.'),
          para('What does it keep?',
              'Your name, username and what you choose to share with your '
                  'teams and followers. Your health data stays on this phone.'),
          para('Forgot your password?',
              'Choose Log in, type your email, then Forgot password. We '
                  'email you a link to set a new one.'),
          const SizedBox(height: S.x2),
          FlowPill('Got it', onTap: () => Navigator.of(c).maybePop()),
        ],
      ),
    );
  }
}

// ══════════════════ TERMS ══════════════════

const kTermsNotices = [
  'Locus is an independent, unofficial project. It isn’t made, endorsed or '
      'supported by WHOOP or by any other device maker.',
  'I use Locus with devices I own, to read my own data. That is my choice '
      'and my risk, including any effect on a device’s warranty, subscription '
      'or account with its maker.',
  'Locus is free and experimental, provided as is with no warranty. It is '
      'not a medical device and doesn’t give medical advice.',
  'As far as the law allows, the Locus project and its contributors aren’t '
      'liable for any loss or damage from my use of it.',
];

/// The notices everyone accepts, one box each and one for all of them.
class FlowTermsView extends StatefulWidget {
  final bool creating;
  final bool busy;
  final VoidCallback? onAgree, onBack, onReadAll;
  final bool initiallyAll;

  const FlowTermsView({
    super.key,
    this.creating = false,
    this.busy = false,
    this.onAgree,
    this.onBack,
    this.onReadAll,
    this.initiallyAll = false,
  });

  @override
  State<FlowTermsView> createState() => _FlowTermsViewState();
}

class _FlowTermsViewState extends State<FlowTermsView> {
  late final _on =
      List<bool>.filled(kTermsNotices.length, widget.initiallyAll);

  @override
  Widget build(BuildContext c) {
    final all = _on.every((v) => v);
    return FlowPage(
      onBack: widget.onBack,
      title: 'Terms & consents',
      body: 'Confirm the notices below to continue with Locus.',
      content: [
        const SizedBox(height: S.x5),
        Container(
          decoration:
              const BoxDecoration(color: OV.select, borderRadius: OV.r),
          child: _Tick(
            'Select all',
            on: all,
            strong: true,
            onTap: () => setState(() => _on.fillRange(0, _on.length, !all)),
          ),
        ),
        const SizedBox(height: S.x2),
        for (var i = 0; i < kTermsNotices.length; i++)
          _Tick(kTermsNotices[i],
              on: _on[i], onTap: () => setState(() => _on[i] = !_on[i])),
        Align(
          alignment: Alignment.centerLeft,
          child: Pressable(
            onTap: widget.onReadAll,
            semanticLabel: 'Read the full Locus terms and safety notes',
            child: Padding(
              padding: const EdgeInsets.symmetric(
                  horizontal: S.x1, vertical: S.x4),
              child: Text('Read the full Locus terms & safety notes',
                  style: OV.row),
            ),
          ),
        ),
      ],
      foot: FlowPill(
        widget.creating ? 'Agree & create account' : 'Agree & continue',
        busy: widget.busy,
        onTap: all ? widget.onAgree : null,
      ),
    );
  }
}

class _Tick extends StatelessWidget {
  final String text;
  final bool on, strong;
  final VoidCallback onTap;
  const _Tick(this.text,
      {required this.on, required this.onTap, this.strong = false});

  @override
  Widget build(BuildContext c) => Semantics(
        checked: on,
        child: Pressable(
          onTap: onTap,
          semanticLabel: text,
          child: Padding(
            padding: EdgeInsets.symmetric(
                horizontal: S.x5, vertical: strong ? S.x5 : S.x3 + S.half),
            child: Row(
                crossAxisAlignment: strong
                    ? CrossAxisAlignment.center
                    : CrossAxisAlignment.start,
                children: [
                  AnimatedContainer(
                    duration: motion(c, Motion.fast),
                    width: I.lg - S.x1,
                    height: I.lg - S.x1,
                    decoration: BoxDecoration(
                      color: on ? C.white : null,
                      borderRadius: const BorderRadius.all(Radius.circular(3)),
                      border: Border.all(color: OV.sub, width: S.half - .5),
                    ),
                    child: on
                        ? const Icon(LucideIcons.check,
                            size: I.sm + S.half, color: OV.foot)
                        : null,
                  ),
                  const SizedBox(width: S.x5 + S.x1),
                  Expanded(
                    child: Text(text,
                        style: strong
                            ? OV.rowBig
                            : OV.small.copyWith(color: OV.sub)),
                  ),
                ]),
          ),
        ),
      );
}

// ══════════════════ HEALTH CONNECT ══════════════════

/// What Locus asks the phone's health store for, before it asks.
class FlowHealthView extends StatelessWidget {
  final bool apple;
  final bool busy;
  final VoidCallback? onContinue, onBack;

  /// "Health Connect not set up yet?": its own page (Android only).
  final VoidCallback? onNotSetUp;
  const FlowHealthView(
      {super.key,
      this.apple = false,
      this.busy = false,
      this.onContinue,
      this.onBack,
      this.onNotSetUp});

  @override
  Widget build(BuildContext c) {
    final store = apple ? 'Apple Health' : 'Health Connect';
    return FlowPage(
      onBack: onBack,
      step: 1,
      title: 'Connect $store',
      body: 'Locus reads what your watch or ring already saves on this phone. '
          'Nothing you read leaves your phone.',
      content: [
        const SizedBox(height: S.x6),
        for (final t in const [
          'Sleep and sleep stages',
          'Heart rate, resting heart rate and HRV',
          'Workouts, steps and calories',
          'Weight and body fat',
          'History older than 30 days',
        ])
          FlowRow(t, trailing: Text('Read', style: OV.row.copyWith(color: OV.sub))),
        const SizedBox(height: S.x6),
        FlowNote(
          child: Text(
              '${apple ? '$store asks for all of these at once.' : '$store asks for all of these at once, then once more for older history.'} '
              'You can turn any of them off now or later in '
              '${apple ? 'the Health app' : 'Android settings'}.',
              style: OV.small),
        ),
      ],
      foot: Column(mainAxisSize: MainAxisSize.min, children: [
        FlowPill('Continue', busy: busy, onTap: onContinue),
        if (onNotSetUp != null)
          FlowLink('Health Connect not set up yet?',
              caps: false, onTap: busy ? null : onNotSetUp),
      ]),
    );
  }
}

/// Health Connect isn't on the phone, or no app writes to it yet: what to
/// do, with the one button that does the first step, and a way on without it.
class FlowHcSetupView extends StatelessWidget {
  /// The phone has no Health Connect (Android 13 and older without the app),
  /// or it needs an update: the button gets it from the Play Store.
  final bool missing;
  final bool busy;
  final VoidCallback? onGet, onOpen, onContinue, onLater, onBack;
  const FlowHcSetupView({
    super.key,
    this.missing = false,
    this.busy = false,
    this.onGet,
    this.onOpen,
    this.onContinue,
    this.onLater,
    this.onBack,
  });

  @override
  Widget build(BuildContext c) {
    Widget step(int n, String text) => Padding(
          padding: const EdgeInsets.only(bottom: S.x4),
          child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Container(
              width: I.lg,
              height: I.lg,
              alignment: Alignment.center,
              decoration: BoxDecoration(
                  shape: BoxShape.circle,
                  border: Border.all(color: OV.faint, width: S.hair)),
              child: Text('$n', style: OV.small.copyWith(color: C.white)),
            ),
            const SizedBox(width: S.x4),
            Expanded(child: Text(text, style: OV.row.copyWith(height: 1.4))),
          ]),
        );
    return FlowPage(
      onBack: onBack,
      corner: FlowCorner('Later', onTap: onLater),
      title: 'Set up Health Connect',
      body: 'Health Connect is Android’s shared health store. Your watch or '
          'ring app saves into it, and Locus reads from it.',
      content: [
        const SizedBox(height: S.x6),
        step(
            1,
            missing
                ? 'Get Health Connect from the Play Store. On Android 14 and '
                    'newer it is already part of the phone.'
                : 'Open Health Connect once, so it is ready. On Android 14 '
                    'and newer it lives in Settings, under Security and '
                    'privacy.'),
        step(
            2,
            'In your watch or ring’s own app (Samsung Health, Fitbit, Garmin '
            'Connect, Oura…), turn on sharing with Health Connect, usually '
            'under Connected apps.'),
        step(3, 'Let that app sync once, then come back and tap Continue.'),
        const SizedBox(height: S.x2),
        FlowNote(
          child: Text(
              'Not now? Tap Later. You can connect it any time in More → '
              'Devices → Add a device → Health Connect.',
              style: OV.small),
        ),
      ],
      foot: Column(mainAxisSize: MainAxisSize.min, children: [
        FlowPill(missing ? 'Get Health Connect' : 'Open Health Connect',
            onTap: missing ? onGet : onOpen),
        FlowLink('I’ve done this, continue',
            caps: false, onTap: busy ? null : onContinue),
      ]),
    );
  }
}

/// An app Health Connect holds heart rate from: a device of its own.
typedef FoundDevice = ({String pkg, String name, int readings});

/// One found device: its glyph, its app's name, and whether it leads.
class FlowSourceRow extends StatelessWidget {
  final FoundDevice device;
  final bool main;
  final VoidCallback? onTap;
  const FlowSourceRow(this.device,
      {super.key, this.main = false, this.onTap});

  @override
  Widget build(BuildContext c) => Pressable(
        onTap: main ? null : onTap,
        semanticLabel: main
            ? '${device.name}, main'
            : '${device.name}, backup. Make it main',
        child: FlowRow(device.name,
            leading: DeviceIcon(hcDeviceKind(device.pkg),
                size: I.md, color: main ? C.white : OV.sub),
            trailing: Text(main ? 'Main' : 'Make main',
                style: OV.small.copyWith(color: main ? C.white : OV.faint))),
      );
}

/// A list row: the words, something at the right end, a rule under it.
class FlowRow extends StatelessWidget {
  final String text;
  final Widget? leading, trailing;
  final bool rule;
  const FlowRow(this.text,
      {super.key, this.leading, this.trailing, this.rule = true});

  @override
  Widget build(BuildContext c) => Container(
        constraints: const BoxConstraints(minHeight: OV.rowH),
        decoration: BoxDecoration(
          border: rule
              ? const Border(bottom: BorderSide(color: OV.line, width: S.hair))
              : null,
        ),
        child: Row(children: [
          if (leading != null) ...[leading!, const SizedBox(width: S.x3)],
          Expanded(child: Text(text, style: OV.row)),
          ?trailing,
        ]),
      );
}

/// What this phone can do now, what it found, and the import.
class FlowCapabilitiesView extends StatelessWidget {
  final String phone;

  /// The apps Health Connect holds heart rate from, main first: each one is
  /// a device, and the ones under the first fill in when it was off.
  final List<FoundDevice> devices;

  /// Apps that wrote only steps or workouts (a phone's own counter).
  final List<String> others;
  final bool apple;

  /// Health Connect was left for later.
  final bool later;
  final ValueChanged<String>? onMain;

  /// Null before the import starts; 0–1 while it runs; 1 when done.
  final double? importing;
  final VoidCallback? onImport, onContinue, onAddDevice, onBack;

  const FlowCapabilitiesView({
    super.key,
    required this.phone,
    this.devices = const [],
    this.others = const [],
    this.apple = false,
    this.later = false,
    this.onMain,
    this.importing,
    this.onImport,
    this.onContinue,
    this.onAddDevice,
    this.onBack,
  });

  @override
  Widget build(BuildContext c) {
    final store = apple ? 'Apple Health' : 'Health Connect';
    Widget can(String t, bool yes) => FlowRow(t,
        leading: SizedBox(
          width: I.sm,
          child: yes
              ? const Icon(LucideIcons.check, size: I.sm, color: C.optimal)
              : const Icon(LucideIcons.minus, size: I.sm, color: OV.sub),
        ));
    return FlowPage(
      onBack: onBack,
      step: 2,
      title: 'Here’s what Locus can do with your $phone',
      content: [
        if (devices.isNotEmpty) ...[
          const FlowLabel('Your devices'),
          for (final (i, d) in devices.indexed)
            FlowSourceRow(d,
                main: i == 0,
                onTap: onMain == null ? null : () => onMain!(d.pkg)),
          const SizedBox(height: S.x3),
          FlowNote(
            child: Text(
                devices.length == 1
                    ? 'Locus reads ${devices.first.name}’s heart rate, sleep, '
                        'HRV and steps from $store.'
                    : 'Each minute comes from the main device. When it was '
                        'off or charging, the next one fills in; two devices '
                        'are never averaged. Change the order for sleep, '
                        'workouts and the rest of the day in More → Devices '
                        '→ Data sources.',
                style: OV.small),
          ),
          if (others.isNotEmpty) ...[
            const SizedBox(height: S.x3),
            Text('Also found steps from ${others.join(', ')}.',
                style: OV.small),
          ],
          const SizedBox(height: S.x4),
        ],
        const SizedBox(height: S.x4),
        can('Sleep, sleep need and bedtime planning', true),
        can('Recovery, after 7 nights', true),
        can('Workouts, steps and calories', true),
        can('Locus Age and trends', true),
        can('Live stress and silent wrist alarms need a WHOOP band', false),
        const SizedBox(height: S.x6),
        if (devices.isEmpty)
          FlowNote(
            child: Text(
                later
                    ? '$store isn’t set up yet. You can connect it later in '
                        'More → Devices.'
                    : others.isEmpty
                        ? 'Nothing in $store yet. Locus fills in as your '
                            'watch or ring syncs.'
                        : 'Found steps from ${others.join(', ')}. No watch '
                            'or ring heart rate yet; Locus fills in as one '
                            'syncs.',
                style: OV.small),
          ),
        AnimatedSize(
          duration: motion(c, Motion.slow),
          curve: Ease.standard,
          child: importing == null
              ? const SizedBox(width: double.infinity)
              : Padding(
                  padding: const EdgeInsets.only(top: S.x4),
                  child: FlowNote(
                    child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                              importing! >= 1
                                  ? 'Your history is in.'
                                  : 'Importing your history…',
                              style: OV.small.copyWith(color: C.white)),
                          const SizedBox(height: S.x3),
                          FlowRunBar(value: importing! >= 1 ? 1 : null),
                          const SizedBox(height: S.x3),
                          Text(
                              'You can add a heart rate device while this '
                              'runs.',
                              style: OV.small),
                        ]),
                  ),
                ),
        ),
        const SizedBox(height: S.x6),
        FlowDeviceCard(
          title: 'Add a heart rate device',
          sub: 'Chest strap, or a watch that broadcasts heart rate',
          caps: true,
          onTap: onAddDevice,
        ),
      ],
      foot: importing == null
          ? FlowPill('Start import', onTap: onImport)
          : FlowPill('Continue', onTap: onContinue),
    );
  }
}

// ══════════════════ HEART RATE DEVICES ══════════════════

/// One kind of device, a heart on its left and a chevron on its right.
class FlowDeviceCard extends StatelessWidget {
  final String title, sub;
  final bool caps;
  final VoidCallback? onTap;
  const FlowDeviceCard(
      {super.key,
      required this.title,
      required this.sub,
      this.caps = false,
      this.onTap});

  @override
  Widget build(BuildContext c) => Pressable(
        onTap: onTap,
        semanticLabel: '$title. $sub',
        child: Container(
          constraints: const BoxConstraints(minHeight: S.x16),
          padding: const EdgeInsets.fromLTRB(S.x4, S.x3, S.x3, S.x3),
          decoration: BoxDecoration(
            color: OV.card,
            borderRadius: OV.rCard,
            border: Border.all(color: OV.cardEdge, width: S.hair),
          ),
          child: Row(children: [
            const _SolidHeart(),
            const SizedBox(width: S.x4),
            Expanded(
              child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Text(caps ? title.toUpperCase() : title,
                        style: caps ? OV.capsSmall : OV.cardTitle),
                    const SizedBox(height: S.half),
                    Text(caps ? sub.toUpperCase() : sub,
                        style: caps ? OV.capsSub : OV.small),
                  ]),
            ),
            if (!caps)
              const Icon(LucideIcons.chevronRight, size: I.sm, color: OV.sub),
          ]),
        ),
      );
}

/// The cards' heart: filled, soft grey.
class _SolidHeart extends StatelessWidget {
  const _SolidHeart();

  @override
  Widget build(BuildContext c) => const SizedBox.square(
        dimension: I.lg + S.x1,
        child: CustomPaint(painter: _HeartPainter()),
      );
}

class _HeartPainter extends CustomPainter {
  const _HeartPainter();

  @override
  void paint(Canvas canvas, Size s) {
    final w = s.width, h = s.height;
    final p = Path()
      ..moveTo(w * .5, h * .9)
      ..cubicTo(w * .1, h * .62, -w * .02, h * .38, w * .12, h * .2)
      ..cubicTo(w * .24, h * .04, w * .44, h * .08, w * .5, h * .25)
      ..cubicTo(w * .56, h * .08, w * .76, h * .04, w * .88, h * .2)
      ..cubicTo(w * 1.02, h * .38, w * .9, h * .62, w * .5, h * .9)
      ..close();
    canvas.drawPath(p, Paint()..color = OV.heart);
  }

  @override
  bool shouldRepaint(_HeartPainter o) => false;
}

/// One brand on the heart rate device list.
typedef HrBrand = ({String id, String name, String line});

const kHrBrands = <HrBrand>[
  (
    id: 'fitbit',
    name: 'Fitbit',
    line: 'Fitbit Air, Charge, Sense & Versa · Share heart rate in Google '
        'Health'
  ),
  (id: 'helio', name: 'Helio Strap', line: 'Amazfit Helio Strap · Heart rate push'),
  (id: 'amazfit', name: 'Amazfit', line: 'Amazfit & Zepp watches · Heart rate broadcast'),
  (id: 'garmin', name: 'Garmin', line: 'Forerunner, Fenix, Venu & HRM straps · Broadcast HR'),
  (
    id: 'samsung',
    name: 'Samsung Galaxy',
    line: 'Galaxy Watch & Galaxy Ring · Health app or Bluetooth HR'
  ),
  (id: 'oura', name: 'Oura Ring', line: 'Oura Ring · Read directly over Bluetooth'),
  (id: 'ultrahuman', name: 'Ultrahuman Ring', line: 'Ring Air · Read directly over Bluetooth'),
  (id: 'polar', name: 'Polar & Chest Straps', line: 'Polar, Wahoo, Coospo, Scosche & Magene'),
  (id: 'coros', name: 'Coros', line: 'Pace, Apex & Vertix · Heart rate broadcast'),
  (id: 'xiaomi', name: 'Xiaomi Mi Band', line: 'Xiaomi Smart Band & Mi Band'),
  (id: 'colmi', name: 'Colmi Ring', line: 'R02 – R10 rings · Read directly over Bluetooth'),
];

/// Every kind of heart rate device, and any other that broadcasts.
class FlowHrListView extends StatelessWidget {
  final ValueChanged<HrBrand>? onBrand;
  final VoidCallback? onOther, onBack;
  final List<HrBrand> brands;
  const FlowHrListView({super.key, this.brands = kHrBrands, this.onBrand, this.onOther, this.onBack});

  @override
  Widget build(BuildContext c) => FlowPage(
        onBack: onBack,
        step: 2,
        title: 'Add a heart rate device',
        body: 'Choose your watch, ring or strap for live heart rate during '
            'workouts.',
        content: [
          const SizedBox(height: S.x5),
          for (final b in brands) ...[
            FlowDeviceCard(
                title: b.name,
                sub: b.line,
                onTap: onBrand == null ? null : () => onBrand!(b)),
            const SizedBox(height: S.x3),
          ],
          FlowLink('Other Bluetooth heart rate device',
              caps: false, onTap: onOther),
        ],
      );
}

/// One brand's steps, the nearby-devices ask, then the search.
class FlowBrandView extends StatelessWidget {
  final String brand;
  final String steps;

  /// False shows the ask for nearby devices; true the search.
  final bool searching;
  final List<Widget> found;

  /// Set for a device read through the phone's health store, not over
  /// Bluetooth: said in place of the search.
  final String? note;

  /// What the search said when it could not run.
  final String? problem;
  final String foot;
  final VoidCallback? onAllow, onHome, onBack;

  const FlowBrandView({
    super.key,
    required this.brand,
    required this.steps,
    this.searching = false,
    this.found = const [],
    this.note,
    this.problem,
    this.foot = 'Go to home',
    this.onAllow,
    this.onHome,
    this.onBack,
  });

  @override
  Widget build(BuildContext c) => FlowPage(
        onBack: onBack,
        step: 2,
        title: 'Connect $brand',
        body: steps,
        content: [
          const SizedBox(height: S.x5),
          if (problem != null) ...[
            FlowError(problem!),
            const SizedBox(height: S.x4),
          ],
          AnimatedSwitcher(
            duration: motion(c, Motion.slow),
            child: note != null
                ? FlowNote(
                    key: const ValueKey('note'),
                    child: Text(note!, style: OV.small))
                : searching
                ? Column(
                    key: const ValueKey('search'),
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      const FlowRunBar(),
                      const SizedBox(height: S.x4),
                      Text('Looking for heart rate devices nearby…',
                          style: OV.small),
                      const SizedBox(height: S.x4),
                      ...found,
                    ])
                : FlowDeviceCard(
                    key: const ValueKey('ask'),
                    title: 'Allow nearby devices',
                    sub: 'Your phone asks before Locus can find devices near '
                        'you',
                    caps: true,
                    onTap: onAllow,
                  ),
          ),
        ],
        foot: FlowPill(foot, outline: true, onTap: onHome),
      );
}

// ══════════════════ THE BAND ══════════════════

enum WhoopGen { five, four }

/// Which WHOOP: the two generations, each with the band on it.
class FlowChooseBandView extends StatelessWidget {
  final WhoopGen chosen;
  final ValueChanged<WhoopGen>? onChoose;
  final VoidCallback? onConnect, onOther, onLater, onBack;

  /// A notice for 5.0 owners, set only once it is checked.
  final String? fiveNotice;

  const FlowChooseBandView({
    super.key,
    this.chosen = WhoopGen.four,
    this.onChoose,
    this.onConnect,
    this.onOther,
    this.onLater,
    this.onBack,
    this.fiveNotice,
  });

  @override
  Widget build(BuildContext c) {
    Widget card(WhoopGen g, String title, String sub) {
      final on = g == chosen;
      return Semantics(
        selected: on,
        child: Pressable(
          onTap: onChoose == null ? null : () => onChoose!(g),
          semanticLabel: '$title. $sub',
          child: AnimatedContainer(
            duration: motion(c, OV.fade),
            height: OV.bandCardH,
            margin: const EdgeInsets.only(bottom: S.x3),
            decoration: BoxDecoration(
              color: OV.band,
              borderRadius: OV.rCard,
              border: Border.all(
                  color: on ? OV.chosen : OV.bandEdge,
                  width: on ? S.half + .5 : S.hair),
            ),
            child: Row(children: [
              SizedBox(
                width: S.x16 + S.x6,
                height: OV.bandCardH,
                // The whole band, small: the render has no sensor side to
                // close in on.
                child: const Padding(
                  padding: EdgeInsets.symmetric(vertical: S.x2),
                  child: BandArt(),
                ),
              ),
              Expanded(
                child: Column(
                    mainAxisSize: MainAxisSize.min,
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(title, style: OV.bandTitle),
                      const SizedBox(height: S.x1),
                      Text(sub, style: OV.small),
                    ]),
              ),
              const SizedBox(width: S.x3),
            ]),
          ),
        ),
      );
    }

    final label = chosen == WhoopGen.five ? 'WHOOP 5.0 / MG' : 'WHOOP 4.0';
    return FlowPage(
      onBack: onBack,
      corner: FlowCorner('Later', onTap: onLater),
      title: 'Connect your WHOOP',
      body: 'Pick your band’s generation so Locus starts the right Bluetooth '
          'session.',
      content: [
        const SizedBox(height: S.x5),
        card(WhoopGen.five, 'WHOOP 5.0 / MG', 'Latest generation strap & MG family'),
        card(WhoopGen.four, 'WHOOP 4.0', 'WHOOP 4.0 band family'),
        AnimatedSize(
          duration: motion(c, Motion.slow),
          curve: Ease.standard,
          child: chosen == WhoopGen.five && fiveNotice != null
              ? Container(
                  width: double.infinity,
                  padding: const EdgeInsets.all(S.x3),
                  decoration: BoxDecoration(
                    borderRadius: OV.rCard,
                    border: Border.all(color: OV.amberEdge),
                  ),
                  child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text('WHOOP 5.0 / MG firmware',
                            style: OV.small.copyWith(color: OV.amber)),
                        const SizedBox(height: S.x1),
                        Text(fiveNotice!, style: OV.small.copyWith(color: C.white)),
                      ]),
                )
              : const SizedBox(width: double.infinity),
        ),
        FlowLink('Use another watch or ring ›', caps: false, onTap: onOther),
      ],
      foot: FlowPill('Connect $label', onTap: onConnect),
    );
  }
}

/// Looking for the band: the band large, a bar running, then the result.
class FlowConnectingView extends StatelessWidget {
  final String status;
  final bool failed;
  final VoidCallback? onHelp, onRetry, onSkip, onBack;

  const FlowConnectingView({
    super.key,
    this.status = 'Searching for your band…',
    this.failed = false,
    this.onHelp,
    this.onRetry,
    this.onSkip,
    this.onBack,
  });

  @override
  Widget build(BuildContext c) => Scaffold(
        backgroundColor: OV.foot,
        body: PageGround(
          decoration: OV.ground,
          child: SafeArea(
            child: Column(children: [
              FlowBar(
                  onBack: onBack, corner: FlowCorner('Skip', onTap: onSkip)),
              const Expanded(
                flex: 5,
                child: Padding(
                  padding: EdgeInsets.symmetric(horizontal: S.x8),
                  child: BandArt(),
                ),
              ),
              const SizedBox(height: S.x6),
              Text(failed ? 'Couldn’t connect' : 'Connecting',
                  style: OV.connecting),
              const SizedBox(height: S.x2),
              Text(status, style: OV.small, textAlign: TextAlign.center),
              const SizedBox(height: S.x4),
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: S.x16 + S.x5),
                child: FlowRunBar(value: failed ? 0 : null),
              ),
              const Spacer(),
              Padding(
                padding:
                    const EdgeInsets.fromLTRB(OV.margin, 0, OV.margin, S.x5),
                child: Column(children: [
                  FlowPill(failed ? 'Retry connection' : 'Pairing…',
                      onTap: failed ? onRetry : null),
                  const SizedBox(height: S.x3),
                  FlowPill('Need pairing help?', outline: true, onTap: onHelp),
                ]),
              ),
            ]),
          ),
        ),
      );
}

// ══════════════════ HISTORY, AND THE END ══════════════════

/// How to bring WHOOP's own history over, and where to do it later.
class FlowHistoryView extends StatelessWidget {
  final VoidCallback? onChoose, onSkip, onBack;
  final bool busy;
  const FlowHistoryView(
      {super.key, this.onChoose, this.onSkip, this.onBack, this.busy = false});

  @override
  Widget build(BuildContext c) {
    Widget step(int n, String text) => Padding(
          padding: const EdgeInsets.only(bottom: S.x4),
          child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Container(
              width: I.lg,
              height: I.lg,
              alignment: Alignment.center,
              decoration: BoxDecoration(
                  shape: BoxShape.circle,
                  border: Border.all(color: OV.faint, width: S.hair)),
              child: Text('$n', style: OV.small.copyWith(color: C.white)),
            ),
            const SizedBox(width: S.x4),
            Expanded(child: Text(text, style: OV.row.copyWith(height: 1.4))),
          ]),
        );
    return FlowPage(
      onBack: onBack,
      corner: FlowCorner('Skip', onTap: onSkip),
      title: 'Bring your WHOOP history',
      body: 'Your past recovery, sleep, strain and workouts from the WHOOP '
          'app, so your trends don’t start from today.',
      content: [
        const SizedBox(height: S.x6),
        step(1, 'In the WHOOP app, open More, then App Settings, then Data '
            'Export.'),
        step(2, 'Ask for your data. WHOOP emails you a link to a zip file, '
            'usually within a day.'),
        step(3, 'Save the zip to this phone, then choose it here. The zip is '
            'fine, or the CSV files inside it.'),
        const SizedBox(height: S.x2),
        FlowNote(
          child: Text(
              'Waiting for the email? Skip for now. You’ll find this later in '
              'More → App settings → Integrations → Import WHOOP data.',
              style: OV.small),
        ),
      ],
      foot: Column(mainAxisSize: MainAxisSize.min, children: [
        FlowPill('Choose my export', busy: busy, onTap: onChoose),
        FlowLink('Skip for now', onTap: onSkip),
      ]),
    );
  }
}

/// The last page: the phone with the notice lifting off it.
class FlowDoneView extends StatelessWidget {
  final bool notifications;
  final VoidCallback? onHome;
  const FlowDoneView({super.key, this.notifications = true, this.onHome});

  @override
  Widget build(BuildContext c) => FlowPage(
        low: true,
        picture: const Padding(
          padding: EdgeInsets.only(left: S.x16, bottom: S.x16 + S.x10),
          child: PhoneNoticeArt(height: 280),
        ),
        title: notifications
            ? 'Notifications are enabled'
            : 'You’re all set',
        body: notifications
            ? 'You’re set for your morning recovery, bedtime reminders and band '
                'battery alerts.'
            : 'Notifications are off. Turn them on any time in More → '
                'App settings → Notifications.',
        foot: FlowPill('Go to home', onTap: onHome),
      );
}
