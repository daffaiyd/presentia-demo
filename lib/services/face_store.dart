/// Vektor wajah aplikasi demo: hanya di memori selama satu sesi, tidak ditulis ke perangkat
/// dan tidak pernah dikirim ke mana pun. Dihapus saat sesi diakhiri.
class FaceStore {
  static final Map<String, List<List<double>>> _vectors = {};

  static Future<bool> has(String uid) async => (_vectors[uid] ?? const []).isNotEmpty;

  static Future<List<List<double>>> load(String uid) async => List.of(_vectors[uid] ?? const []);

  static Future<void> save(String uid, List<List<double>> vectors) async => _vectors[uid] = vectors;

  static void clear() => _vectors.clear();
}
