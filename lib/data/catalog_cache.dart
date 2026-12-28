/// One stored catalogue response and when it was fetched.
typedef CachedCatalogPayload = ({DateTime fetchedAt, String payload});

/// Keeps catalogue responses on the device, so a deck that was loaded once
/// does not ask the catalogue again for a while and still opens offline.
abstract class CatalogCache {
  /// The stored response for [cacheKey] whatever its age, or null.
  Future<CachedCatalogPayload?> readCatalogCache(String cacheKey);

  Future<void> writeCatalogCache(
    String cacheKey,
    String payload, {
    required DateTime now,
  });
}
