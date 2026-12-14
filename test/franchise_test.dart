import 'package:cinevora/metadata/tmdb_client.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('MCU keyword wins and names the row', () {
    final f = TmdbClient.franchiseRefFrom({
      'belongs_to_collection': {'id': 131292, 'name': 'Iron Man Collection'},
      'keywords': {
        'keywords': [
          {'id': 9715, 'name': 'superhero'},
          {'id': 180547, 'name': 'marvel cinematic universe (mcu)'},
        ],
      },
    });
    expect(f!.collectionId, 131292);
    expect(f.keywordId, 180547);
    expect(f.name, 'Marvel Cinematic Universe');
  });

  test('exact universe keyword and studio fallback', () {
    final mcu = TmdbClient.franchiseRefFrom({
      'keywords': {
        'keywords': [
          {'id': 180547, 'name': 'Marvel Cinematic Universe'},
        ],
      },
    });
    expect(mcu!.keywordId, 180547);
    expect(mcu.name, 'Marvel Cinematic Universe');

    final studio = TmdbClient.franchiseRefFrom({
      'keywords': {'results': const []},
      'production_companies': [
        {'id': 420, 'name': 'Marvel Studios'},
      ],
    });
    expect(studio!.companyId, 420);
    expect(studio.name, 'Marvel Cinematic Universe');
  });

  test('collection only strips the suffix; unrelated titles have none', () {
    final hp = TmdbClient.franchiseRefFrom({
      'belongs_to_collection': {'id': 1241, 'name': 'Harry Potter Collection'},
    });
    expect(hp!.name, 'Harry Potter');
    expect(hp.hasUniverse, isFalse);

    expect(
      TmdbClient.franchiseRefFrom({
        'keywords': {
          'keywords': [
            {'id': 1, 'name': 'shared universe'},
          ],
        },
      }),
      isNull,
    );
  });
}
