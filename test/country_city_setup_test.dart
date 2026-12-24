// Country and city are not asked at setup (Edit profile has them). What is
// stored there is what the profile header reads.

import 'package:flutter_test/flutter_test.dart';
import 'package:openstrap_edge/ui2/profile/my_profile.dart';

void main() {
  test('the profile line shows City, CC or the country name', () {
    final today = DateTime(2026, 12, 8);
    expect(profileLine({'username': 'a', 'city': 'Gyor', 'country': 'HU'}, today),
        '@a • Gyor, HU');
    expect(profileLine({'username': 'a', 'country': 'HU'}, today),
        '@a • Hungary');
    expect(profileLine({'username': 'a'}, today), '@a');
  });
}
