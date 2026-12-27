// The vector tile reader, against tiles written here byte by byte.

import 'dart:convert';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:openstrap_edge/ui2/activity/vector_tile.dart';

List<int> _varint(int v) => [
      for (; v > 0x7f; v >>= 7) v & 0x7f | 0x80,
      v,
    ];
List<int> _bytes(int field, List<int> b) =>
    [..._varint(field << 3 | 2), ..._varint(b.length), ...b];
List<int> _text(int field, String s) => _bytes(field, utf8.encode(s));
int _zig(int v) => v << 1 ^ v >> 31;

/// A layer of one feature: its [props], and its geometry's command numbers.
List<int> _layer(String name, Map<String, String> props, List<int> geom) =>
    _bytes(3, [
      ..._text(1, name),
      ..._bytes(2, [
        ..._bytes(2, [
          for (var i = 0; i < props.length; i++) ...[i, i],
        ]),
        24, 2,
        ..._bytes(4, [for (final g in geom) ..._varint(g)]),
      ]),
      for (final k in props.keys) ..._text(3, k),
      for (final v in props.values) ..._bytes(4, _text(1, v)),
      ..._varint(5 << 3), ..._varint(4096),
    ]);

/// Move to (0, 2048), line to (4096, 2048), line back up to (2048, 1024).
final _line = [
  9, _zig(0), _zig(2048),
  2 << 3 | 2, _zig(4096), _zig(0), _zig(-2048), _zig(-1024),
];

void main() {
  test('a road is read in tile units, negative steps and all', () {
    final t = decodeVectorTile(Uint8List.fromList(
        _layer('transportation', {'class': 'primary'}, _line)));
    expect(t.shapes.keys, [MapInk.primary]);
    expect(t.shapes[MapInk.primary]!.single, [0, .5, 1, .5, .5, .25]);
    expect(t.path(MapInk.primary)!.getBounds().width, 1);
  });

  test('a street keeps its name, in latin letters when it has them', () {
    final t = decodeVectorTile(Uint8List.fromList(_layer(
        'transportation_name',
        {'name': 'Улица', 'name:latin': 'Ulitsa', 'class': 'minor'},
        _line)));
    expect(t.names.single.text, 'Ulitsa');
    expect(t.names.single.road, MapInk.minor);
  });

  test('a metro tunnel and an unknown layer are left out', () {
    final t = decodeVectorTile(Uint8List.fromList([
      ..._layer('transportation', {'class': 'transit', 'brunnel': 'tunnel'},
          _line),
      ..._layer('poi', {'class': 'bar'}, _line),
    ]));
    expect(t.shapes, isEmpty);
    expect(t.names, isEmpty);
  });

  test('bytes cut short throw instead of drawing half a map', () {
    final whole = _layer('transportation', {'class': 'primary'}, _line);
    expect(
        () => decodeVectorTile(
            Uint8List.fromList(whole.sublist(0, whole.length - 9))),
        throwsA(anything));
  });

  test('truncated varint and zero extent throw FormatException', () {
    // Dangling continuation byte (high bit set) inside a varint.
    expect(
      () => decodeVectorTile(Uint8List.fromList([0x80])),
      throwsA(isA<FormatException>()),
    );
    // Layer with extent = 0.
    final zeroExtent = _bytes(3, [
      ..._text(1, 'transportation'),
      ..._varint(5 << 3),
      ..._varint(0),
    ]);
    expect(
      () => decodeVectorTile(Uint8List.fromList(zeroExtent)),
      throwsA(isA<FormatException>()),
    );
  });
}
