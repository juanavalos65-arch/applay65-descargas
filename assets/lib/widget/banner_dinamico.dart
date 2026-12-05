import 'dart:async';
import 'package:flutter/material.dart';
import 'package:cloud_firestore/cloud_firestore.dart';
import '../services/emergency_sound_service.dart';

class BannerItemData {
  final String id;
  final String texto;
  final Color color;
  final IconData icono;
  final String tipo;

  const BannerItemData({
    required this.id,
    required this.texto,
    required this.color,
    required this.icono,
    required this.tipo,
  });
}

class BannerDinamico extends StatefulWidget {
  const BannerDinamico({super.key});

  static final ValueNotifier<List> _localItems = ValueNotifier<List>([]);

  static String _formatearConPlacaAlFrente(String texto) {
    final limpio = texto.trim();
    final match = RegExp(
      r'Placa[:\s]*([A-Z0-9-]{4,10})',
      caseSensitive: false,
    ).firstMatch(limpio);
    if (match != null) {
      final placa = match.group(1)!.toUpperCase();
      final sinPlacaAlFinal = limpio
          .replaceAll(
            RegExp(r'[•\-|]?\s*Placa[:\s]*[A-Z0-9-]{4,10}',
                caseSensitive: false),
            '',
          )
          .trim();
      if (!sinPlacaAlFinal.startsWith('PLACA $placa')) {
        return 'PLACA $placa • $sinPlacaAlFinal';
      }
    }
    return limpio;
  }

  static Future<void> publicarLocal({
    required String id,
    required String texto,
    Color color = const Color(0xFFB71C1C),
    IconData icono = Icons.warning_amber_rounded,
    String tipo = 'alerta',
  }) async {
    final actual = List.from(_localItems.value);
    actual.removeWhere((raw) => (raw as BannerItemData).id == id);
    actual.insert(
      0,
      BannerItemData(
        id: id,
        texto: _formatearConPlacaAlFrente(texto),
        color: color,
        icono: icono,
        tipo: tipo,
      ),
    );
    _localItems.value = actual;
  }

  static Future<void> quitarLocal(String id) async {
    final actual = List.from(_localItems.value);
    actual.removeWhere((raw) => (raw as BannerItemData).id == id);
    _localItems.value = actual;
  }

  @override
  State<BannerDinamico> createState() => _BannerDinamicoState();
}

class _BannerDinamicoState extends State<BannerDinamico> {
  final PageController _pageCtrl = PageController();
  final Set _alertasYaHabladas = {};
  final Map _cacheVehiculos = {};

  Timer? _autoScrollTimer;
  int _currentIndex = 0;

  bool _cargaInicialRobos = true;
  bool _cargaInicialNovedades = true;
  bool _cargaInicialSOS = true;
  bool _cargaInicialAccidentes = true;

  List _robosNube = [];
  List _novedadesNube = [];
  List _sosNube = [];
  List _accidentesNube = [];
  List _camarasNube = [];

  StreamSubscription? _subRobos;
  StreamSubscription? _subNovedades;
  StreamSubscription? _subSOS;
  StreamSubscription? _subAccidentes;
  StreamSubscription? _subCamaras;

  static const List _estadoBaseSinAlertas = [
    BannerItemData(
      id: 'estado_vial_ok',
      texto:
          '🛡️ S.O.S. AUTO • Red activa de alertas viales y seguridad vehicular en tiempo real',
      color: Color(0xFF1B5E20),
      icono: Icons.verified_user_rounded,
      tipo: 'novedad',
    ),
  ];

  @override
  void initState() {
    super.initState();
    BannerDinamico._localItems.addListener(_onLocalChanged);
    _escucharColeccionesNube();
    _iniciarRotacionAutomatica();
  }

  String _extraerPlaca(Map d) {
    final raw = (d['plate'] ?? d['placa'] ?? '').toString().trim().toUpperCase();
    if (raw == 'SIN PLACA' || raw == 'SINPLACA') return '';
    return raw;
  }

  String _armarSpecsDesdeMapa(Map d) {
    final directo = (d['detalleVehiculo'] ?? d['vehicleSpecs'] ?? d['vehiculo'] ?? '')
        .toString()
        .trim();
    if (directo.isNotEmpty && directo != 'Vehículo S.O.S. Auto' && directo != 'Vehículo') {
      return directo;
    }

    final tipo = (d['vehicleType'] ?? d['tipoVehiculo'] ?? d['type'] ?? d['tipo'] ?? '')
        .toString()
        .trim();
    final marca = (d['brand'] ?? d['marca'] ?? '').toString().trim();
    final modelo = (d['model'] ?? d['modelo'] ?? d['linea'] ?? '').toString().trim();
    final color = (d['color'] ?? '').toString().trim();

    final partes = [
      if (tipo.isNotEmpty) tipo,
      if (marca.isNotEmpty) marca,
      if (modelo.isNotEmpty) modelo,
      if (color.isNotEmpty) 'color $color',
    ];
    return partes.join(' ').trim();
  }

  String _extraerDetalleVehiculo(Map d) {
    final local = _armarSpecsDesdeMapa(d);
    if (local.isNotEmpty) return local;

    final placa = _extraerPlaca(d);
    if (placa.isNotEmpty) {
      if (_cacheVehiculos.containsKey(placa)) {
        return (_cacheVehiculos[placa] ?? '').toString();
      }
      _buscarVehiculoEnNube(placa);
    }
    return '';
  }

  Future<void> _buscarVehiculoEnNube(String placa) async {
    if (_cacheVehiculos.containsKey(placa)) return;
    _cacheVehiculos[placa] = '';
    try {
      var snap = await FirebaseFirestore.instance
          .collection('vehicles')
          .where('plate', isEqualTo: placa)
          .limit(1)
          .get();
      if (snap.docs.isEmpty) {
        snap = await FirebaseFirestore.instance
            .collection('vehicles')
            .where('placa', isEqualTo: placa)
            .limit(1)
            .get();
      }
      if (snap.docs.isNotEmpty) {
        final specs = _armarSpecsDesdeMapa(snap.docs.first.data());
        if (specs.isNotEmpty && mounted) {
          setState(() {
            _cacheVehiculos[placa] = specs;
          });
        }
      }
    } catch (_) {}
  }

  Future<String> _obtenerVehiculoParaVoz(Map d, String placa) async {
    final actual = _extraerDetalleVehiculo(d);
    if (actual.isNotEmpty) return actual;
    if (placa.isEmpty) return '';
    await _buscarVehiculoEnNube(placa);
    return (_cacheVehiculos[placa] ?? '').toString();
  }

  String _deletrearPlacaParaVoz(String placa) {
    final limpia = placa.trim().toUpperCase();
    if (limpia.isEmpty || limpia == 'SIN PLACA' || limpia == 'SINPLACA') {
      return '';
    }
    return limpia.split('').join(' ');
  }

  DateTime? _parseFecha(dynamic val) {
    if (val == null) return null;
    if (val is Timestamp) return val.toDate().toUtc();
    if (val is DateTime) return val.toUtc();
    return DateTime.tryParse(val.toString())?.toUtc();
  }

  void _onLocalChanged() {
    if (!mounted) return;
    _currentIndex = 0;
    if (_pageCtrl.hasClients) {
      _pageCtrl.jumpToPage(0);
    }
    setState(() {});
  }

  void _escucharColeccionesNube() {
    // 1. Vehículos robados activos
    try {
      _subRobos = FirebaseFirestore.instance
          .collection('vehiculos_robados')
          .orderBy('timestamp', descending: true)
          .limit(15)
          .snapshots()
          .listen((snap) async {
        if (!mounted) return;

        final List activos = [];
        for (final doc in snap.docs) {
          final d = doc.data();
          if (d['recuperado'] == true || d['activa'] == false) continue;
          activos.add(doc);
        }

        if (_cargaInicialRobos) {
          for (final rawDoc in activos) {
            final doc = rawDoc as QueryDocumentSnapshot;
            _alertasYaHabladas.add('robo_${doc.id}');
            final p = _extraerPlaca(doc.data() as Map);
            if (p.isNotEmpty) unawaited(_buscarVehiculoEnNube(p));
          }
          _cargaInicialRobos = false;
        } else {
          for (final change in snap.docChanges) {
            if (change.type == DocumentChangeType.added) {
              final d = change.doc.data() ?? {};
              if (d['recuperado'] == true || d['activa'] == false) continue;
              final clave = 'robo_${change.doc.id}';
              if (_alertasYaHabladas.contains(clave)) continue;
              _alertasYaHabladas.add(clave);

              final placa = _extraerPlaca(d);
              final vehiculo = await _obtenerVehiculoParaVoz(d, placa);
              final ciudad = (d['ciudad'] ?? d['city'] ?? '').toString().trim();
              final placaVoz = _deletrearPlacaParaVoz(placa);

              final textoVoz =
                  'Alerta de robo de auto en S.O.S. Auto. '
                  '${placaVoz.isNotEmpty ? "Placa $placaVoz. " : ""}'
                  '${vehiculo.isNotEmpty ? "$vehiculo. " : "Vehículo reportado. "}'
                  '${ciudad.isNotEmpty ? "En $ciudad." : ""}';

              unawaited(
                EmergencySoundService.startSiren(
                  mensaje: textoVoz,
                  repeticiones: 2,
                ),
              );
            }
          }
        }

        if (!mounted) return;
        setState(() {
          _robosNube = activos.map((rawDoc) {
            final doc = rawDoc as QueryDocumentSnapshot;
            final d = doc.data() as Map;
            final placa = _extraerPlaca(d);
            final placaTexto = placa.isNotEmpty ? placa : 'SIN PLACA';
            final vehiculo = _extraerDetalleVehiculo(d);
            final ciudad = (d['ciudad'] ?? d['city'] ?? 'Colombia').toString();
            final detalle =
                (d['detalle'] ?? d['ultima_ubicacion'] ?? '').toString();
            final texto =
                '🚨 ROBO PLACA $placaTexto • ${vehiculo.isNotEmpty ? vehiculo : "Vehículo"} ($ciudad)${detalle.isNotEmpty ? " - $detalle" : ""}';
            return BannerItemData(
              id: 'robo_${doc.id}',
              texto: texto,
              color: const Color(0xFFB71C1C),
              icono: Icons.warning_amber_rounded,
              tipo: 'robo',
            );
          }).toList();
          _currentIndex = 0;
        });
      }, onError: (_) {});
    } catch (_) {}

    // 2. Accidentes viales (colección dedicada)
    try {
      _subAccidentes = FirebaseFirestore.instance
          .collection('accidentes')
          .orderBy('timestamp', descending: true)
          .limit(15)
          .snapshots()
          .listen((snap) async {
        if (!mounted) return;
        final ahora = DateTime.now().toUtc();
        final List vigentes = [];

        for (final doc in snap.docs) {
          final d = doc.data();
          if (d['activa'] == false || d['active'] == false) continue;
          final fechaBase =
              _parseFecha(d['timestamp']) ?? _parseFecha(d['creadaEn']);
          if (fechaBase != null &&
              ahora.difference(fechaBase).inMinutes >= 30) {
            continue;
          }
          vigentes.add(doc);
        }

        if (_cargaInicialAccidentes) {
          for (final rawDoc in vigentes) {
            final doc = rawDoc as QueryDocumentSnapshot;
            _alertasYaHabladas.add('acc_${doc.id}');
            final p = _extraerPlaca(doc.data() as Map);
            if (p.isNotEmpty) unawaited(_buscarVehiculoEnNube(p));
          }
          _cargaInicialAccidentes = false;
        } else {
          for (final change in snap.docChanges) {
            if (change.type == DocumentChangeType.added) {
              final d = change.doc.data() ?? {};
              if (d['activa'] == false || d['active'] == false) continue;
              final fechaBase =
                  _parseFecha(d['timestamp']) ?? _parseFecha(d['creadaEn']);
              if (fechaBase != null &&
                  ahora.difference(fechaBase).inMinutes >= 30) {
                continue;
              }
              final clave = 'acc_${change.doc.id}';
              if (_alertasYaHabladas.contains(clave)) continue;
              _alertasYaHabladas.add(clave);

              final placa = _extraerPlaca(d);
              final vehiculo = await _obtenerVehiculoParaVoz(d, placa);
              final gravedad = (d['gravedad'] ?? 'Accidente vial').toString();
              final ciudad = (d['ciudad'] ?? d['sector'] ?? '').toString();
              final placaVoz = _deletrearPlacaParaVoz(placa);

              final textoVoz =
                  'Alerta de accidente vial. $gravedad. '
                  '${placaVoz.isNotEmpty ? "Placa $placaVoz. " : ""}'
                  '${vehiculo.isNotEmpty ? "$vehiculo. " : ""}'
                  '${ciudad.isNotEmpty ? "En $ciudad." : "Conduzca con precaución."}';

              unawaited(
                EmergencySoundService.startSiren(
                  mensaje: textoVoz,
                  repeticiones: 2,
                ),
              );
            }
          }
        }

        if (!mounted) return;
        setState(() {
          _accidentesNube = vigentes.map((rawDoc) {
            final doc = rawDoc as QueryDocumentSnapshot;
            final d = doc.data() as Map;
            final placa = _extraerPlaca(d);
            final vehiculo = _extraerDetalleVehiculo(d);
            final gravedad = (d['gravedad'] ?? 'Accidente vial').toString();
            final ciudad = (d['ciudad'] ?? d['sector'] ?? '').toString();
            final prefijoPlaca = placa.isNotEmpty ? 'PLACA $placa • ' : '';
            final prefijoVehiculo = vehiculo.isNotEmpty ? '$vehiculo • ' : '';

            return BannerItemData(
              id: 'acc_${doc.id}',
              texto:
                  '🚑 ACCIDENTE $prefijoPlaca$prefijoVehiculo$gravedad${ciudad.isNotEmpty ? " ($ciudad)" : ""}',
              color: const Color(0xFFC62828),
              icono: Icons.car_crash,
              tipo: 'accidente',
            );
          }).toList();
          _currentIndex = 0;
        });
      }, onError: (_) {});
    } catch (_) {}

    // 3. Novedades viales (duración 30 min)
    try {
      _subNovedades = FirebaseFirestore.instance
          .collection('novedades_viales')
          .orderBy('timestamp', descending: true)
          .limit(20)
          .snapshots()
          .listen((snap) async {
        if (!mounted) return;
        final ahora = DateTime.now().toUtc();
        final List vigentes = [];

        for (final doc in snap.docs) {
          final d = doc.data();
          if (d['activa'] == false || d['activo'] == false) continue;

          final bool esPermanente = d['esPermanente'] == true;
          if (!esPermanente) {
            final fechaBase =
                _parseFecha(d['timestamp']) ?? _parseFecha(d['creadaEn']);
            if (fechaBase != null &&
                ahora.difference(fechaBase).inMinutes >= 30) {
              continue;
            }
          }
          vigentes.add(doc);
        }

        if (_cargaInicialNovedades) {
          for (final rawDoc in vigentes) {
            final doc = rawDoc as QueryDocumentSnapshot;
            _alertasYaHabladas.add('nov_${doc.id}');
            final p = _extraerPlaca(doc.data() as Map);
            if (p.isNotEmpty) unawaited(_buscarVehiculoEnNube(p));
          }
          _cargaInicialNovedades = false;
        } else {
          for (final change in snap.docChanges) {
            if (change.type == DocumentChangeType.added) {
              final d = change.doc.data() ?? {};
              if (d['activa'] == false || d['activo'] == false) continue;

              final fechaBase =
                  _parseFecha(d['timestamp']) ?? _parseFecha(d['creadaEn']);
              if (fechaBase != null &&
                  ahora.difference(fechaBase).inMinutes >= 30) {
                continue;
              }

              final clave = 'nov_${change.doc.id}';
              if (_alertasYaHabladas.contains(clave)) continue;
              _alertasYaHabladas.add(clave);

              final tipo = (d['tipo'] ?? 'Novedad vial').toString();
              final cat = (d['categoriaBase'] ?? '').toString();
              final placa = _extraerPlaca(d);
              final vehiculo = await _obtenerVehiculoParaVoz(d, placa);
              final ciudad = (d['ciudad'] ?? d['sector'] ?? '').toString();
              final placaVoz = _deletrearPlacaParaVoz(placa);

              if (cat.contains('Emergencia') || tipo.contains('Peligro')) {
                final textoVoz =
                    'Alerta de emergencia S.O.S. Persona en peligro. '
                    '${placaVoz.isNotEmpty ? "Placa $placaVoz. " : ""}'
                    '${vehiculo.isNotEmpty ? "$vehiculo. " : ""}'
                    '${ciudad.isNotEmpty ? "En $ciudad." : ""}';
                unawaited(
                  EmergencySoundService.startSiren(
                    mensaje: textoVoz,
                    repeticiones: 2,
                  ),
                );
              } else if (cat.contains('Accidente') ||
                  tipo.contains('Accidente')) {
                final textoVoz =
                    'Alerta de accidente vial. $tipo. '
                    '${placaVoz.isNotEmpty ? "Placa $placaVoz. " : ""}'
                    '${vehiculo.isNotEmpty ? "$vehiculo. " : ""}'
                    '${ciudad.isNotEmpty ? "En $ciudad." : "Conduzca con precaución."}';
                unawaited(
                  EmergencySoundService.startSiren(
                    mensaje: textoVoz,
                    repeticiones: 2,
                  ),
                );
              } else {
                final textoVoz =
                    'Atención conductor. $tipo'
                    '${ciudad.isNotEmpty ? " en $ciudad" : ""}.';
                unawaited(
                  EmergencySoundService.anunciarNovedadVial(
                    textoVoz,
                    enfriamientoSegundos: 3,
                  ),
                );
              }
            }
          }
        }

        if (!mounted) return;
        setState(() {
          _novedadesNube = vigentes.map((rawDoc) {
            final doc = rawDoc as QueryDocumentSnapshot;
            final d = doc.data() as Map;
            final tipo = (d['tipo'] ?? d['titulo'] ?? 'Novedad vial').toString();
            final cat = (d['categoriaBase'] ?? '').toString();
            final placa = _extraerPlaca(d);
            final vehiculo = _extraerDetalleVehiculo(d);
            final sector = (d['sector'] ?? d['ciudad'] ?? '').toString();
            final bool esSOS =
                cat.contains('Emergencia') || tipo.contains('Peligro');
            final bool esAccidente =
                cat.contains('Accidente') || tipo.contains('Accidente');

            final prefijoPlaca = placa.isNotEmpty ? 'PLACA $placa • ' : '';
            final prefijoVehiculo = vehiculo.isNotEmpty ? '$vehiculo • ' : '';

            if (esSOS) {
              return BannerItemData(
                id: 'nov_${doc.id}',
                texto: '🆘 EN PELIGRO $prefijoPlaca$prefijoVehiculo$tipo ($sector)',
                color: const Color(0xFF8E0000),
                icono: Icons.notifications_active,
                tipo: 'emergencia',
              );
            } else if (esAccidente) {
              return BannerItemData(
                id: 'nov_${doc.id}',
                texto:
                    '🚑 ACCIDENTE $prefijoPlaca$prefijoVehiculo$tipo${sector.isNotEmpty ? " ($sector)" : ""}',
                color: const Color(0xFFC62828),
                icono: Icons.car_crash,
                tipo: 'accidente',
              );
            } else {
              return BannerItemData(
                id: 'nov_${doc.id}',
                texto: sector.isNotEmpty ? '⚠️ $tipo • $sector' : '⚠️ $tipo',
                color: const Color(0xFFE65100),
                icono: Icons.traffic_rounded,
                tipo: 'novedad',
              );
            }
          }).toList();
          _currentIndex = 0;
        });
      }, onError: (_) {});
    } catch (_) {}

    // 4. Colección dedicada emergencias_sos
    try {
      _subSOS = FirebaseFirestore.instance
          .collection('emergencias_sos')
          .orderBy('timestamp', descending: true)
          .limit(10)
          .snapshots()
          .listen((snap) async {
        if (!mounted) return;
        final ahora = DateTime.now().toUtc();
        final List vigentes = [];

        for (final doc in snap.docs) {
          final d = doc.data();
          if (d['activa'] == false || d['activo'] == false) continue;
          final fechaBase =
              _parseFecha(d['timestamp']) ?? _parseFecha(d['creadaEn']);
          if (fechaBase != null &&
              ahora.difference(fechaBase).inMinutes >= 30) {
            continue;
          }
          vigentes.add(doc);
        }

        if (_cargaInicialSOS) {
          for (final rawDoc in vigentes) {
            final doc = rawDoc as QueryDocumentSnapshot;
            _alertasYaHabladas.add('sos_${doc.id}');
            final p = _extraerPlaca(doc.data() as Map);
            if (p.isNotEmpty) unawaited(_buscarVehiculoEnNube(p));
          }
          _cargaInicialSOS = false;
        } else {
          for (final change in snap.docChanges) {
            if (change.type == DocumentChangeType.added) {
              final d = change.doc.data() ?? {};
              if (d['activa'] == false || d['activo'] == false) continue;
              final clave = 'sos_${change.doc.id}';
              if (_alertasYaHabladas.contains(clave)) continue;
              _alertasYaHabladas.add(clave);

              final amenaza =
                  (d['amenaza'] ?? d['tipo'] ?? 'Persona en peligro').toString();
              final placa = _extraerPlaca(d);
              final vehiculo = await _obtenerVehiculoParaVoz(d, placa);
              final ciudad = (d['ciudad'] ?? d['sector'] ?? '').toString();
              final placaVoz = _deletrearPlacaParaVoz(placa);

              final textoVoz =
                  'Alerta de emergencia S.O.S. $amenaza. '
                  '${placaVoz.isNotEmpty ? "Placa $placaVoz. " : ""}'
                  '${vehiculo.isNotEmpty ? "$vehiculo. " : ""}'
                  '${ciudad.isNotEmpty ? "En $ciudad." : ""}';

              unawaited(
                EmergencySoundService.startSiren(
                  mensaje: textoVoz,
                  repeticiones: 2,
                ),
              );
            }
          }
        }

        if (!mounted) return;
        setState(() {
          _sosNube = vigentes.map((rawDoc) {
            final doc = rawDoc as QueryDocumentSnapshot;
            final d = doc.data() as Map;
            final amenaza =
                (d['amenaza'] ?? d['tipo'] ?? 'Persona en peligro').toString();
            final placa = _extraerPlaca(d);
            final vehiculo = _extraerDetalleVehiculo(d);
            final sector = (d['ciudad'] ?? d['sector'] ?? '').toString();
            final prefijoPlaca = placa.isNotEmpty ? 'PLACA $placa • ' : '';
            final prefijoVehiculo = vehiculo.isNotEmpty ? '$vehiculo • ' : '';

            return BannerItemData(
              id: 'sos_${doc.id}',
              texto:
                  '🆘 EN PELIGRO $prefijoPlaca$prefijoVehiculo$amenaza${sector.isNotEmpty ? " ($sector)" : ""}',
              color: const Color(0xFF8E0000),
              icono: Icons.notifications_active,
              tipo: 'emergencia',
            );
          }).toList();
          _currentIndex = 0;
        });
      }, onError: (_) {});
    } catch (_) {}

    // 5. Cámaras de fotodetección permanentes
    try {
      _subCamaras = FirebaseFirestore.instance
          .collection('camaras_fotodeteccion')
          .limit(20)
          .snapshots()
          .listen((snap) {
        if (!mounted) return;
        setState(() {
          _camarasNube = snap.docs
              .where((doc) => doc.data()['activa'] != false)
              .map((doc) {
            final d = doc.data();
            final desc = (d['descripcion'] ??
                    d['sector'] ??
                    'Cámara de fotodetección')
                .toString();
            return BannerItemData(
              id: 'cam_${doc.id}',
              texto: '📸 RADAR / FOTODETECCIÓN • $desc',
              color: const Color(0xFFD84315),
              icono: Icons.speed,
              tipo: 'novedad',
            );
          }).toList();
        });
      }, onError: (_) {});
    } catch (_) {}
  }

  List _construirListaAlertas(List locales) {
    final Set idsVistos = {};
    final List alertasActivas = [];

    void agregar(List origen) {
      for (final rawItem in origen) {
        final item = rawItem as BannerItemData;
        if (idsVistos.add(item.id)) {
          alertasActivas.add(item);
        }
      }
    }

    agregar(locales);
    agregar(_robosNube);
    agregar(_sosNube);
    agregar(_accidentesNube);
    agregar(_novedadesNube);
    agregar(_camarasNube);

    if (alertasActivas.isEmpty) return _estadoBaseSinAlertas;
    return alertasActivas;
  }

  void _iniciarRotacionAutomatica() {
    _autoScrollTimer?.cancel();
    _autoScrollTimer = Timer.periodic(const Duration(seconds: 4), (_) {
      if (!mounted || !_pageCtrl.hasClients) return;
      final items = _construirListaAlertas(BannerDinamico._localItems.value);
      if (items.length <= 1) return;
      _currentIndex = (_currentIndex + 1) % items.length;
      _pageCtrl.animateToPage(
        _currentIndex,
        duration: const Duration(milliseconds: 400),
        curve: Curves.easeInOut,
      );
    });
  }

  @override
  void dispose() {
    BannerDinamico._localItems.removeListener(_onLocalChanged);
    _autoScrollTimer?.cancel();
    _subRobos?.cancel();
    _subNovedades?.cancel();
    _subSOS?.cancel();
    _subAccidentes?.cancel();
    _subCamaras?.cancel();
    _pageCtrl.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return ValueListenableBuilder<List>(
      valueListenable: BannerDinamico._localItems,
      builder: (context, locales, _) {
        final items = _construirListaAlertas(locales);
        return SizedBox(
          height: 68,
          width: double.infinity,
          child: PageView.builder(
            controller: _pageCtrl,
            itemCount: items.length,
            onPageChanged: (index) => _currentIndex = index,
            itemBuilder: (context, index) {
              final item = items[index % items.length] as BannerItemData;
              return Container(
                margin: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
                padding:
                    const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
                decoration: BoxDecoration(
                  color: item.color,
                  borderRadius: BorderRadius.circular(10),
                  boxShadow: const [
                    BoxShadow(
                      color: Colors.black26,
                      blurRadius: 4,
                      offset: Offset(0, 2),
                    ),
                  ],
                ),
                child: Row(
                  children: [
                    Icon(item.icono, color: Colors.white, size: 22),
                    const SizedBox(width: 8),
                    Expanded(
                      child: Text(
                        item.texto,
                        maxLines: 3,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(
                          color: Colors.white,
                          fontSize: 12.0,
                          height: 1.15,
                          fontWeight: FontWeight.bold,
                        ),
                      ),
                    ),
                  ],
                ),
              );
            },
          ),
        );
      },
    );
  }
}
