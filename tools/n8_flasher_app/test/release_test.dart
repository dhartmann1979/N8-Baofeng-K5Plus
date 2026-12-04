import 'package:flutter_test/flutter_test.dart';
import 'package:n8_flasher/core/firmware.dart';

void main() {
  test('Release: höchste Versionsnummer statt „Latest“', () {
    final r = newestOf([
      {'tag_name': 'v0.10.3', 'html_url': 'a', 'assets': []},
      {
        'tag_name': 'v0.10.10',
        'html_url': 'b',
        'assets': [
          {'name': 'N8-K5Plus-v0.10.10.BF', 'browser_download_url': 'u'}
        ]
      },
      {'tag_name': 'v0.11.0-rc1', 'prerelease': true, 'html_url': 'c', 'assets': []},
      {'tag_name': 'v0.9.5', 'html_url': 'd', 'assets': []},
    ]);
    expect(r.tag, 'v0.10.10');
    expect(r.assets['N8-K5Plus-v0.10.10.BF'], 'u');
  });
}
