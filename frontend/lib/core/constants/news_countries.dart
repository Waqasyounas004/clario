/// Countries the backend (GNews) supports for GET /news?country=...
/// A null code means Worldwide (no country filter).
class NewsCountry {
  const NewsCountry(this.code, this.name);

  final String? code;
  final String name;

  bool get isWorldwide => code == null;
}

class NewsCountries {
  NewsCountries._();

  static const NewsCountry worldwide = NewsCountry(null, 'Worldwide');

  static const List<NewsCountry> all = [
    worldwide,
    NewsCountry('au', 'Australia'),
    NewsCountry('br', 'Brazil'),
    NewsCountry('ca', 'Canada'),
    NewsCountry('cn', 'China'),
    NewsCountry('eg', 'Egypt'),
    NewsCountry('fr', 'France'),
    NewsCountry('de', 'Germany'),
    NewsCountry('gr', 'Greece'),
    NewsCountry('hk', 'Hong Kong'),
    NewsCountry('in', 'India'),
    NewsCountry('ie', 'Ireland'),
    NewsCountry('il', 'Israel'),
    NewsCountry('it', 'Italy'),
    NewsCountry('jp', 'Japan'),
    NewsCountry('nl', 'Netherlands'),
    NewsCountry('no', 'Norway'),
    NewsCountry('pk', 'Pakistan'),
    NewsCountry('pe', 'Peru'),
    NewsCountry('ph', 'Philippines'),
    NewsCountry('pt', 'Portugal'),
    NewsCountry('ro', 'Romania'),
    NewsCountry('ru', 'Russia'),
    NewsCountry('sg', 'Singapore'),
    NewsCountry('es', 'Spain'),
    NewsCountry('se', 'Sweden'),
    NewsCountry('ch', 'Switzerland'),
    NewsCountry('tw', 'Taiwan'),
    NewsCountry('ua', 'Ukraine'),
    NewsCountry('gb', 'United Kingdom'),
    NewsCountry('us', 'United States'),
  ];

  /// The country with this code, or Worldwide if the code is null or unknown.
  static NewsCountry byCode(String? code) =>
      all.firstWhere((c) => c.code != null && c.code == code, orElse: () => worldwide);
}
