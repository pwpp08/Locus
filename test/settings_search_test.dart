import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:openstrap_edge/ui2/profile/settings_search.dart';

Widget _p() => const SizedBox();

final _index = [
  SettingsEntry('Notifications', 'App settings', _p, isPage: true),
  SettingsEntry(
    'Quiet hours',
    'App settings › Notifications',
    _p,
    keys: 'do not disturb',
  ),
  SettingsEntry(
    'Heart rate settings',
    'Activity settings',
    _p,
    keys: 'zones bpm',
    isPage: true,
  ),
  SettingsEntry(
    'Units and time',
    'App settings',
    _p,
    keys: 'metric imperial',
    isPage: true,
  ),
  SettingsEntry('Status bar chip', 'Live activity', _p),
];

List<String> _find(String q) =>
    searchSettings(q, _index).map((e) => e.title).toList();

void main() {
  test('nothing under three letters', () {
    expect(_find('no'), isEmpty);
    expect(_find(' q '), isEmpty);
    expect(_find('quie'), ['Quiet hours']);
  });

  test('a word inside another word is found', () {
    expect(_find('ifica'), contains('Notifications'));
    expect(_find('hour'), ['Quiet hours']);
  });

  test('one letter wrong, missing, extra or swapped still finds it', () {
    expect(_find('notifcations'), contains('Notifications')); // missing
    expect(_find('notiffications'), contains('Notifications')); // extra
    expect(_find('notifivations'), contains('Notifications')); // wrong
    expect(_find('ntoifications'), contains('Notifications')); // swapped
    expect(_find('hart'), contains('Heart rate settings'));
  });

  test('two letters wrong is not a match', () {
    expect(_find('nxtifixations'), isEmpty);
  });

  test('other words for an entry find it, ranked under its title', () {
    expect(_find('imperial'), ['Units and time']);
    expect(_find('disturb'), ['Quiet hours']);
    expect(_find('notif').first, 'Notifications');
  });

  test('every query word has to fit', () {
    expect(_find('quiet zones'), isEmpty);
    expect(_find('heart zones'), ['Heart rate settings']);
  });

  test('the real index has no two rows alike', () {
    final keys = kSettingsIndex.map((e) => '${e.title}|${e.where}').toList();
    expect(keys.toSet().length, keys.length);
  });
}
