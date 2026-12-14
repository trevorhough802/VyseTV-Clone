import 'package:cinevora/metadata/metadata_repository.dart';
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

  test('franchise stems from titles', () {
    expect(
      franchiseStem('Harry Potter and the Goblet of Fire'),
      'Harry Potter',
    );
    expect(franchiseStem('Transformers: Dark of the Moon'), 'Transformers');
    expect(franchiseStem('Iron Man 3'), 'Iron Man');
    expect(franchiseStem('Rocky IV'), 'Rocky');
    expect(franchiseStem('Star Trek: Discovery'), 'Star Trek');
    expect(franchiseStem('Breaking Bad'), isNull);
  });

  test('franchise entries need a sequel marker after the name', () {
    expect(isFranchiseEntry('Iron Man', 'Iron Man 2'), isTrue);
    expect(isFranchiseEntry('Iron Man', 'Iron Man'), isTrue);
    expect(
      isFranchiseEntry(
        'Harry Potter',
        'Harry Potter and the Chamber of Secrets',
      ),
      isTrue,
    );
    expect(isFranchiseEntry('Star Trek', 'Star Trek: Picard'), isTrue);
    expect(isFranchiseEntry('Home', 'Home Alone'), isFalse);
    expect(isFranchiseEntry('Alien', 'Aliens'), isFalse);
    expect(
      isFranchiseEntry('Transformers', 'Transformers: Rise of the Beasts'),
      isTrue,
    );
  });
}
