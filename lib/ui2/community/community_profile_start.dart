part of 'community.dart';

// The first open after the intro (the user, 2026-12-03): setup no longer asks
// for a username, so the community does, with a profile picture that can be
// left for later. Shown while the signed-in profile has no username.

class _ProfileStart extends StatefulWidget {
  final VoidCallback onDone;

  /// Shown as a tab, over the tab bar's room.
  final bool tab;
  const _ProfileStart({required this.onDone, this.tab = false});

  @override
  State<_ProfileStart> createState() => _ProfileStartState();
}

/// What a username may hold: letters, digits, dot and underscore, 3 to 24.
final _usernameShape = RegExp(r'^[A-Za-z0-9._]{3,24}$');

class _ProfileStartState extends State<_ProfileStart> {
  final _name = TextEditingController();
  bool _saving = false;
  String? _error;

  @override
  void dispose() {
    _name.dispose();
    super.dispose();
  }

  String get _typed => _name.text.trim().replaceFirst('@', '');

  Future<void> _photo() async {
    try {
      final f = await ImagePicker().pickImage(
          source: ImageSource.gallery, maxWidth: 800, imageQuality: 85);
      if (f == null || !mounted) return;
      final b = await f.readAsBytes();
      if (!mounted) return;
      await _busy(context, 'Saving', () => _svc.setAvatar(b));
      if (mounted) setState(() {});
    } catch (_) {
      if (mounted) _say(context, 'Could not open your pictures.');
    }
  }

  Future<void> _save() async {
    final u = _typed;
    if (!_usernameShape.hasMatch(u)) {
      setState(() => _error =
          'Use 3 to 24 letters, numbers, dots or underscores.');
      return;
    }
    setState(() {
      _saving = true;
      _error = null;
    });
    try {
      await _svc.updateProfile({'username': u});
      if (!mounted) return;
      widget.onDone();
    } catch (e) {
      if (!mounted) return;
      final msg = communityError(e);
      setState(() => _error = msg.contains('duplicate') || msg.contains('unique')
          ? 'That username is taken.'
          : msg);
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  @override
  Widget build(BuildContext c) {
    final p = P.of(c);
    final me = _svc.profile;
    return SafeArea(
      child: ListView(
        padding: EdgeInsets.fromLTRB(S.gutter, S.x10, S.gutter,
            widget.tab ? S.navBar + S.x6 : S.x6),
        children: [
          Text('Your community profile',
              textAlign: TextAlign.center,
              style: F.t2.copyWith(color: p.ink)),
          const SizedBox(height: S.x2),
          Text(
            'Pick the name people find you by. The picture you set in your '
            'profile is used here; it can be changed any time in Privacy.',
            textAlign: TextAlign.center,
            style: F.cap.copyWith(color: p.ink3, height: 1.5),
          ),
          const SizedBox(height: S.x8),
          Center(
            child: Pressable(
              onTap: _saving ? null : _photo,
              semanticLabel: me?.avatarPath == null
                  ? 'Add a profile picture'
                  : 'Change the profile picture',
              child: Stack(clipBehavior: Clip.none, children: [
                CommunityAvatar(me?.name ?? '', me?.hue ?? 0,
                    size: S.x16 + S.x8, photo: me?.avatarPath),
                Positioned(
                  right: 0,
                  bottom: 0,
                  child: Container(
                    width: S.x8,
                    height: S.x8,
                    decoration: BoxDecoration(
                        color: p.card2,
                        shape: BoxShape.circle,
                        border: Border.all(color: p.bg, width: S.half)),
                    child: Icon(LucideIcons.camera, size: I.sm, color: p.ink),
                  ),
                ),
              ]),
            ),
          ),
          const SizedBox(height: S.x2),
          Text(
            me?.avatarPath == null ? 'Add a picture (optional)' : 'Change picture',
            textAlign: TextAlign.center,
            style: F.over.copyWith(color: p.ink3),
          ),
          const SizedBox(height: S.x8),
          AppField(
            label: 'Username',
            controller: _name,
            hint: 'e.g. max.runs',
            maxLength: 24,
            autocorrect: false,
            enableSuggestions: false,
            errorText: _error,
            semanticLabel: 'Username',
            textInputAction: TextInputAction.done,
            onChanged: (_) => setState(() => _error = null),
            onSubmitted: (_) => _save(),
          ),
          const SizedBox(height: S.x6),
          BigButton('Continue',
              busy: _saving,
              onTap: _saving || _typed.isEmpty ? null : _save),
        ],
      ),
    );
  }
}
