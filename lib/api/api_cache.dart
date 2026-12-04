import 'package:petal/api/api.dart';
import 'package:petal/api/backend/backend_api.dart';
import 'package:petal/api/cache/async_cache.dart';
import 'package:petal/api/catalog_api.dart';
import 'package:petal/api/query_proxy.dart';
import 'package:petal/api/tmdb/tmdb.dart';
import 'package:petal/models/addon.dart';
import 'package:petal/models/addon_resource.dart';
import 'package:petal/models/catalog.dart';
import 'package:petal/models/catalog_item.dart';
import 'package:petal/models/tmdb/tmdb_search_result.dart';

class ApiCache {
  static Future<List<Addon>>? _addonsFuture;
  static bool? _addonsLoggedIn;
  static final Map<String, Future<List<CatalogItem>>> _catalogItemsFuture = {};
  static final _tmdbSearchResult = AsyncCache<String, TmdbSearchResult>(
    ttl: const Duration(hours: 6),
  );

  static final Map<String, List<Catalog>> _catalogs = {};

  static Future<List<Addon>> getAddons() {
    // Rebuild when the auth state flips, so a guest list never sticks
    // after login (and vice versa after logout).
    final loggedIn = BackendApi.authState.loggedIn;
    if (_addonsFuture == null || _addonsLoggedIn != loggedIn) {
      _addonsLoggedIn = loggedIn;
      _addonsFuture =
          loggedIn ? BackendApi.fetchUserAddons() : _guestAddons();
    }
    return _addonsFuture!;
  }

  static void refreshAddons() {
    final loggedIn = BackendApi.authState.loggedIn;
    _addonsLoggedIn = loggedIn;
    _addonsFuture =
        loggedIn ? BackendApi.fetchUserAddons() : _guestAddons();
  }

  /// Built-in addons used without an account: Cinemeta for catalogs and
  /// Comet for streams. Manifests are fetched directly, no backend needed.
  static const _guestManifestUrls = [
    'https://v3-cinemeta.strem.io/manifest.json',
    'https://comet.elfhosted.com/manifest.json',
  ];

  static Future<List<Addon>> _guestAddons() async {
    final addons = <Addon>[];
    for (final manifestUrl in _guestManifestUrls) {
      try {
        final response =
            await BackendApi.dio.get(QueryProxy.wrap(manifestUrl));
        final data = response.data;
        final manifest = data is Map<String, dynamic>
            ? data
            : data is Map
                ? Map<String, dynamic>.from(data)
                : null;
        if (response.statusCode != 200 || manifest == null) continue;
        final resources = manifest['resources'];
        addons.add(Addon(
          id: manifest['id']?.toString() ?? manifestUrl,
          userId: '',
          manifestUrl: manifestUrl,
          baseUrl: manifestUrl.replaceAll('/manifest.json', ''),
          manifest: manifest,
          enabledResources: {
            if (resources is List)
              for (final r in resources) AddonResource.fromJson(r).name,
          },
          forced: 0,
        ));
      } catch (_) {
        // One dead default must not take down the other.
      }
    }
    return addons;
  }

  static List<Catalog> getCatalogs(Addon addon) {
    return _catalogs.putIfAbsent(addon.id, () => Api.generateCatalogs(addon));
  }

  static Future<List<CatalogItem>> getCatalogItems(Catalog catalog) {
    return _catalogItemsFuture.putIfAbsent(
      catalog.url,
      () => CatalogApi.fetchCatalogItems(catalog),
    );
  }

  static Future<TmdbSearchResult> getTmdbSearch(String imdbId) {
    return _tmdbSearchResult.get(imdbId, () => TMDB.search(imdbId));
  }
}
