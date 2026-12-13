// Background "analyze this meal" jobs. The person snaps a photo (or types a
// description), the job runs while they leave the screen, and the day page
// shows it as a card: analyzing, then "ready to review". Nothing is logged
// from here: the AI proposes, the person confirms on the result screen.
//
// In memory only (a job lost to an app kill costs one retake). The downscaled
// photo is written to app storage as food_photos/<id>.jpg right away, so the
// path can be stored on the entries when the meal is logged.

import 'dart:async';
import 'dart:io';
import 'dart:isolate';

import 'package:flutter/foundation.dart';
import 'package:image/image.dart' as img;
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';

import '../coach/coach_config.dart';
import '../coach/coach_engine.dart' show CoachException;
import 'food_ai.dart';

enum FoodJobState { analyzing, ready, failed }

class FoodJob {
  FoodJob({
    required this.id,
    required this.date,
    required this.config,
    this.meal,
    this.photo,
    this.text = '',
    this.labelPhoto = false,
    DateTime? startedAt,
  }) : startedAt = startedAt ?? DateTime.now();

  final String id;

  /// Day label the meal is for.
  final String date;
  final String? meal;
  final String text;

  /// The photo is a nutrition label, not a plate.
  final bool labelPhoto;
  final CoachConfig config;
  final DateTime startedAt;

  /// Downscaled JPEG bytes (null for a text-only job).
  Uint8List? photo;

  /// Where the downscaled photo was saved (null for text-only, or if saving
  /// failed — the meal then logs without a picture).
  String? photoPath;

  FoodJobState state = FoodJobState.analyzing;
  FoodEstimate? result;

  /// Human text for [FoodJobState.failed] (a provider message or a short
  /// description of what went wrong).
  String? error;
}

/// Shrink a camera JPEG: longest side [maxSide] px, JPEG quality [quality].
/// Runs in an isolate. Returns the input unchanged when it cannot be decoded.
Future<Uint8List> downscalePhoto(
  Uint8List bytes, {
  int maxSide = 1024,
  int quality = 80,
}) =>
    Isolate.run(() => _downscaleSync(bytes, maxSide, quality));

Uint8List _downscaleSync(Uint8List bytes, int maxSide, int quality) {
  try {
    var im = img.decodeImage(bytes);
    if (im == null) return bytes;
    im = img.bakeOrientation(im);
    final longest = im.width > im.height ? im.width : im.height;
    if (longest > maxSide) {
      im = im.width >= im.height
          ? img.copyResize(im, width: maxSide)
          : img.copyResize(im, height: maxSide);
    }
    return Uint8List.fromList(img.encodeJpg(im, quality: quality));
  } catch (_) {
    return bytes;
  }
}

typedef FoodAnalyzer = Future<FoodEstimate> Function(
  CoachConfig config, {
  String text,
  List<Uint8List> photos,
});

typedef PhotoSaver = Future<String?> Function(String id, Uint8List jpeg);

Future<String?> _savePhoto(String id, Uint8List jpeg) async {
  try {
    final dir = Directory(
      p.join((await getApplicationDocumentsDirectory()).path, 'food_photos'),
    );
    await dir.create(recursive: true);
    final f = File(p.join(dir.path, '$id.jpg'));
    await f.writeAsBytes(jpeg, flush: true);
    return f.path;
  } catch (_) {
    return null;
  }
}

Future<FoodEstimate> _analyze(
  CoachConfig config, {
  String text = '',
  List<Uint8List> photos = const [],
}) =>
    analyzeFood(config: config, text: text, photos: photos);

class FoodJobs extends ChangeNotifier {
  static int _seq = 0;

  FoodJobs({FoodAnalyzer? analyzer, PhotoSaver? photoSaver, bool downscale = true})
      : _analyzer = analyzer ?? _analyze,
        _save = photoSaver ?? _savePhoto,
        _downscale = downscale;

  static final FoodJobs instance = FoodJobs();

  final FoodAnalyzer _analyzer;
  final PhotoSaver _save;
  final bool _downscale;
  final List<FoodJob> _jobs = [];

  /// Oldest first.
  List<FoodJob> get jobs => List.unmodifiable(_jobs);

  /// The jobs for one day label (what that day's page lists).
  List<FoodJob> jobsFor(String date) =>
      [for (final j in _jobs) if (j.date == date) j];

  FoodJob? byId(String id) {
    for (final j in _jobs) {
      if (j.id == id) return j;
    }
    return null;
  }

  int get analyzingCount =>
      _jobs.where((j) => j.state == FoodJobState.analyzing).length;

  /// Start a job and return it at once (state analyzing). Give a [photo]
  /// (any JPEG, it is downscaled), a [text], or both. [labelPhoto] tells the
  /// model the photo is a nutrition label.
  FoodJob start({
    required CoachConfig config,
    required String date,
    String? meal,
    Uint8List? photo,
    String text = '',
    bool labelPhoto = false,
  }) {
    final job = FoodJob(
      // The clock alone repeats when two meals are sent in one tick.
      id: 'fj${DateTime.now().microsecondsSinceEpoch}-${_seq++}',
      date: date,
      config: config,
      meal: meal,
      photo: photo,
      text: text,
      labelPhoto: labelPhoto,
    );
    _jobs.add(job);
    notifyListeners();
    unawaited(_run(job, prepare: true));
    return job;
  }

  /// Run a failed job again (same photo, same text).
  void retry(String id) {
    final j = byId(id);
    if (j == null || j.state != FoodJobState.failed) return;
    j
      ..state = FoodJobState.analyzing
      ..error = null;
    notifyListeners();
    unawaited(_run(j, prepare: false));
  }

  /// Remove a job. [deletePhoto] removes its saved picture too: right when
  /// the person throws the job away, wrong after the meal was logged (the
  /// entries now point at the file).
  void dismiss(String id, {bool deletePhoto = true}) {
    final j = byId(id);
    if (j == null) return;
    _jobs.remove(j);
    notifyListeners();
    final path = j.photoPath;
    if (deletePhoto && path != null) {
      unawaited(File(path).delete().then((_) {}, onError: (_) {}));
    }
  }

  Future<void> _run(FoodJob job, {required bool prepare}) async {
    try {
      if (prepare && job.photo != null) {
        if (_downscale) job.photo = await downscalePhoto(job.photo!);
        job.photoPath = await _save(job.id, job.photo!);
      }
      final prompt = job.labelPhoto
          ? 'This is a photo of a nutrition label. ${job.text}'.trim()
          : job.text;
      final est = await _analyzer(
        job.config,
        text: prompt,
        photos: job.photo == null ? const [] : [job.photo!],
      );
      if (!_jobs.contains(job)) return; // dismissed while running
      if (est.isEmpty) {
        job.state = FoodJobState.failed;
        job.error = job.photo == null
            ? 'No food found in that description.'
            : 'No food found in the photo.';
      } else {
        job.result = est;
        job.state = FoodJobState.ready;
      }
    } on CoachException catch (e) {
      job.state = FoodJobState.failed;
      job.error = e.message;
    } catch (e) {
      job.state = FoodJobState.failed;
      job.error = 'Could not analyze this meal.';
    }
    if (_jobs.contains(job)) notifyListeners();
  }
}
