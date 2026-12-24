// The Android OS autoConnect wait and everything that cancels it behind its
// back: any disconnect() for the band ends the pending connect.
import 'dart:async';

import 'package:flutter_blue_plus/flutter_blue_plus.dart';
import 'package:flutter_blue_plus_platform_interface/flutter_blue_plus_platform_interface.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:openstrap_edge/ble/ble_engine.dart';

const id = 'AA:BB:CC:DD:EE:FF';

/// Mirrors FlutterBluePlusPlugin.java: a connect while one is already pending
/// for this address answers "already connecting"; disconnect cancels it.
base class _Fbp extends FlutterBluePlusPlatform {
  final calls = <String>[];
  bool pending = false;
  bool pendingAuto = false;
  final _conn = StreamController<BmConnectionStateResponse>.broadcast();

  @override
  Stream<BmConnectionStateResponse> get onConnectionStateChanged => _conn.stream;

  @override
  Future<BmBluetoothAdapterState> getAdapterState(
          BmBluetoothAdapterStateRequest r) async =>
      BmBluetoothAdapterState(adapterState: BmAdapterStateEnum.on);

  @override
  Future<bool> connect(BmConnectRequest r) async {
    calls.add('connect auto=${r.autoConnect} alreadyPending=$pending');
    if (pending) return true;
    pending = true;
    pendingAuto = r.autoConnect;
    return true;
  }

  @override
  Future<bool> disconnect(BmDisconnectRequest r) async {
    calls.add('disconnect (cancels pending auto=$pendingAuto, pending=$pending)');
    if (!pending) return false;
    pending = false;
    pendingAuto = false;
    Future(() => _conn.add(BmConnectionStateResponse(
        remoteId: r.remoteId,
        connectionState: BmConnectionStateEnum.disconnected,
        disconnectReasonCode: 23789258,
        disconnectReasonString: 'connection canceled')));
    return true;
  }
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  late _Fbp fbp;
  late BleEngine engine;
  bool? waited;

  setUp(() async {
    fbp = _Fbp();
    FlutterBluePlusPlatform.instance = fbp;
    engine = BleEngine(
        onRecord: (_, _) async {}, onState: (_) {}, log: (_) {});
    waited = null;
    // The reconnect loop parks here (Android, after 4 direct attempts).
    unawaited(engine
        .waitForOsAutoConnect(id, keepWaiting: () => true)
        .then((v) => waited = v));
    await Future<void>.delayed(const Duration(milliseconds: 300));
    expect(fbp.pendingAuto, isTrue, reason: 'OS pending connect armed');
  });

  test('unpair cancels the pending connect and releases the waiter', () async {
    await engine.disconnect();
    await Future<void>.delayed(const Duration(milliseconds: 300));
    expect(fbp.pending, isFalse, reason: 'the phone must not pick it up later');
    expect(waited, isFalse);
  });

  test('a failed foreground connect releases the waiter so it can re-arm',
      () async {
    expect(await engine.connectToRemoteId(id, generationHint: 'gen4'), isFalse);
    await Future<void>.delayed(const Duration(seconds: 1));
    expect(waited, isFalse,
        reason: 'its pending connect is gone; it has to be told');
  }, timeout: const Timeout(Duration(seconds: 90)));
}
