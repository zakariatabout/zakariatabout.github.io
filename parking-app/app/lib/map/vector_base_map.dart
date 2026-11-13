/// Façade du fond de carte vectoriel.
///
/// Le moteur vectoriel (vector_map_tiles 10 → flutter_gpu → dart:ffi)
/// n'existe pas sur le web : l'importer directement casse `flutter build web`.
/// Toute l'app passe donc par cette façade ; le web reçoit le stub (repli
/// raster), les plateformes natives reçoivent le moteur GPU.
library;

export 'vector_base_map_stub.dart'
    if (dart.library.ffi) 'vector_base_map_gpu.dart';
