import 'dart:async';
import 'dart:io' show gzip;
import 'dart:typed_data';

import 'package:flutter/foundation.dart' show Listenable;
import 'package:flutter_test/flutter_test.dart';
import 'package:openstrap_edge/ble/ble_state.dart';
import 'package:openstrap_edge/ble/firmware_flash.dart';
import 'package:openstrap_protocol/openstrap_protocol.dart';

class _Link implements FlashLink {
  bool canFlashV = true;
  double? batt = 80;
  int ends = 0;
  int? failOnOpcode;
  bool beginOk = true;
  bool unresolved = false;
  @override
  bool get commitUnresolved => unresolved;
  @override
  Listenable? get commitChanges => null;
  @override
  bool get lastCommandSent => sentV;
  bool sentV = true;
  @override
  void markCommitUnresolved() => unresolved = true;
  @override
  void acknowledgeCommit() => unresolved = false;
  int? rejectOpcode;

  /// When set, the next command to this opcode waits on it.
  int? holdOpcode;
  Completer<void>? hold;
  final sent = <int>[];
  final payloads = <List<int>>[];
  @override
  bool get canFlash => canFlashV;
  @override
  double? get batteryPct => batt;
  @override
  bool begin() => beginOk;
  @override
  void end() => ends++;
  @override
  Future<CorrelatedResponse?> command(int opcode, List<int> payload,
      {Duration timeout = const Duration(seconds: 5)}) async {
    sent.add(opcode);
    payloads.add(payload);
    if (opcode == holdOpcode) await (hold = Completer<void>()).future;
    if (opcode == failOnOpcode) return null;
    return CorrelatedResponse(
        opcode: opcode,
        seq: 1,
        status: opcode == rejectOpcode ? 0 : 1,
        fields: const {});
  }
}

void main() {
  final img = Uint8List(300);
  test('stages, verifies, then waits: commit is not sent', () async {
    final l = _Link();
    final c = FirmwareFlashController(l)..load('a.bin', img);
    await c.stage();
    expect(c.phase, FlashPhase.verified);
    expect(l.sent.first, 0x8E);
    expect(l.sent.last, 0x53);
    expect(l.sent.contains(0x90), isFalse);
    expect(l.ends, 0);
  });
  test('every chunk goes out, in order, with its own bytes', () async {
    final big = Uint8List.fromList(List.generate(FwUpdate.chunk * 3 + 7, (i) => i % 251));
    final l = _Link();
    final c = FirmwareFlashController(l)..load('a.bin', big);
    await c.stage();
    final data = <int>[];
    for (var i = 0; i < l.sent.length; i++) {
      if (l.sent[i] == FwUpdate.loadData) data.add(i);
    }
    expect(data.length, 4);
    for (var k = 0; k < data.length; k++) {
      final off = k * FwUpdate.chunk;
      final end = (off + FwUpdate.chunk).clamp(0, big.length);
      expect(l.payloads[data[k]],
          FwUpdate.loadDataPayload(off, big.sublist(off, end)));
    }
    expect(c.chunksDone, 4);
  });
  test('commit only after verified, and releases the link', () async {
    final l = _Link();
    final c = FirmwareFlashController(l)..load('a.bin', img);
    await c.commit();
    expect(l.sent, isEmpty);
    await c.stage();
    await c.commit();
    expect(l.sent.contains(0x90), isTrue);
    // A clean commit is followed by the reboot that runs the new image.
    expect(l.sent.indexOf(0x90) < l.sent.indexOf(0x1D), isTrue);
    expect(l.sent.last, 0x1D);
    expect(c.phase, FlashPhase.committed);
    expect(l.ends, 1);
  });
  test('a rejected or unanswered commit does not reboot the strap', () async {
    for (final bad in [
      _Link()..rejectOpcode = 0x90,
      _Link()..failOnOpcode = 0x90,
    ]) {
      final c = FirmwareFlashController(bad)..load('a.bin', img);
      await c.stage();
      await c.commit();
      expect(bad.sent.contains(0x1D), isFalse);
    }
  });
  test('a rejected chunk stops before verify and commit', () async {
    final l = _Link()..failOnOpcode = 0x8F;
    final c = FirmwareFlashController(l)..load('a.bin', img);
    await c.stage();
    expect(c.phase, FlashPhase.failed);
    expect(l.sent.contains(0x53), isFalse);
    expect(l.sent.contains(0x90), isFalse);
  });
  test('low or unknown battery blocks', () {
    final l = _Link()..batt = 30;
    final c = FirmwareFlashController(l)..load('a.bin', img);
    expect(c.blocker, isNotNull);
    l.batt = null;
    expect(c.blocker, isNotNull);
  });
  test('an oversize file is blocked', () {
    final c = FirmwareFlashController(_Link())
      ..load('a.bin', Uint8List(FirmwareFlashController.maxImageBytes + 1));
    expect(c.blocker, isNotNull);
  });
  test('abandon after verify releases the link and never commits', () async {
    final l = _Link();
    final c = FirmwareFlashController(l)..load('a.bin', img);
    await c.stage();
    c.abandon();
    expect(l.ends, 1);
    expect(l.sent.contains(0x90), isFalse);
  });
  test('cancel mid-stage stops before verify and releases the link', () async {
    final l = _Link();
    final c = FirmwareFlashController(l)..load('a.bin', img);
    final f = c.stage();
    c.cancel();
    await f;
    expect(l.sent.contains(0x53), isFalse);
    expect(l.sent.contains(0x90), isFalse);
    expect(l.ends, 1);
  });

  test('an unanswered commit is unknown, releases the link, offers no retry',
      () async {
    final l = _Link()..failOnOpcode = 0x90;
    final c = FirmwareFlashController(l)..load('a.bin', img);
    await c.stage();
    await c.commit();
    expect(c.phase, FlashPhase.commitUnknown);
    expect(c.failure, FlashFailure.commitUnknown);
    expect(l.ends, 1);
    final before = l.sent.length;
    await c.stage();
    c.load('b.bin', img);
    expect(l.sent.length, before);
    expect(c.fileName, 'a.bin');
  });
  test('a commit that never reached the transport is not unresolved',
      () async {
    final l = _Link()..failOnOpcode = 0x90;
    final c = FirmwareFlashController(l)..load('a.bin', img);
    await c.stage();
    l.sentV = false;
    await c.commit();
    expect(l.unresolved, isFalse);
    expect(c.phase, FlashPhase.failed);
    expect(c.failure, FlashFailure.commitRejected);
  });
  test('an explicit rejection of the commit may be restaged', () async {
    final l = _Link()..rejectOpcode = 0x90;
    final c = FirmwareFlashController(l)..load('a.bin', img);
    await c.stage();
    await c.commit();
    expect(c.phase, FlashPhase.failed);
    expect(c.failure, FlashFailure.commitRejected);
  });
  test('stop while the last chunk is in flight never reaches verify', () async {
    final l = _Link()..holdOpcode = 0x8F;
    final c = FirmwareFlashController(l)..load('a.bin', img);
    final f = c.stage();
    await Future<void>.delayed(Duration.zero);
    c.cancel();
    l.hold!.complete();
    await f;
    expect(c.phase, FlashPhase.failed);
    expect(c.failure, FlashFailure.cancelled);
    expect(l.sent.contains(0x53), isFalse);
    expect(l.ends, 1);
  });
  test('stop while verify is in flight does not offer the commit', () async {
    final l = _Link()..holdOpcode = 0x53;
    final c = FirmwareFlashController(l)..load('a.bin', img);
    final f = c.stage();
    await Future<void>.delayed(Duration.zero);
    c.cancel();
    l.hold!.complete();
    await f;
    expect(c.phase, FlashPhase.failed);
    expect(l.ends, 1);
  });
  test('dispose mid-command keeps the claim until the command returns',
      () async {
    final l = _Link()..holdOpcode = 0x8F;
    final c = FirmwareFlashController(l)..load('a.bin', img);
    final f = c.stage();
    await Future<void>.delayed(Duration.zero);
    c.dispose();
    expect(l.ends, 0);
    l.hold!.complete();
    await f;
    expect(l.ends, 1);
    expect(l.sent.contains(0x53), isFalse);
  });
  test('leaving mid-commit still records an unanswered commit', () async {
    final l = _Link()
      ..holdOpcode = 0x90
      ..failOnOpcode = 0x90;
    final c = FirmwareFlashController(l)..load('a.bin', img);
    await c.stage();
    final f = c.commit();
    await Future<void>.delayed(Duration.zero);
    c.dispose();
    l.hold!.complete();
    await f;
    expect(l.unresolved, isTrue);
    expect(l.ends, 1);
    expect(FirmwareFlashController(l).phase, FlashPhase.commitUnknown);
  });
  test('leaving mid-commit still reboots into an accepted image', () async {
    final l = _Link()..holdOpcode = 0x90;
    final c = FirmwareFlashController(l)..load('a.bin', img);
    await c.stage();
    final f = c.commit();
    await Future<void>.delayed(Duration.zero);
    c.dispose();
    l.hold!.complete();
    await f;
    expect(l.sent.last, 0x1D);
    expect(l.ends, 1);
  });
  test('dispose with nothing in flight releases at once', () async {
    final l = _Link();
    final c = FirmwareFlashController(l)..load('a.bin', img);
    await c.stage();
    c.dispose();
    expect(l.ends, 1);
  });
  test('a controller that never claimed does not release anything', () {
    final l = _Link();
    FirmwareFlashController(l).dispose();
    expect(l.ends, 0);
  });
  test('an empty file is a blocker, not a throw', () {
    final c = FirmwareFlashController(_Link());
    expect(() => c.load('empty.bin', Uint8List(0)), returnsNormally);
    expect(c.blocker, FlashBlock.noImage);
  });
  test('choosing another file after verify releases the claim', () async {
    final l = _Link();
    final c = FirmwareFlashController(l)..load('a.bin', img);
    await c.stage();
    c.load('b.bin', img);
    expect(l.ends, 1);
    expect(c.phase, FlashPhase.idle);
    expect(c.fileName, 'b.bin');
  });
  test('a refused takeover fails without releasing', () async {
    final l = _Link()..beginOk = false;
    final c = FirmwareFlashController(l)..load('a.bin', img);
    await c.stage();
    expect(c.failure, FlashFailure.takeover);
    expect(l.sent, isEmpty);
    expect(l.ends, 0);
  });

  test('an unresolved commit survives the screen: a new controller is locked',
      () async {
    final l = _Link()..failOnOpcode = 0x90;
    final c = FirmwareFlashController(l)..load('a.bin', img);
    await c.stage();
    await c.commit();
    expect(l.unresolved, isTrue);
    c.dispose();
    final again = FirmwareFlashController(l);
    expect(again.phase, FlashPhase.commitUnknown);
    final before = l.sent.length;
    again.load('b.bin', img);
    await again.stage();
    expect(l.sent.length, before);
    expect(again.fileName, isNull);
  });
  test('acknowledging the unresolved commit is the only way back', () async {
    final l = _Link()..unresolved = true;
    final c = FirmwareFlashController(l);
    expect(c.settled, isTrue);
    c.acknowledgeUnresolved();
    expect(l.unresolved, isFalse);
    expect(c.phase, FlashPhase.idle);
    c.load('a.bin', img);
    await c.stage();
    expect(c.phase, FlashPhase.verified);
  });

  group('prepareFirmwareImage', () {
    // A well-formed inner image: 512-byte header + [payloadLen] payload, with
    // the two payload-CRC slots and the header-CRC slot filled in, as the strap
    // (and straplab's loadImage) require.
    Uint8List validInner(int payloadLen) {
      final d = Uint8List(0x200 + payloadLen);
      for (var i = 0; i < payloadLen; i++) {
        d[0x200 + i] = (i * 7 + 3) & 0xFF;
      }
      void put(int o, int v) {
        d[o] = v & 0xFF;
        d[o + 1] = (v >> 8) & 0xFF;
        d[o + 2] = (v >> 16) & 0xFF;
        d[o + 3] = (v >> 24) & 0xFF;
      }

      final pc = crc32(Uint8List.sublistView(d, 0x200));
      put(0x000, pc);
      put(0x1FC, pc);
      put(0x1F8, crc32(Uint8List.sublistView(d, 0x008, 0x1F8)));
      return d;
    }

    test('passes a valid raw inner image through unchanged', () {
      final d = validInner(64);
      expect(prepareFirmwareImage(d), d);
    });

    test('unwraps a .zbin transport file to its inner image', () {
      final inner = validInner(128);
      final payload = Uint8List.fromList(gzip.encode(inner));
      final zbin = Uint8List(0x200 + payload.length);
      zbin.setRange(0x200, zbin.length, payload);
      void put(int o, int v) {
        zbin[o] = v & 0xFF;
        zbin[o + 1] = (v >> 8) & 0xFF;
        zbin[o + 2] = (v >> 16) & 0xFF;
        zbin[o + 3] = (v >> 24) & 0xFF;
      }

      put(0x004, payload.length); // compressed size
      put(0x114, zbin.length); // total size
      put(0x11C, 0x200); // header size
      expect(prepareFirmwareImage(zbin), inner);
    });

    test('rejects a wrong payload checksum instead of staging it', () {
      final d = validInner(64);
      d[0x200] ^= 0xFF; // corrupt the payload, leave the CRC slots
      expect(() => prepareFirmwareImage(d), throwsA(isA<FirmwareImageError>()));
    });

    test('rejects a non 4-byte-aligned image', () {
      final d = validInner(66); // 0x200 + 66 is not a multiple of 4
      // Fix the CRCs so alignment is the only remaining fault.
      expect(() => prepareFirmwareImage(d), throwsA(isA<FirmwareImageError>()));
    });

    test('rejects a file too small to be an image', () {
      expect(() => prepareFirmwareImage(Uint8List(16)),
          throwsA(isA<FirmwareImageError>()));
    });
  });
}
